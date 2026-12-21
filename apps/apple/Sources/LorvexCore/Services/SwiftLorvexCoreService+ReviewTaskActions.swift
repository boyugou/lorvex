import Foundation
import GRDB
import LorvexDomain
import LorvexStore
import LorvexSync
import LorvexWorkflow

public enum ReviewTaskDestination: Sendable {
  case day(String)
  case someday
}

/// An in-memory undo record. Only the fields touched by the review action
/// participate, so an unrelated edit to a title or a note survives undo.
public struct ReviewTaskChange: Equatable, Sendable {
  public let id: String
  fileprivate struct State: Equatable, Sendable {
    let status: TaskStatus
    let plan: TaskDeferral.DeferralSnapshot

    init(_ row: TaskRow) throws {
      status = try LifecycleStatus.parsePersistedTaskStatus(taskId: TaskId(trusted: row.core.id), raw: row.core.status)
      let s = row.scheduling
      plan = .init(
        plannedDate: s.plannedDate?.asString, plannedTime: s.plannedTime,
        deferCount: s.deferCount, lastDeferredAt: s.lastDeferredAt, lastDeferReason: s.lastDeferReason)
    }
  }
  fileprivate let before: State
  fileprivate let after: State
  fileprivate struct Reminder: Equatable, Sendable {
    let id: String
    let before: String
    let after: String
  }
  fileprivate let reminders: [Reminder]
}

extension LorvexTask {
  /// Calendar can fill an empty time, but cannot silently move another day's
  /// work or take it back from an assistant.
  public func canPlanInCalendar(on day: String, timed: Bool) -> Bool {
    guard status.isActionable, archivedAt == nil, delegation?.state != .assistant,
      plannedTime == nil, let date = PlannedDayBridge.storageDate(forLogicalDay: day),
      availableFrom.map({ $0 <= date }) ?? true
    else { return false }
    return plannedDate == nil || (timed && plannedDate == date)
  }
}

extension SwiftLorvexCoreService {
  public func planCalendarTask(
    _ reviewed: LorvexTask, on day: String,
    time: Range<Int>?
  ) async throws -> ReviewTaskChange? {
    _ = try LorvexDate.parse(day).get()
    if let time, time.isEmpty || time.lowerBound < 0 || time.upperBound > 1440 {
      throw LorvexCoreError.validation(field: "time", message: "Invalid time range.")
    }
    return try withWrite { db, hlc, deviceId in
      let id = TaskId(trusted: reviewed.id)
      guard let row = try TaskRepo.Read.getTask(db, taskId: id) else { return nil }
      let live = try Self.loadTaskMapped(db, id: reviewed.id)
      guard live.canPlanInCalendar(on: day, timed: time != nil),
        live.plannedDate == reviewed.plannedDate, live.plannedTime == reviewed.plannedTime,
        live.title == reviewed.title, live.status == reviewed.status, live.listID == reviewed.listID,
        live.dueDate == reviewed.dueDate, live.estimatedMinutes == reviewed.estimatedMinutes,
        live.availableFrom == reviewed.availableFrom, live.delegation?.state == reviewed.delegation?.state
      else { return nil }

      let target = DayTimesPlan(date: day, time: time)
      _ = try self.performTaskUpdate(db, hlc: hlc, deviceId: deviceId, input: target.update(id: reviewed.id))
      guard let after = try TaskRepo.Read.getTask(db, taskId: id) else {
        throw StoreError.notFound(entity: EntityName.task, id: reviewed.id)
      }
      return ReviewTaskChange(id: reviewed.id, before: try .init(row), after: try .init(after), reminders: [])
    }
  }

