import Foundation
import GRDB
import LorvexDomain
import LorvexStore
import LorvexSync
import LorvexWorkflow

/// `LorvexDayPlanningServicing` over the pure-Swift core: the times of a day's
/// tasks.
///
/// A time is part of its task (`tasks.planned_start_minutes` and
/// `tasks.planned_end_minutes`), so reading a day's times reads tasks, and
/// saving them is one batch task update whose task envelopes carry the times to
/// other devices. A save also writes one `daily_schedule` changelog row whose
/// before and after states hold the date and time of every task it changed
/// (``dayTimesState(_:ids:date:)``), so the log shows what the save replaced.
/// Suggestions come from `DayScheduleProposal`, the packer the assistant's
/// `propose_daily_schedule` reads too.
extension SwiftLorvexCoreService {
  public func loadTimedTasks(from start: String, through end: String) async throws
    -> [LorvexTask]
  {
    try read { db in try Self.timedTasks(db, from: start, through: end) }
  }

  public func proposeDayTimes(date: String) async throws -> DayTimesProposal {
    try await proposeDayTimes(
      date: date, workingHoursStart: nil, workingHoursEnd: nil, includeCalendarEvents: nil, keepFree: [])
  }

  public func proposeDayTimes(
    date: String,
    workingHoursStart: String?,
    workingHoursEnd: String?,
    includeCalendarEvents: Bool?,
    keepFree: [Range<Int>]
  ) async throws -> DayTimesProposal {
    let day = try Self.canonicalDay(date)
    return try read { db in
      let now = self.wallClock()
      let (anchorTimezone, today) = try Self.planningContext(db, for: day, now: now)
      // The stored calendar access tier bounds what a suggestion says about
      // device calendar events, in the app and to the assistant alike. A
      // malformed tier fails the read instead of sharing more than it allows.
      let accessMode = try DeviceStateRepo.readCalendarAiAccessMode(db)
      let includesEvents = includeCalendarEvents ?? true
      let proposal = try DayScheduleProposal.propose(
        db, date: day, today: today, anchorTimezone: anchorTimezone, accessMode: accessMode,
        workingHoursStart: workingHoursStart, workingHoursEnd: workingHoursEnd,
        includeCalendarEvents: includesEvents,
        keepFree: keepFree.map { Int64($0.lowerBound)..<Int64($0.upperBound) },
        notBefore: Self.proposalStartFloor(date: day, timezoneName: anchorTimezone, now: now),
        compareKeepingTimes: true)
      var result = try Self.dayTimesProposal(db, proposal, sharesEventDetails: accessMode.includesDetails)
      result.eventKitCache =
        includesEvents
        ? try EventKitCacheObservations.coverage(
          db, from: day, to: day, timezone: anchorTimezone, includesProvider: accessMode.includesProvider)
        : EventKitCacheCoverage(status: .excluded)
      return result
    }
  }

  public func loadFreeTime(
    from start: String, through end: String?, minimumMinutes: Int,
    workingHoursStart: String?, workingHoursEnd: String?
  ) async throws -> FreeTimeReport {
    let first = try Self.canonicalDay(start, field: "from")
    let last = try end.map { try Self.canonicalDay($0, field: "to") }
    let days = (0..<Self.maxFreeTimeDays).compactMap {
      LorvexDateFormatters.ymdUTCAddingDays(first, days: $0)
    }
    guard last ?? first >= first, last ?? first <= days.last ?? first else {
      throw LorvexCoreError.validation(
        field: "to",
        message: "to must be on or after from, and the range at most \(Self.maxFreeTimeDays) days.")
    }
    let asked = last.map { last in days.filter { $0 <= last } } ?? Array(days.prefix(7))
    return try read { db in
      let now = self.wallClock()
      let (timezone, today) = try Self.planningContext(db, for: first, field: "from", now: now)
      let accessMode = try DeviceStateRepo.readCalendarAiAccessMode(db)
      let result = try FreeTimeQuery.read(
        db, days: asked, minimumMinutes: Int64(minimumMinutes), today: today,
        notBefore: Self.proposalStartFloor(date: today, timezoneName: timezone, now: now),
        anchorTimezone: timezone, accessMode: accessMode,
        workingHoursStart: workingHoursStart, workingHoursEnd: workingHoursEnd)
      return FreeTimeReport(
        timezone: timezone,
        workingHours: result.workingHours.start.minutesOfDay..<result.workingHours.end.minutesOfDay,
        days: result.days.map { day in
          FreeTimeReport.Day(
            date: day.date, free: day.free.map { Int($0.lowerBound)..<Int($0.upperBound) },
            allDayEvents: day.allDayEvents)
        },
        eventKitCache: try EventKitCacheObservations.coverage(
          db, from: first, to: asked.last ?? first, timezone: timezone,
          includesProvider: accessMode.includesProvider))
    }
  }

