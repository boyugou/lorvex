import Foundation
import GRDB
import LorvexDomain
import LorvexStore
import LorvexSync
import LorvexWorkflow

extension SwiftLorvexCoreService {
  func undoTaskDeferral(
    _ db: Database, hlc: HlcSession, deviceId: String, taskID: String,
    before: [String: JSONValue], after: [String: JSONValue]
  ) throws -> UndoAIChangeResult {
    let id = TaskId(trusted: taskID)
    guard let row = try TaskRepo.Read.getTask(db, taskId: id) else {
      throw LorvexCoreError.validation(
        field: "changelog_id", message: "The task that change belongs to no longer exists.")
    }

    let original = try SwiftLorvexTaskDeserializers.task(.object(before))
    let deferred = try SwiftLorvexTaskDeserializers.task(.object(after))
    let statusWasPaused = original.status == .inProgress && deferred.status == .open
    guard original.id == taskID, deferred.id == taskID,
      original.status.isActionable, deferred.status.isActionable,
      original.status == deferred.status || statusWasPaused,
      original.deferCount >= 0, deferred.deferCount > original.deferCount,
      deferred.plannedDate != nil, deferred.lastDeferredAt != nil
    else {
      throw LorvexCoreError.validation(
        field: "changelog_id", message: "The deferral was not recorded with a complete task plan.")
    }

    let current = try TaskResponse.loadEnrichedTaskJSON(db, taskId: id)
    let task = try SwiftLorvexTaskDeserializers.task(current)
    let moves = DeferralReminderMove.recorded(before: original, after: deferred, snapshot: after)
    let changes = ["planned_date"] + (statusWasPaused ? ["status"] : []) + moves.map(\.field)
    // The date, time block and defer history move as one schedule. If the
    // person moved it again, don't restore its old reminders or resume it.
    guard row.lifecycle.archivedAt == nil, task.status.isActionable,
      TaskDeferral.DeferralSnapshot(task) == TaskDeferral.DeferralSnapshot(deferred)
    else { return UndoAIChangeResult(task: task, reverted: [], kept: changes) }

    let now = Date()
    let timestamp = SyncTimestampFormat.formatSyncTimestamp(now)
    var reverted: [String] = []
    var kept: [String] = []
    let restored = try applyLifecycleTransition(
      db, hlc: hlc, deviceId: deviceId, id: taskID, operation: "undo_defer"
    ) { db, hlc, deviceId in
      var intent: TaskRegisterIntent = .schedule
      if statusWasPaused {
        // Older audit entries lack the exact pause stamp. A later start and
        // pause can leave the same status value, so require a recorded match.
        if task.status == deferred.status,
          case .object(let detail)? = after[AiChangelogDeferHistory.deferDetailKey],
          detail[DeferChangelogDetail.pauseVersionKey] == .string(row.lifecycle.lifecycleVersion)
        {
          do {
            let transition = try LifecycleTransitions.applyLifecycleTransition(
              db, taskId: id, oldStatus: .open, newStatus: .inProgress,
              now: timestamp, reminderVersion: hlc.nextVersionString())
            try flushLifecyclePlan(
              db, hlc: hlc, deviceId: deviceId, plan: LifecycleSyncPlan.from(transition: transition))
            intent.insert(.lifecycle)
            reverted.append("status")
          } catch TaskLifecycleError.startBlockedByDependencies {
            kept.append("status")
          }
        } else {
          kept.append("status")
        }
      }

      guard
        try TaskDeferral.restoreTaskDeferral(
          db, taskId: id, snapshot: .init(original),
          version: hlc.nextVersionString(), now: timestamp)
      else { throw StoreError.staleVersion(entity: EntityName.task, id: taskID) }
      try enqueueUpsert(
        db, hlc: hlc, deviceId: deviceId, kind: .task, entityId: taskID,
        registerIntent: .task(intent))
      reverted.append("planned_date")

      for move in moves {
        if try restoreDeferralReminder(db, hlc: hlc, deviceId: deviceId, taskID: taskID, move: move, now: now) {
          reverted.append(move.field)
        } else {
          kept.append(move.field)
        }
      }
      return true
    }
    return UndoAIChangeResult(
      task: try SwiftLorvexTaskDeserializers.task(restored), reverted: reverted, kept: kept)
  }

  private func restoreDeferralReminder(
    _ db: Database, hlc: HlcSession, deviceId: String, taskID: String,
    move: DeferralReminderMove, now: Date
  ) throws -> Bool {
    guard let original = TaskReminderDateTime.instant(from: move.before), original > now,
      let shifted = TaskReminderDateTime.instant(from: move.after), shifted > now,
      let recordedVersion = move.version
    else { return false }

    let version = hlc.nextVersionString()
    try db.execute(
      sql: """
        UPDATE task_reminders SET reminder_at = ?, version = ?
        WHERE id = ? AND task_id = ? AND reminder_at = ? AND version = ?
          AND dismissed_at IS NULL AND cancelled_at IS NULL AND version < ?
          AND NOT EXISTS (
            SELECT 1 FROM task_reminder_delivery_state
            WHERE reminder_id = task_reminders.id AND delivery_state = 'delivered'
          )
        """,
      arguments: [
        move.before, version, move.id, taskID, move.after, recordedVersion, version,
      ])
    guard db.changesCount == 1 else { return false }
    try enqueueUpsert(db, hlc: hlc, deviceId: deviceId, kind: .taskReminder, entityId: move.id)
    return true
  }
}

extension TaskDeferral.DeferralSnapshot {
  init(_ task: LorvexTask) {
    self.init(
      plannedDate: task.plannedDate.map { LorvexDateFormatters.ymdUTC.string(from: $0) },
      plannedTime: task.plannedTime.map { Int64($0.lowerBound)..<Int64($0.upperBound) },
      deferCount: Int64(task.deferCount), lastDeferredAt: task.lastDeferredAt,
      lastDeferReason: task.lastDeferReason)
  }
}

struct DeferralReminderMove {
  let id: String
  let before: String
  let after: String
  let version: String?

  var field: String { "reminders.\(id)" }

  static func recorded(
    before: LorvexTask, after: LorvexTask, snapshot: [String: JSONValue]
  ) -> [Self] {
    var versions: [String: String] = [:]
    if case .array(let reminders)? = snapshot["reminders"] {
      for reminder in reminders {
        guard case .object(let fields) = reminder,
          case .string(let id)? = fields["id"], case .string(let version)? = fields["version"]
        else { continue }
        versions[id] = version
      }
    }
    let originalTimes = Dictionary(
      before.reminders.map { ($0.id, $0.reminderAt) }, uniquingKeysWith: { first, _ in first })
    return after.reminders.compactMap { reminder in
      guard let original = originalTimes[reminder.id], original != reminder.reminderAt else { return nil }
      return Self(
        id: reminder.id, before: original, after: reminder.reminderAt,
        version: versions[reminder.id])
    }
  }
}
