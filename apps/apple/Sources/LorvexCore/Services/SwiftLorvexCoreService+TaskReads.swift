import GRDB
import LorvexDomain
import LorvexRuntime
import LorvexStore
import LorvexWorkflow

extension SwiftLorvexCoreService {
  /// Builds the `TodaySnapshot` from the day's pool, enriching each task so tags /
  /// checklist / reminders / lateness match the stable MCP/UI shape. See
  /// ``TodaySnapshot/tasks`` for what the day owns.
  public func loadToday() async throws -> TodaySnapshot {
    try readWorkspaceSnapshot { db, workspaceID in
      try Self.loadTodaySnapshot(db, workspaceInstanceID: workspaceID)
    }
  }

  /// On an established workspace, rows, sequence and identity all come from
  /// one SQLite read transaction. Only a fresh database needs the writer to
  /// mint its identity. Both paths retain the managed-store cutover checks.
  func readWorkspaceSnapshot<T>(_ body: @Sendable (Database, String) throws -> T) throws -> T {
    try withStorageCutoverRetry {
      let (deviceID, _) = try writeState()
      Self.afterWriteStateBarrierForTesting?()
      let snapshot: T? = try read { db in
        try self.assertCommittingDatabaseIdentity(db, expected: deviceID)
        guard let id = try SyncCheckpoints.get(db, key: SyncCheckpoints.keyDatabaseInstanceId)
        else { return nil }
        return try body(db, id)
      }
      if let snapshot { return snapshot }
      return try withWatchCommandMaintenanceWrite { db in
        try body(db, SyncCheckpoints.getOrCreateDatabaseInstanceId(db))
      }
    }
  }

  public func loadTask(id: LorvexTask.ID) async throws -> LorvexTask {
    try read { db in
      try Self.loadTaskMapped(db, id: id)
    }
  }

  public func loadWidgetStatsSource() async throws -> WidgetStatsSource {
    try read { db in
      try Self.loadWidgetStatsSource(db)
    }
  }

  public func loadCompletedTodayTasks() async throws -> [LorvexTask] {
    try read { db in
      let logicalDay = try WorkflowTimezone.todayYmdForConn(db)
      let window = try WorkflowTimezone.dayWindowUtcBoundsForConn(db, endingOn: logicalDay, spanDays: 1)
      let rows = try TaskRepo.Read.getCompletedTasks(db, startUtc: window.startUtc, endUtc: window.endUtc)
      return try Self.enrich(db, rows: rows)
    }
  }

  public func loadSearchIndexTasks() async throws -> [TaskSearchIndexEntry] {
    try read { db in
      try TaskRepo.Read.getSearchIndexTasks(db).map { row in
        TaskSearchIndexEntry(
          id: row.id, title: row.title,
          dueDate: row.dueDate.flatMap { LorvexDateFormatters.utcMidnight(ofDayKey: $0.asString) })
      }
    }
  }

  public func deferHistory(taskID: LorvexTask.ID, limit: Int) async throws
    -> [TaskDeferHistoryEntry]
  {
    guard limit > 0 else { return [] }
    return try read { db in
      try AiChangelogDeferHistory.deferHistory(db, taskId: taskID, limit: limit).map { row in
        TaskDeferHistoryEntry(
          deferredAt: row.deferredAt,
          structuredReason: row.structuredReason,
          note: row.note,
          initiatedBy: row.initiatedBy)
      }
    }
  }

  /// Load + enrich a task by id, mapping to `LorvexTask`. Throws
  /// `LorvexCoreError.taskNotFound` when the row is absent.
  static func loadTaskMapped(_ db: Database, id: String) throws -> LorvexTask {
    guard try TaskRepo.Read.getTask(db, taskId: TaskId(trusted: id)) != nil else {
      throw LorvexCoreError.taskNotFound
    }
    let enriched = try TaskResponse.loadEnrichedTaskJSON(db, taskId: TaskId(trusted: id))
    return try SwiftLorvexTaskDeserializers.task(enriched)
  }

  /// Build a `TodaySnapshot` from a mid-transaction `Database` — the synchronous
  /// core of `loadToday`, reused by the lifecycle/batch funnels so the rich
  /// return reflects the just-committed state without a second connection.
  static func loadTodaySnapshot(
    _ db: Database, logicalDay: String? = nil, workspaceInstanceID: String? = nil
  ) throws -> TodaySnapshot {
    let workspaceInstanceID = try workspaceInstanceID ?? SyncCheckpoints.getOrCreateDatabaseInstanceId(db)
    let resolvedLogicalDay = try logicalDay ?? WorkflowTimezone.todayYmdForConn(db)
    let timezone = try WorkflowTimezone.anchoredTimezoneName(db)
    // The day pool, NOT the overview's top-by-priority slice. The overview
    // answers "what matters most overall" and caps itself, which is right for a
    // summary and wrong for a day: it admits undated backlog and future-dated
    // work, and hides whatever falls past the cap.
    let tasks = try Self.enrich(
      db, rows: TaskRepo.Read.getTodayPoolTasks(db, today: resolvedLogicalDay))
    let blockedTaskIDs = try TaskRepo.Read.blockedTaskIDs(db, among: tasks.map(\.id))
    let inProgressTasks = try Self.enrich(db, rows: TaskRepo.Read.getInProgressTasks(db))
    // Just the count: the day surface's headline is the only thing this snapshot
    // takes from the workspace-wide picture, so it reads that number directly
    // instead of building the whole overview aggregate to use one field.
    let openCount = Int(try TaskRepo.Read.countActionableTasks(db))
    let summary: String
    switch openCount {
    case 0: summary = "All clear."
    case 1: summary = "1 open task."
    default: summary = "\(openCount) open tasks."
    }
    let note = try DailyBriefingRepo.note(db, date: resolvedLogicalDay)
    var snapshot = TodaySnapshot(
      summary: summary,
      tasks: tasks,
      briefing: note?.text.trimmedNilIfEmpty,
      inProgressTasks: inProgressTasks,
      blockedTaskIDs: blockedTaskIDs,
      workspaceInstanceID: workspaceInstanceID,
      logicalDay: resolvedLogicalDay,
      timezone: timezone,
      localChangeSequence: Int(try LocalChangeSeq.read(db)))
    snapshot.briefingUpdatedAt = note.flatMap { TaskReminderDateTime.instant(from: $0.updatedAt) }
    // The mobile local inbox is only exercised with development fixtures.
    #if os(macOS) || (os(iOS) && DEBUG)
      snapshot.suggestions = try Self.pendingTaskSuggestions(db, day: resolvedLogicalDay)
    #endif
    return snapshot
  }
}
