import Foundation
import GRDB
import LorvexDomain
import LorvexRuntime
import LorvexStore
import LorvexWorkflow

extension SwiftLorvexCoreService: LorvexWidgetSnapshotSourceServicing {
  /// Captures every database-backed widget input under one snapshot
  /// transaction and one managed-storage shared cutover lease. The snapshot
  /// includes workspace identity, so the returned generation, workspace,
  /// sequence, rows, counts, briefing, task times, and calendar events all
  /// describe the same physical store revision.
  public func loadWidgetSnapshotSource(
    date: String?, includesNextDay: Bool
  ) async throws -> WidgetSnapshotSource {
    try readWorkspaceSnapshot { db, workspaceID in
      // Capture the logical day only after entering the SQLite transaction.
      // Production passes nil so the persisted product timezone, not the host
      // device timezone, owns the boundary and no caller-to-await midnight race
      // can mix two days.
      let logicalDay = try date ?? WorkflowTimezone.todayYmdForConn(db)
      let timezone = try WorkflowTimezone.anchoredTimezoneName(db)
      let today = try Self.loadTodaySnapshot(db, logicalDay: logicalDay, workspaceInstanceID: workspaceID)
      Self.afterWidgetTodayReadForTesting?()

      let habits = try Self.loadHabitsSnapshot(db, date: logicalDay)
      let listRows = try ListRepo.getAllListsWithCounts(db)
      let lists = ListCatalogSnapshot(
        lists: listRows.map(SwiftLorvexListDeserializers.list))
      let stats = try Self.loadWidgetStatsSource(db, date: logicalDay)
      let events = try Self.calendarTimelineEvents(db, from: logicalDay, to: logicalDay)
        .filter { $0.occurs(on: logicalDay) }
        .sortedForAgenda(on: logicalDay)
      let managedPath = self.openedManagedDatabasePathSnapshot()
      let storageGeneration =
        managedPath
        .flatMap { ManagedStorageGeneration.read(forDatabase: $0) } ?? 0

      return WidgetSnapshotSource(
        storageGeneration: storageGeneration,
        logicalDay: logicalDay,
        timezone: timezone,
        today: today,
        habits: habits,
        lists: lists,
        stats: stats,
        events: events,
        watchTerminalSequences: try WatchCommandLedger.terminalSequences(
          db, workspaceInstanceID: workspaceID.lowercased(),
          limit: LorvexWatchReplicaEnvelope.maximumCommandStreams),
        nextDay: includesNextDay
          ? try Self.nextDaySource(db, after: logicalDay, workspaceInstanceID: workspaceID) : nil)
    }
  }

  private static func nextDaySource(
    _ db: Database, after logicalDay: String, workspaceInstanceID: String
  ) throws -> WidgetSnapshotNextDaySource? {
    guard let next = LorvexDateFormatters.ymdUTCAddingDays(logicalDay, days: 1) else { return nil }
    return WidgetSnapshotNextDaySource(
      logicalDay: next,
      today: try loadTodaySnapshot(db, logicalDay: next, workspaceInstanceID: workspaceInstanceID),
      habits: try loadHabitsSnapshot(db, date: next),
      stats: try loadWidgetStatsSource(db, date: next))
  }

  static func loadWidgetStatsSource(
    _ db: Database, date: String? = nil
  ) throws -> WidgetStatsSource {
    let logicalDay = try date ?? WorkflowTimezone.todayYmdForConn(db)
    let completionWindow = try WorkflowTimezone.dayWindowUtcBoundsForConn(
      db, endingOn: logicalDay, spanDays: 1)
    let actionable = try TaskRepo.Read.getWidgetActionableCountRows(db, today: logicalDay)
      .compactMap { row in
        LorvexTask.Status(rawValue: row.status).map { status in
          WidgetStatsTask(
            id: row.id, status: status, listID: row.listId,
            dueDate: row.dueDate.flatMap(Self.storedDay),
            plannedDate: row.plannedDate.flatMap(Self.storedDay))
        }
      }
    let completed = try TaskRepo.Read.getCompletedTaskListCounts(
      db, startUtc: completionWindow.startUtc, endUtc: completionWindow.endUtc)
    var completedTodayCount = 0
    var completedTodayCountsByList: [LorvexList.ID: Int] = [:]
    for row in completed {
      completedTodayCount += row.count
      completedTodayCountsByList[row.listId, default: 0] += row.count
    }
    return WidgetStatsSource(
      actionableTasks: actionable,
      completedTodayCount: completedTodayCount,
      completedTodayCountsByList: completedTodayCountsByList)
  }

  /// A stored `YYYY-MM-DD` day as the UTC midnight ``LorvexTask`` dates use,
  /// read the way the task deserializer reads it.
  private static func storedDay(_ raw: String) -> Date? {
    LorvexDateFormatters.utcMidnight(ofDayKey: raw) ?? LorvexDateFormatters.ymdUTC.date(from: raw)
  }
}