  public func planUnscheduledTasks(ids: [String], on day: String) async throws -> [ReviewTaskChange] {
    _ = try LorvexDate.parse(day).get()
    guard !ids.isEmpty else { return [] }
    return try withWrite { db, hlc, deviceId in
      // Resolve the whole choice under one lock. Another device can have
      // assigned a day or completed a task since this picker was opened.
      guard try WorkflowTimezone.todayYmdForConn(db) == day else { return [] }
      let eligible = "SELECT 1 FROM tasks WHERE id = ? AND " + TaskReadBuckets.todayAdditionPredicate
      var changes: [ReviewTaskChange] = []
      var seen = Set<String>()
      for id in ids where seen.insert(id).inserted {
        let taskID = TaskId(trusted: id)
        guard try Bool.fetchOne(db, sql: eligible, arguments: [id, day, day]) == true,
          let row = try TaskRepo.Read.getTask(db, taskId: taskID)
        else { continue }
        let before = try ReviewTaskChange.State(row)

        _ = try self.performTaskUpdate(
          db, hlc: hlc, deviceId: deviceId,
          input: TaskUpdateInput(id: id, plannedDate: .set(day)))
        guard let updated = try TaskRepo.Read.getTask(db, taskId: taskID) else {
          throw StoreError.notFound(entity: EntityName.task, id: id)
        }
        changes.append(ReviewTaskChange(id: id, before: before, after: try .init(updated), reminders: []))
      }
      return changes
    }
  }

  public func arrangeReviewTasks(
    _ tasks: [ReviewTaskSummary], reviewedOn day: String,
    destination: ReviewTaskDestination
  ) async throws -> [ReviewTaskChange] {
    try arrangeTasks(tasks, on: day, destination: destination, fromToday: false)
  }

  public func moveTodayOverflow(_ tasks: [ReviewTaskSummary], on day: String) async throws -> [ReviewTaskChange] {
    guard let tomorrow = LorvexDateFormatters.ymdUTCAddingDays(day, days: 1) else { return [] }
    return try arrangeTasks(tasks, on: day, destination: .day(tomorrow), fromToday: true)
  }

  /// A handoff or a reply may have arrived since the weekly prompt appeared.
  public func parkReviewTaskInSomeday(id: LorvexTask.ID) async throws -> TaskBatchLifecycleResult? {
    try withWrite { db, hlc, deviceId in
      guard try TaskDelegationRepo.delegation(db, taskId: id, assignee: TaskDelegationAssignee.assistant) == nil
      else { return nil }
      let parked = try self.rescheduleTasksInTx(db, hlc: hlc, deviceId: deviceId, ids: [id], to: .someday)
      return parked.changedIDs.isEmpty ? nil : parked
    }
  }

  private func arrangeTasks(
    _ tasks: [ReviewTaskSummary], on day: String, destination: ReviewTaskDestination,
    fromToday: Bool
  ) throws -> [ReviewTaskChange] {
    let source = try LorvexDate.parse(day).get()
    if case .day(let key) = destination { _ = try LorvexDate.parse(key).get() }
    return try withWrite { db, hlc, deviceId in
      let isToday = try WorkflowTimezone.todayYmdForConn(db) == day
      guard !fromToday || isToday else { return [] }
      let todayIDs = isToday ? Set(try TaskRepo.Read.getTodayPoolTasks(db, today: day).map(\.core.id)) : []
      var seen = Set<String>()
      var changes: [ReviewTaskChange] = []
      for task in tasks where seen.insert(task.id).inserted {
        let id = TaskId(trusted: task.id)
        guard let row = try TaskRepo.Read.getTask(db, taskId: id), row.lifecycle.archivedAt == nil,
          row.scheduling.plannedDate?.asString == task.plannedDate
        else { continue }
        let before = try ReviewTaskChange.State(row)
        guard before.status.isActionable,
          try TaskDelegationRepo.delegation(db, taskId: task.id, assignee: TaskDelegationAssignee.assistant)?.state
            != .assistant
        else { continue }
        if fromToday {
          guard todayIDs.contains(task.id), before.status.rawValue == task.status, before.status != .inProgress,
            row.scheduling.plannedDate != source || row.scheduling.plannedTime == nil,
            row.scheduling.dueDate.map({ $0 > source }) ?? true,
            let estimate = task.estimatedMinutes, estimate > 0, row.scheduling.estimatedMinutes == Int64(estimate)
          else { continue }
        } else if !todayIDs.contains(task.id),
          row.scheduling.plannedDate != source, row.scheduling.dueDate != source
        {
          continue
        }
        switch destination {
        case .day(let key):
          guard before.plan.plannedDate != key,
            task.acceptsDeadline(row.scheduling.dueDate?.asString, movingTo: key)
          else { continue }
          _ = try self.applyLifecycleTransition(
            db, hlc: hlc, deviceId: deviceId, id: task.id,
            operation: "defer"
          ) { db, hlc, deviceId in
            guard let change = try self.deferForPlan(db, hlc: hlc, deviceId: deviceId, row: row, day: key)
            else { return false }
            changes.append(change)
            return true
          }
          continue
        case .someday:
          _ = try self.markTaskSomedayInTx(db, hlc: hlc, deviceId: deviceId, id: task.id)
        }
        guard let updated = try TaskRepo.Read.getTask(db, taskId: id) else { continue }
        let after = try ReviewTaskChange.State(updated)
        if before != after {
          changes.append(.init(id: task.id, before: before, after: after, reminders: []))
        }
      }
      return changes
    }
  }

