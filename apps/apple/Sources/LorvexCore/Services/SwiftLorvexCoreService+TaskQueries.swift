import Foundation
import GRDB
import LorvexDomain
import LorvexStore
import LorvexWorkflow

/// `LorvexTaskServicing` query methods over the
/// pure-Swift core's `TaskRepo` read paths. Results are mapped onto the app's
/// stable model types via `SwiftLorvexTaskDeserializers`, with the
/// `returned` / `nextOffset` / `truncated` pagination metadata derived alongside.
extension SwiftLorvexCoreService {
  static func taskIntakeAdviceItem(from json: JSONValue) -> TaskIntakeAdviceItem? {
    guard case let .object(fields) = json,
      case let .string(code) = fields["code"] ?? .null,
      case let .string(severity) = fields["severity"] ?? .null,
      case let .string(message) = fields["message"] ?? .null
    else { return nil }
    return TaskIntakeAdviceItem(code: code, severity: severity, message: message)
  }

  public func getUpcomingTasks(daysAhead: Int, limit: Int) async throws -> [LorvexTask] {
    try await getUpcomingTaskPage(daysAhead: daysAhead, limit: limit, offset: 0).tasks
  }

  public func getUpcomingTaskPage(daysAhead: Int, limit: Int, offset: Int) async throws
    -> TaskPageResult
  {
    return try read { db in
      let todayString = try WorkflowTimezone.todayYmdForConn(db)
      let today: IsoDate.YMD
      switch IsoDate.parseIsoDate(todayString) {
      case .success(let ymd): today = ymd
      case .failure(let error): throw StoreError.invariant(error.description)
      }
      let predicate = UpcomingPredicate(fromDate: today, days: UInt32(clamping: max(1, daysAhead)))
      let clampedLimit = min(max(1, limit), 500)
      // Upper-bound the offset so the UInt32 narrowing below can never trap on a
      // hostile/huge `offset` from an MCP client (saturates instead of crashing).
      let clampedOffset = min(max(0, offset), Int(UInt32.max))
      let page = Pagination(limit: UInt32(clampedLimit), offset: UInt32(clampedOffset))
      let rows = try TaskRepo.Read.getUpcomingTasks(db, predicate: predicate, page: page)
      let total = try TaskRepo.Read.countUpcomingTasks(db, predicate: predicate)
      let tasks = try Self.enrich(db, rows: rows)
      return Self.pageResult(
        tasks: tasks,
        totalMatching: Int(total),
        limit: clampedLimit,
        offset: clampedOffset
      )
    }
  }

  public func getScheduledTasks(from: String, to: String, limit: Int) async throws -> [LorvexTask] {
    try read { db in
      let clampedLimit = min(max(1, limit), CalendarGridModel.windowTaskLimit)
      // The calendar lane's day is planned-first with a deadline fallback —
      // `planned_date ?? due_date`, mirroring the reference product's
      // calendar controller. Filtering due_date alone hid every app-planned
      // task from the week view (app writes set planned_date only).
      let query = TaskRepo.ListTasksQuery(
        status: .all,
        scheduledRange: .init(from: from, to: to),
        limit: UInt32(clampedLimit),
        offset: 0)
      let result = try TaskRepo.Read.listTasks(db, query: query)
      return try Self.enrich(db, rows: result.rows)
    }
  }

  public func loadAgendaTasks(from first: String, to last: String) async throws -> [LorvexTask] {
    try read { db in
      let query = TaskRepo.ListTasksQuery(
        status: .actionable,
        scheduledRange: .init(from: first, to: last), limit: .max, offset: 0)
      let result = try TaskRepo.Read.listTasks(db, query: query)
      return try Self.enrich(db, rows: result.rows)
    }
  }