  static let maxFreeTimeDays = 31

  public func saveDayTimes(date: String, times: [LorvexTaskTime]) async throws -> [LorvexTask] {
    try saveDayTimesWithReceipt(date: date, times: times).timedTasks
  }

  public func saveDayTimesForMcp(date: String, times: [LorvexTaskTime]) async throws
    -> McpDayTimesSaveReceipt
  {
    try saveDayTimesWithReceipt(date: date, times: times)
  }

  private func saveDayTimesWithReceipt(date: String, times: [LorvexTaskTime]) throws
    -> McpDayTimesSaveReceipt
  {
    let day = try Self.canonicalDay(date)
    var listed = Set<String>()
    for entry in times {
      guard listed.insert(entry.taskID).inserted else {
        throw LorvexCoreError.validation(
          field: "times", message: "Task \(entry.taskID) appears more than once.")
      }
      guard entry.time.lowerBound >= 0, entry.time.upperBound <= 1440, !entry.time.isEmpty
      else {
        throw LorvexCoreError.validation(
          field: "times",
          message: "The time of task \(entry.taskID) must be a start before an end within the day.")
      }
    }
    return try withWrite { db, hlc, deviceId in
      // A suggestion can have been drawn yesterday, even if the date was
      // current when this caller first waited for the writer.
      _ = try Self.planningContext(db, for: day, now: self.wallClock())
      let listedIDs = times.map(\.taskID)
      let unfinished = try Self.unfinishedTaskIDs(db, among: listedIDs)
      if let finished = listedIDs.first(where: { !unfinished.contains($0) }) {
        throw LorvexCoreError.validation(
          field: "times",
          message: "Task \(finished) is not an open or started task, so it cannot take a time.")
      }
      let displaced = try String.fetchAll(
        db,
        sql: """
          SELECT id FROM tasks
          WHERE planned_date = ?
            AND planned_start_minutes IS NOT NULL
            AND archived_at IS NULL
            AND status IN (\(StatusName.actionableStatusSqlList))
          ORDER BY planned_start_minutes, id
          """,
        arguments: [day]
      ).filter { !listed.contains($0) }

      let before = try Self.plannedStates(db, ids: listedIDs + displaced)
      var updates: [TaskUpdateInput] = []
      for entry in times
      where before[entry.taskID] != DayTimesPlan(date: day, time: entry.time) {
        updates.append(
          TaskUpdateInput(
            id: entry.taskID, plannedDate: .set(day),
            plannedStartTime: .set(TimeOfDay.rangeBoundString(entry.time.lowerBound)),
            plannedEndTime: .set(TimeOfDay.rangeBoundString(entry.time.upperBound))))
      }
      for id in displaced {
        updates.append(TaskUpdateInput(id: id, plannedStartTime: .clear, plannedEndTime: .clear))
      }

      _ = try writeDayUpdates(
        db, hlc: hlc, deviceId: deviceId, day: day, updates: updates, before: before, clearing: times.isEmpty)

      let cleared = try TaskResponse.loadEnrichedTasksJSON(db, taskIds: displaced)
        .map(SwiftLorvexTaskDeserializers.task)
      return McpDayTimesSaveReceipt(
        date: day, timedTasks: try Self.timedTasks(db, from: day, through: day),
        clearedTasks: cleared)
    }
  }

  // MARK: - Native schedule edits