  public func rescheduleTasks(
    _ ids: [LorvexTask.ID], to destination: ReviewTaskDestination
  ) async throws -> TaskBatchLifecycleResult {
    if case .day(let key) = destination { _ = try LorvexDate.parse(key).get() }
    return try withWrite { db, hlc, deviceId in
      try self.rescheduleTasksInTx(db, hlc: hlc, deviceId: deviceId, ids: ids, to: destination)
    }
  }

  private func rescheduleTasksInTx(
    _ db: Database, hlc: HlcSession, deviceId: String, ids: [LorvexTask.ID],
    to destination: ReviewTaskDestination
  ) throws -> TaskBatchLifecycleResult {
    var changes: [ReviewTaskChange] = []
    var changedIDs: [LorvexTask.ID] = []
    var changedTasks: [LorvexTask] = []
    var skipped: [LorvexTask.ID] = []
    var seen = Set<LorvexTask.ID>()
    for id in ids where seen.insert(id).inserted {
      guard let row = try TaskRepo.Read.getTask(db, taskId: TaskId(trusted: id)) else {
        if ids.count == 1 { throw LorvexCoreError.taskNotFound }
        skipped.append(id)
        continue
      }
      let before = try ReviewTaskChange.State(row)
      var change: ReviewTaskChange?
      if !before.status.isTerminal {
        switch destination {
        case .day(let key):
          _ = try self.applyLifecycleTransition(
            db, hlc: hlc, deviceId: deviceId, id: id, operation: "defer"
          ) { db, hlc, deviceId in
            change = try self.deferForPlan(db, hlc: hlc, deviceId: deviceId, row: row, day: key)
            return change != nil
          }
        case .someday:
          _ = try self.markTaskSomedayInTx(db, hlc: hlc, deviceId: deviceId, id: id)
          if let updated = try TaskRepo.Read.getTask(db, taskId: TaskId(trusted: id)) {
            let after = try ReviewTaskChange.State(updated)
            if before != after { change = .init(id: id, before: before, after: after, reminders: []) }
          }
        }
      }
      guard let change else {
        skipped.append(id)
        continue
      }
      changedIDs.append(id)
      changedTasks.append(try Self.loadTaskMapped(db, id: id))
      // The restore leaves a task alone while the assistant holds it, so
      // the move of such a task is not offered for undo.
      if try TaskDelegationRepo.delegation(db, taskId: id, assignee: TaskDelegationAssignee.assistant)?.state
        != .assistant
      {
        changes.append(change)
      }
    }
    var result = TaskBatchLifecycleResult(
      snapshot: try Self.loadTodaySnapshot(db), changedIDs: changedIDs, changedTasks: changedTasks,
      skipped: skipped)
    result.planChanges = changes
    return result
  }

  /// Both Review and Suggested Times capture the inverse under the same
  /// write lock as the deferral, including only reminders that actually moved.
  func deferForPlan(
    _ db: Database, hlc: HlcSession, deviceId: String, row: TaskRow,
    day: String
  ) throws -> ReviewTaskChange? {
    let id = row.core.id
    let original = try Self.pendingReviewReminders(db, id: id)
    let result = try deferTaskInTransaction(
      db, hlc: hlc, deviceId: deviceId, id: id,
      plannedDay: day, reason: nil)
    guard result.updated else { return nil }
    guard let updated = try TaskRepo.Read.getTask(db, taskId: TaskId(trusted: id)) else {
      throw StoreError.notFound(entity: EntityName.task, id: id)
    }
    var reminders: [ReviewTaskChange.Reminder] = []
    if !result.shiftedReminderIds.isEmpty {
      let shifted = try Self.pendingReviewReminders(db, id: id)
      for rid in result.shiftedReminderIds {
        if let old = original[rid], let new = shifted[rid] {
          reminders.append(.init(id: rid, before: old, after: new))
        }
      }
    }
    return .init(id: id, before: try .init(row), after: try .init(updated), reminders: reminders)
  }