  public func getHiddenScheduledTasks(limit: Int, offset: Int) async throws -> TaskPageResult {
    try read { db in
      let today = try WorkflowTimezone.todayYmdForConn(db)
      let clampedLimit = min(max(1, limit), 500)
      // Upper-bound the offset so the UInt32 narrowing below can never trap on a
      // hostile/huge `offset` (saturates instead of crashing).
      let clampedOffset = min(max(0, offset), Int(UInt32.max))
      let rows = try TaskRepo.Read.getScheduledTasks(
        db, today: today, limit: UInt32(clampedLimit), offset: UInt32(clampedOffset))
      let total = try TaskRepo.Read.countScheduledTasks(db, today: today)
      let tasks = try Self.enrich(db, rows: rows)
      return Self.pageResult(
        tasks: tasks, totalMatching: Int(total), limit: clampedLimit, offset: clampedOffset)
    }
  }

  public func listTasks(
    status: String,
    listID: LorvexList.ID?,
    priority: Int?,
    text: String?,
    limit: Int,
    offset: Int
  ) async throws -> TaskPageResult {
    return try read { db in
      let clampedLimit = min(max(1, limit), 500)
      // Upper-bound the offset so the UInt32 narrowing below can never trap on a
      // hostile/huge `offset` from an MCP client (saturates instead of crashing).
      let clampedOffset = min(max(0, offset), Int(UInt32.max))
      let latestFirst = TaskListQueryRequest.finishedStatuses.contains(status)
      let query = TaskRepo.ListTasksQuery(
        listId: listID,
        status: Self.statusListFilter(status),
        priority: priority.map { UInt8(max(1, min(3, $0))) },
        text: text,
        sortBy: latestFirst ? .finishedAt : .priorityDue,
        sortDirection: latestFirst ? .desc : .asc,
        limit: UInt32(clampedLimit),
        offset: UInt32(clampedOffset))
      let result = try TaskRepo.Read.listTasks(db, query: query)
      let tasks = try Self.enrich(db, rows: result.rows)
      return Self.pageResult(
        tasks: tasks, totalMatching: Int(result.totalMatching),
        limit: clampedLimit, offset: clampedOffset)
    }
  }

  public func listTasks(query request: TaskListQueryRequest) async throws -> TaskPageResult {
    return try read { db in
      let clampedLimit = min(max(1, request.limit), 500)
      let clampedOffset = max(0, request.offset)
      let availability = Self.availabilityFilter(request.availability)
      // `today` anchors the defer-until visibility predicate; only computed when
      // a non-`all` availability filter is requested (buildWhereClause ignores
      // it otherwise), so a plain list never pays the timezone lookup.
      let today = availability == .all ? nil : try WorkflowTimezone.todayYmdForConn(db)
      var query = TaskRepo.ListTasksQuery(
        listId: request.listID.trimmedNilIfEmpty,
        status: Self.statusListFilter(request.status),
        priority: request.priority.map { UInt8(max(1, min(3, $0))) },
        dueRange: try Self.dayRange(from: request.dueFrom, to: request.dueTo, of: "due"),
        plannedRange: try Self.dayRange(from: request.plannedFrom, to: request.plannedTo, of: "planned"),
        scheduledRange: try Self.dayRange(from: request.scheduledFrom, to: request.scheduledTo, of: "scheduled"),
        requiresScheduledDate: request.requiresScheduledDate,
        completedRange: try Self.instantRange(
          db, from: request.completedFrom, to: request.completedTo, of: "completed"),
        createdRange: try Self.instantRange(db, from: request.createdFrom, to: request.createdTo, of: "created"),
        updatedRange: try Self.instantRange(db, from: request.updatedFrom, to: request.updatedTo, of: "updated"),
        availableFromRange: try Self.dayRange(
          from: request.availableFromFrom, to: request.availableFromTo, of: "available_from"),
        duePresence: Self.dateFilter(request.duePresence),
        plannedPresence: Self.dateFilter(request.plannedPresence),
        availability: availability,
        today: today,
        tags: request.tags,
        text: request.text.trimmedNilIfEmpty,
        blocking: .fromFlags(
          blockedOnly: request.blockedOnly, blockingOthers: request.blockingOthers),
        delegation: Self.delegationFilter(request.delegation),
        sortBy: Self.taskListSortBy(request.sortBy),
        sortDirection: Self.sortDirection(request.sortDirection),
        limit: UInt32(clampedLimit),
        offset: UInt32(clampedOffset))
      query.excludesDeferred = request.excludesDeferred
      if request.addingToToday { query.addingToToday = try WorkflowTimezone.todayYmdForConn(db) }
      let result = try TaskRepo.Read.listTasks(db, query: query)
      let tasks = try Self.enrich(db, rows: result.rows)
      return Self.pageResult(
        tasks: tasks, totalMatching: Int(result.totalMatching),
        limit: clampedLimit, offset: clampedOffset)
    }
  }