  public func commitDayTimes(_ edit: DayTimesEdit) async throws -> DayTimesCommit {
    let date: String
    switch edit {
    case .accept(let proposal): date = proposal.date
    case .clear(let review): date = review.date
    case .restore(let undo): date = undo.date
    }
    let day = try Self.canonicalDay(date)
    return try withWrite { db, hlc, deviceId in
      let context = try Self.planningContext(db, for: day, now: self.wallClock())
      guard context.today == day else {
        throw LorvexCoreError.validation(field: "date", message: "The schedule is no longer for today.")
      }
      let targets = try Self.scheduleTargets(db, edit: edit)
      let ids = targets.keys.sorted()
      let before = try Self.plannedStates(db, ids: ids)
      let changed = ids.filter { before[$0] != targets[$0] }
      let updates = changed.compactMap { id in targets[id]?.update(id: id) }
      let cleared = changed.filter { targets[$0]?.time == nil }
      let undo = try writeDayUpdates(
        db, hlc: hlc, deviceId: deviceId, day: day, updates: updates, before: before,
        clearing: cleared.count == changed.count)
      return DayTimesCommit(
        timedTasks: try Self.timedTasks(db, from: day, through: day),
        clearedTasks: try TaskResponse.loadEnrichedTasksJSON(db, taskIds: cleared)
          .map(SwiftLorvexTaskDeserializers.task),
        undo: undo)
    }
  }

  private static func scheduleTargets(_ db: Database, edit: DayTimesEdit) throws -> [String: DayTimesPlan] {
    var targets: [String: DayTimesPlan] = [:]
    switch edit {
    case .accept(let proposal):
      let eligible = proposal.unchangedTasks(in: try loadTodaySnapshot(db))
      for placement in proposal.placements where eligible.contains(placement.id) {
        guard targets[placement.id] == nil, placement.time.lowerBound >= 0,
          placement.time.upperBound <= 1440, !placement.time.isEmpty
        else {
          throw LorvexCoreError.validation(field: "times", message: "Invalid or repeated suggested time.")
        }
        targets[placement.id] = DayTimesPlan(date: proposal.date, time: placement.time)
      }
      // A task outside the reviewed set may have been added by another
      // writer. Never use its absence from the preview as a clear command.
      for task in proposal.losingTimes where eligible.contains(task.id) {
        targets[task.id] = DayTimesPlan(date: proposal.date, time: nil)
      }
    case .clear(let review):
      let current = DayTimesClear(today: try loadTodaySnapshot(db), date: review.date)
      for (id, time) in review.times where current.times[id] == time {
        targets[id] = DayTimesPlan(date: review.date, time: nil)
      }
    case .restore(let undo):
      let ids = Array(undo.after.keys)
      let live = try plannedStates(db, ids: ids)
      let handoffs = try TaskDelegationRepo.delegations(db, assignee: TaskDelegationAssignee.assistant)
      for id in try unfinishedTaskIDs(db, among: ids)
      where live[id] == undo.after[id] && handoffs[id]?.state != .assistant {
        targets[id] = undo.before[id]
      }
    }
    return targets
  }

  /// Preserve the same sync effects and single changelog record for native
  /// edits and the explicit whole-day replacement API.
  private func writeDayUpdates(
    _ db: Database, hlc: HlcSession, deviceId: String, day: String,
    updates: [TaskUpdateInput], before: [String: DayTimesPlan], clearing: Bool
  ) throws -> DayTimesUndo? {
    guard !updates.isEmpty else { return nil }
    let changedIDs = updates.map(\.id)
    var beforeSyncPayloads: [String: JSONValue] = [:]
    for id in changedIDs {
      beforeSyncPayloads[id] = try OutboxEnqueue.readEntityPayloadSnapshot(
        db, entityType: EntityName.task, entityId: id)
    }
    let result = try TaskBatchUpdate.batchUpdateTasksInTransaction(
      db, hlc: hlc, input: BatchUpdateTasksInput(updates: updates))
    var registerIntents: [String: TaskRegisterIntent] = [:]
    for (id, beforePayload) in beforeSyncPayloads {
      let afterPayload = try OutboxEnqueue.readEntityPayloadSnapshot(
        db, entityType: EntityName.task, entityId: id)
      registerIntents[id] = try TaskRegisterIntent.authoredRegisters(
        between: beforePayload, and: afterPayload)
    }
    try self.flushTaskUpdateEffects(
      db, hlc: hlc, deviceId: deviceId, effects: result.syncEffects,
      primaryRegisterIntents: registerIntents)
    let after = try Self.plannedStates(db, ids: changedIDs)
    try self.writeChangelogRow(
      db,
      ChangelogEntry(
        // Clearing every time reads as removing the day's schedule; either
        // row records both states, so either can be undone.
        operation: clearing ? SyncNaming.opDelete : SyncNaming.opUpsert,
        entityType: EntityName.dailySchedule,
        entityId: day, entityIds: changedIDs,
        summary: clearing ? "Cleared the times for \(day)" : "Saved times for \(day)",
        before: Self.dayTimesState(before, ids: changedIDs, date: day),
        after: Self.dayTimesState(after, ids: changedIDs, date: day)),
      deviceId: deviceId)
    return DayTimesUndo(date: day, before: before.filter { after[$0.key] != nil }, after: after)
  }