  public func restoreReviewTasks(_ changes: [ReviewTaskChange], undo: Bool) async throws {
    try withWrite { db, hlc, deviceId in
      for change in changes {
        let id = TaskId(trusted: change.id)
        let expected = undo ? change.after : change.before
        let target = undo ? change.before : change.after
        guard let row = try TaskRepo.Read.getTask(db, taskId: id), row.lifecycle.archivedAt == nil,
          try ReviewTaskChange.State(row) == expected,
          try TaskDelegationRepo.delegation(db, taskId: change.id, assignee: TaskDelegationAssignee.assistant)?.state
            != .assistant
        else { continue }
        _ = try self.applyLifecycleTransition(
          db, hlc: hlc, deviceId: deviceId, id: change.id,
          operation: undo ? "undo_review_plan" : "redo_review_plan"
        ) { db, hlc, deviceId in
          let now = SyncTimestampFormat.syncTimestampNow()
          let stored = try OutboxEnqueue.readEntityPayloadSnapshot(
            db, entityType: EntityName.task, entityId: change.id)
          if target.status != expected.status {
            do {
              let result = try LifecycleTransitions.applyLifecycleTransition(
                db, taskId: id,
                oldStatus: expected.status, newStatus: target.status, now: now,
                reminderVersion: hlc.nextVersionString())
              try self.flushLifecyclePlan(
                db, hlc: hlc, deviceId: deviceId,
                plan: LifecycleSyncPlan.from(transition: result))
            } catch TaskLifecycleError.startBlockedByDependencies {
              // The task gained an unfinished blocker after the move, so it
              // cannot be started again. Its plan is restored and it stays
              // open; the other tasks in the batch are restored in full.
            }
          }
          // Returning from Someday to Open resets the plan in the normal lifecycle.
          // Undo restores the original day, time and deferral history in this same transaction.
          _ = try TaskDeferral.restoreTaskDeferral(
            db, taskId: id, snapshot: target.plan,
            version: hlc.nextVersionString(), now: now)
          // The status and the plan are stamped with separate clocks and the
          // row's stamp shows only the later one, so the queued upsert names
          // the registers that changed between the two snapshots.
          let registers = try TaskRegisterIntent.authoredRegisters(
            between: stored,
            and: try OutboxEnqueue.readEntityPayloadSnapshot(
              db, entityType: EntityName.task, entityId: change.id))
          if !registers.isEmpty {
            try self.enqueueUpsert(
              db, hlc: hlc, deviceId: deviceId, kind: .task, entityId: change.id,
              registerIntent: .task(registers))
          }
          for reminder in change.reminders {
            let version = hlc.nextVersionString()
            try db.execute(
              sql: """
                UPDATE task_reminders SET reminder_at = ?, version = ?
                WHERE id = ? AND task_id = ? AND reminder_at = ? AND dismissed_at IS NULL
                  AND cancelled_at IS NULL AND version < ?
                """,
              arguments: [
                undo ? reminder.before : reminder.after, version, reminder.id,
                change.id, undo ? reminder.after : reminder.before, version,
              ])
            if db.changesCount > 0 {
              try self.enqueueUpsert(db, hlc: hlc, deviceId: deviceId, kind: .taskReminder, entityId: reminder.id)
            }
          }
          return true
        }
      }
    }
  }

  private static func pendingReviewReminders(_ db: Database, id: String) throws -> [String: String] {
    let rows = try Row.fetchAll(
      db,
      sql: """
        SELECT id, reminder_at FROM task_reminders
        WHERE task_id = ? AND dismissed_at IS NULL AND cancelled_at IS NULL
        """, arguments: [id])
    return Dictionary(uniqueKeysWithValues: rows.map { ($0[0] as String, $0[1] as String) })
  }
}