  public func searchTasks(query: String, status: String, limit: Int, offset: Int) async throws
    -> TaskSearchResult
  {
    try await searchTasks(
      query: query, status: status, listID: nil, priority: nil,
      requiresScheduledDate: false, limit: limit, offset: offset)
  }

  public func searchTasks(
    query: String, status: String, listID: String?, priority: Int?, requiresScheduledDate: Bool,
    limit: Int, offset: Int
  ) async throws -> TaskSearchResult {
    let predicate = SearchPredicate(
      query: query, statusFilter: Self.statusSearchFilter(status), listFilter: listID.map { [$0] },
      priority: priority, requiresScheduledDate: requiresScheduledDate)
    return try searchTaskPage(predicate, limit: limit, offset: offset)
  }

  public func searchActionableTasks(
    query: String, listID: String?, priority: Int?, deferred: Bool, limit: Int, offset: Int
  ) async throws -> TaskSearchResult {
    var predicate = SearchPredicate(
      query: query, statusFilter: Self.statusSearchFilter(LorvexTask.Status.actionableFilter),
      listFilter: listID.map { [$0] }, priority: priority)
    predicate.previouslyDeferred = deferred
    return try searchTaskPage(predicate, limit: limit, offset: offset)
  }

  private func searchTaskPage(
    _ request: SearchPredicate, limit: Int, offset: Int
  ) throws -> TaskSearchResult {
    return try read { db in
      let clampedLimit = min(max(1, limit), 500)
      // Upper-bound the offset so the UInt32 narrowing below can never trap on a
      // hostile/huge `offset` from an MCP client (saturates instead of crashing).
      let clampedOffset = min(max(0, offset), Int(UInt32.max))
      var predicate = request
      if predicate.previouslyDeferred == false {
        predicate.visibleOn = try WorkflowTimezone.todayYmdForConn(db)
      }
      let page = Pagination(limit: UInt32(clampedLimit), offset: UInt32(clampedOffset))
      let result = try TaskRepo.Search.searchTasksWithFallback(
        db, predicate: predicate, page: page)
      let tasks = try Self.enrich(db, rows: result.rows)
      let meta = Self.pagination(
        returned: tasks.count, totalMatching: Int(result.totalMatching),
        limit: clampedLimit, offset: clampedOffset)
      return TaskSearchResult(
        query: predicate.query,
        tasks: tasks,
        totalMatching: Int(result.totalMatching),
        returned: meta.returned,
        limit: clampedLimit,
        offset: clampedOffset,
        nextOffset: meta.nextOffset,
        truncated: meta.truncated)
    }
  }

  public func blockedTaskIDs(among taskIDs: [LorvexTask.ID]) async throws -> Set<LorvexTask.ID> {
    guard !taskIDs.isEmpty else { return [] }
    return try read { db in try TaskRepo.Read.blockedTaskIDs(db, among: taskIDs) }
  }

  public func taskIDsWaiting(on taskID: LorvexTask.ID) async throws -> Set<LorvexTask.ID> {
    try read { db in try TaskRepo.Read.taskIDsWaiting(db, on: taskID) }
  }

  public func openOccurrence(inSeriesOf taskID: LorvexTask.ID) async throws -> LorvexTask? {
    guard
      let id = try read({ db in try TaskRepo.Recurrence.openOccurrenceID(db, inSeriesOf: taskID) })
    else { return nil }
    return try await loadTask(id: id)
  }