  // MARK: - Reads

  /// Every task with a time on a day from `start` through `end`, finished ones
  /// included and cancelled, parked, or trashed ones left out, ordered by day,
  /// then start.
  static func timedTasks(_ db: Database, from start: String, through end: String) throws
    -> [LorvexTask]
  {
    let ids = try String.fetchAll(
      db,
      sql: """
        SELECT id FROM tasks
        WHERE planned_start_minutes IS NOT NULL
          AND planned_date >= ? AND planned_date <= ?
          AND archived_at IS NULL
          AND status IN (?, ?, ?)
        ORDER BY planned_date, planned_start_minutes, planned_end_minutes, id
        """,
      arguments: [start, end, StatusName.open, StatusName.inProgress, StatusName.completed])
    return try TaskResponse.loadEnrichedTasksJSON(db, taskIds: ids)
      .map(SwiftLorvexTaskDeserializers.task)
  }

  /// The ids among `ids` of tasks that exist, are not in the Trash, and are
  /// open or started.
  private static func unfinishedTaskIDs(_ db: Database, among ids: [String]) throws -> Set<String> {
    guard !ids.isEmpty else { return [] }
    let placeholders = ids.map { _ in "?" }.joined(separator: ", ")
    return Set(
      try String.fetchAll(
        db,
        sql: """
          SELECT id FROM tasks
          WHERE id IN (\(placeholders))
            AND archived_at IS NULL
            AND status IN (\(StatusName.actionableStatusSqlList))
          """,
        arguments: StatementArguments(ids)))
  }

  // MARK: - Changelog state

  private static func plannedStates(_ db: Database, ids: [String]) throws
    -> [String: DayTimesPlan]
  {
    guard !ids.isEmpty else { return [:] }
    let placeholders = ids.map { _ in "?" }.joined(separator: ", ")
    let rows = try Row.fetchAll(
      db,
      sql: """
        SELECT id, planned_date, planned_start_minutes, planned_end_minutes
        FROM tasks WHERE id IN (\(placeholders))
        """,
      arguments: StatementArguments(ids))
    var states: [String: DayTimesPlan] = [:]
    for row in rows {
      let start: Int? = row["planned_start_minutes"]
      let end: Int? = row["planned_end_minutes"]
      var time: Range<Int>?
      if let start, let end, start < end { time = start..<end }
      states[row["id"]] = DayTimesPlan(date: row["planned_date"], time: time)
    }
    return states
  }

  /// The before or after state of a `daily_schedule` changelog row:
  /// `{"date": …, "tasks": [{"id", "planned_date", "planned_start_minutes",
  /// "planned_end_minutes"}]}` for each of `ids`, in order, with JSON null for
  /// an absent date or time.
  static func dayTimesState(_ states: [String: DayTimesPlan], ids: [String], date: String)
    -> JSONValue
  {
    .object([
      "date": .string(date),
      "tasks": .array(
        ids.map { id in
          let state = states[id]
          return .object([
            "id": .string(id),
            "planned_date": state?.date.map(JSONValue.string) ?? .null,
            "planned_start_minutes": state?.time.map { .int(Int64($0.lowerBound)) } ?? .null,
            "planned_end_minutes": state?.time.map { .int(Int64($0.upperBound)) } ?? .null,
          ])
        }),
    ])
  }

  // MARK: - Proposal mapping

  static func dayTimesProposal(
    _ db: Database, _ proposal: DayScheduleProposal.Proposal, sharesEventDetails: Bool
  ) throws -> DayTimesProposal {
    let carriedOver = proposal.carriedOver.prefix(DayTimesProposal.carriedOverLimit).map(\.id)
    let ids = proposal.slots.map(\.task.id) + proposal.unscheduled.map(\.id) + carriedOver
    let tasks = try TaskResponse.loadEnrichedTasksJSON(db, taskIds: ids)
      .map(SwiftLorvexTaskDeserializers.task)
    let byID = Dictionary(tasks.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    let workingStart = proposal.workingHours.start.minutesOfDay
    let workingEnd = max(proposal.workingHours.end.minutesOfDay, workingStart)
    func placements(_ slots: [DayScheduleProposal.Slot]) -> [DayTimesProposal.Placement] {
      slots.compactMap { slot in
        guard let task = byID[slot.task.id], slot.end > slot.start else { return nil }
        return DayTimesProposal.Placement(task: task, time: Int(slot.start)..<Int(slot.end))
      }
    }
    var result = DayTimesProposal(
      date: proposal.date.asString,
      workingHours: workingStart..<workingEnd,
      availableMinutes: Int(proposal.totalMinutesAvailable),
      longestFreeMinutes: Int(proposal.longestFreeMinutes),
      placements: placements(proposal.slots),
      events: proposal.events.compactMap { event in
        guard event.end > event.start else { return nil }
        let source: DayTimesProposal.Event.Source =
          event.source == .canonical ? .canonical : .provider
        return DayTimesProposal.Event(
          time: Int(event.start)..<Int(event.end),
          title: source == .provider && !sharesEventDetails ? nil : event.title,
          eventID: event.calendarEventId,
          source: source)
      },
      unscheduled: proposal.unscheduled.compactMap { byID[$0.id] })
    result.carriedOverCount = proposal.carriedOver.count
    result.carriedOver = carriedOver.compactMap { byID[$0] }
    if let preserved = proposal.keepingTimes {
      result.alternative = .init(
        placements: placements(preserved.slots), unscheduled: preserved.unscheduled.compactMap { byID[$0.id] })
    }
    return result
  }

  // MARK: - Dates and times

  private static func planningContext(
    _ db: Database, for day: String, field: String = "date", now: Date
  ) throws -> (timezone: String, today: String) {
    let zone = try WorkflowTimezone.activeTimezoneName(db) ?? WorkflowTimezone.deviceTimezoneName
    let today = Timezone.todayYmdForTimezoneName(now: now, timezoneName: zone, systemFallback: .current)
    guard day >= today else {
      throw LorvexCoreError.validation(
        field: field, message: "Choose today or a future date to plan task times.")
    }
    return (zone, today)
  }

  /// `date` as a canonical `YYYY-MM-DD` key; a malformed date is a validation
  /// error on `field`.
  static func canonicalDay(_ date: String, field: String = "date") throws -> String {
    guard
      case .success(let parsed) = IsoDate.parseIsoDate(
        date.trimmingCharacters(in: .whitespacesAndNewlines))
    else {
      throw LorvexCoreError.validation(
        field: field, message: "\(field) must be a valid YYYY-MM-DD date.")
    }
    return parsed.canonicalString
  }

  /// The earliest time a suggestion for `date` may place work. On today's date
  /// in `timezoneName` it is the current time rounded up to the next five
  /// minutes, so the suggestion starts from now instead of from a morning that
  /// has already passed. Any other date has no floor and packs from its
  /// working-hours start.
  static func proposalStartFloor(date: String, timezoneName: String, now: Date) -> TimeOfDay? {
    guard
      Timezone.todayYmdForTimezoneName(
        now: now, timezoneName: timezoneName, systemFallback: TimeZone.current) == date
    else { return nil }
    let minutes = localTimeOfDay(now: now, timezoneName: timezoneName).minutesOfDay
    return TimeOfDay.fromMinutesSaturating((minutes + 4) / 5 * 5)
  }
}

extension DayTimesPlan {
  func update(id: String) -> TaskUpdateInput {
    TaskUpdateInput(
      id: id, plannedDate: date.map { .set($0) } ?? .clear,
      plannedStartTime: time.map { .set(TimeOfDay.rangeBoundString($0.lowerBound)) } ?? .clear,
      plannedEndTime: time.map { .set(TimeOfDay.rangeBoundString($0.upperBound)) } ?? .clear)
  }
}