  public func getDeferredTasks(listID: LorvexList.ID?, limit: Int, offset: Int) async throws
    -> TaskPageResult
  {
    try read { db in
      let clampedLimit = min(max(1, limit), 500)
      // Upper-bound the offset so the UInt32 narrowing below can never trap on a
      // hostile/huge `offset` from an MCP client (saturates instead of crashing).
      let clampedOffset = min(max(0, offset), Int(UInt32.max))
      let page = Pagination(limit: UInt32(clampedLimit), offset: UInt32(clampedOffset))
      let rows = try TaskRepo.Read.getDeferredTasks(db, listId: listID, page: page)
      let total = try TaskRepo.Read.countDeferredTasks(db, listId: listID)
      let tasks = try Self.enrich(db, rows: rows)
      return Self.pageResult(
        tasks: tasks, totalMatching: Int(total), limit: clampedLimit, offset: clampedOffset)
    }
  }

  public func getDueTaskReminders(asOf: String?, limit: Int) async throws -> [TaskReminderWithTask] {
    try read { db in
      let now = asOf ?? SyncTimestampFormat.syncTimestampNow()
      let result = try TaskRepo.Reminders.getDueTaskReminders(
        db, now: now, limit: UInt32(min(max(1, limit), 500)))
      return result.rows.map(Self.reminderWithTask)
    }
  }

  @discardableResult
  public func markDueTaskRemindersDelivered(asOf: Date) async throws -> Int {
    try write { db in
      try TaskRepo.Reminders.markDueRemindersDelivered(
        db, now: SyncTimestampFormat.formatSyncTimestamp(asOf))
    }
  }

  public func replaceArmedTaskReminders(reminderIDs: [String], asOf: Date) async throws {
    try write { db in
      try TaskRepo.Reminders.replaceRemindersArmed(
        db, armedReminderIDs: reminderIDs,
        armedAt: SyncTimestampFormat.formatSyncTimestamp(asOf))
    }
  }

  /// The most hours ahead an upcoming-reminder query reads: a hundred years. A
  /// larger request reads as that, which keeps the horizon's arithmetic far
  /// from overflow.
  static let maxReminderHorizonHours = 100 * 366 * 24

  private static func reminderHorizon(from now: Date, hoursAhead: Int) -> Date {
    let hours = min(max(1, hoursAhead), maxReminderHorizonHours)
    return now.addingTimeInterval(TimeInterval(hours * 3600))
  }

  public func getUpcomingTaskReminders(hoursAhead: Int, limit: Int) async throws
    -> [TaskReminderWithTask]
  {
    try read { db in
      let now = Date()
      let horizon = Self.reminderHorizon(from: now, hoursAhead: hoursAhead)
      let result = try TaskRepo.Reminders.getUpcomingTaskRemindersUntil(
        db,
        now: SyncTimestampFormat.formatSyncTimestamp(now),
        horizon: SyncTimestampFormat.formatSyncTimestamp(horizon),
        limit: UInt32(min(max(1, limit), 500)))
      return result.rows.map(Self.reminderWithTask)
    }
  }

  public func getTasksWithUpcomingReminders(hoursAhead: Int, limit: Int) async throws
    -> [LorvexTask]
  {
    try read { db in
      let now = Date()
      let horizon = Self.reminderHorizon(from: now, hoursAhead: hoursAhead)
      let result = try TaskRepo.Reminders.getUpcomingTaskRemindersUntil(
        db,
        now: SyncTimestampFormat.formatSyncTimestamp(now),
        horizon: SyncTimestampFormat.formatSyncTimestamp(horizon),
        limit: UInt32(min(max(1, limit), 500)))
      var seen = Set<String>()
      var rows = [TaskRow]()
      for reminder in result.rows where seen.insert(reminder.taskId).inserted {
        if let task = try TaskRepo.Read.getTask(db, taskId: TaskId(trusted: reminder.taskId)) {
          rows.append(task)
        }
      }
      return try Self.enrich(db, rows: rows)
    }
  }

}
