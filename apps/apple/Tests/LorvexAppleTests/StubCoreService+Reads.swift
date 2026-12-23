import Foundation
import LorvexCore
import LorvexMobile
import Testing

extension StubCoreService {
  func loadTimedTasks(from start: String, through end: String) async throws -> [LorvexTask] {
    try await preview.loadTimedTasks(from: start, through: end)
  }
  func loadLists() async throws -> ListCatalogSnapshot {
    loadListsCallCount += 1
    if let loadListsError {
      throw loadListsError
    }
    return try await preview.loadLists()
  }
  func loadListDetail(id: LorvexList.ID, limit: Int, offset: Int) async throws -> ListDetailSnapshot {
    try await preview.loadListDetail(id: id, limit: limit, offset: offset)
  }
  func loadHabits(date: String) async throws -> HabitCatalogSnapshot {
    loadHabitsCallCount += 1
    return try await preview.loadHabits(date: date)
  }
  func reorderLists(orderedIDs: [LorvexList.ID]) async throws -> ListCatalogSnapshot {
    try await preview.reorderLists(orderedIDs: orderedIDs)
  }
  func reorderHabits(orderedIDs: [LorvexHabit.ID], date: String) async throws
    -> HabitCatalogSnapshot
  {
    try await preview.reorderHabits(orderedIDs: orderedIDs, date: date)
  }
  func loadCalendarTimeline(from: String, to: String) async throws -> CalendarTimelineSnapshot {
    loadCalendarTimelineCallCount += 1
    if let loadCalendarTimelineGate { await loadCalendarTimelineGate(from, to) }
    if let loadCalendarTimelineError { throw loadCalendarTimelineError }
    return try await preview.loadCalendarTimeline(from: from, to: to)
  }
  func searchCalendarEvents(query: String, from: String?, to: String?, limit: Int?, offset: Int)
    async throws -> [CalendarTimelineEvent]
  {
    if let searchCalendarEventsError { throw searchCalendarEventsError }
    return try await preview.searchCalendarEvents(query: query, from: from, to: to, limit: limit, offset: offset)
  }
  func loadCalendarSearchIndex(from: String, to: String) async throws -> [CalendarSearchIndexEntry] {
    loadCalendarSearchIndexCallCount += 1
    return try await preview.loadCalendarSearchIndex(from: from, to: to)
  }
  func getCalendarEvent(id: CalendarTimelineEvent.ID) async throws -> CalendarTimelineEvent? {
    try await preview.getCalendarEvent(id: id)
  }
  func getCalendarEventForExternalProjection(
    id: CalendarTimelineEvent.ID
  ) async throws -> CalendarTimelineEvent? {
    try await preview.getCalendarEventForExternalProjection(id: id)
  }
  func loadDailyReview(date: String?) async throws -> DailyReviewEntry? {
    let review = try await preview.loadDailyReview(date: date)
    await loadDailyReviewGate?()
    return review
  }
  func planCalendarTask(_ reviewed: LorvexTask, on day: String, time: Range<Int>?) async throws -> ReviewTaskChange? {
    try await preview.planCalendarTask(reviewed, on: day, time: time)
  }

  func planUnscheduledTasks(ids: [String], on day: String) async throws -> [ReviewTaskChange] {
    try await preview.planUnscheduledTasks(ids: ids, on: day)
  }

  func parkReviewTaskInSomeday(id: LorvexTask.ID) async throws -> TaskBatchLifecycleResult? {
    try await preview.parkReviewTaskInSomeday(id: id)
  }

  func arrangeReviewTasks(
    _ tasks: [ReviewTaskSummary], reviewedOn day: String,
    destination: ReviewTaskDestination
  ) async throws -> [ReviewTaskChange] {
    try await preview.arrangeReviewTasks(tasks, reviewedOn: day, destination: destination)
  }

  func moveTodayOverflow(_ tasks: [ReviewTaskSummary], on day: String) async throws -> [ReviewTaskChange] {
    try await preview.moveTodayOverflow(tasks, on: day)
  }

  func rescheduleTasks(
    _ ids: [LorvexTask.ID], to destination: ReviewTaskDestination
  ) async throws -> TaskBatchLifecycleResult {
    try await preview.rescheduleTasks(ids, to: destination)
  }

  func restoreReviewTasks(_ changes: [ReviewTaskChange], undo: Bool) async throws {
    try await preview.restoreReviewTasks(changes, undo: undo)
  }

  func loadWeekShape(endingOn day: String, timeZone: TimeZone) async throws -> LorvexWeekShape {
    try await preview.loadWeekShape(endingOn: day, timeZone: timeZone)
  }

  func loadJournalFollowUpTasks(days: [String]) async throws -> [JournalFollowUpTask] {
    try await preview.loadJournalFollowUpTasks(days: days)
  }

  func loadCompletedReviewTasks(in period: ReviewCompletedPeriod) async throws -> [ReviewTaskSummary] {
    try await preview.loadCompletedReviewTasks(in: period)
  }

  func loadDaySummary(date: String, completedLimit: Int) async throws -> DayReviewSummary {
    await daySummaryReadGate?(date)
    return try await preview.loadDaySummary(date: date, completedLimit: completedLimit)
  }
  func importDailyReview(
    date: String,
    summary: String,
    mood: Int?,
    energyLevel: Int?,
    wins: String?,
    blockers: String?,
    learnings: String?,
    timezone: String?,
    updatedAt: String?,
    linkedTaskIDs: [String]?,
    linkedListIDs: [String]?
  ) async throws -> DailyReviewEntry {
    try await preview.importDailyReview(
      date: date,
      summary: summary,
      mood: mood,
      energyLevel: energyLevel,
      wins: wins,
      blockers: blockers,
      learnings: learnings,
      timezone: timezone,
      updatedAt: updatedAt,
      linkedTaskIDs: linkedTaskIDs,
      linkedListIDs: linkedListIDs
    )
  }
  func upsertDailyReview(
    date: String?, summary: String, mood: Int?, energyLevel: Int?, wins: String?,
    blockers: String?, learnings: String?, linkedTaskIDs: [String], linkedListIDs: [String]
  ) async throws -> DailyReviewEntry {
    try await preview.upsertDailyReview(
      date: date,
      summary: summary,
      mood: mood,
      energyLevel: energyLevel,
      wins: wins,
      blockers: blockers,
      learnings: learnings,
      linkedTaskIDs: linkedTaskIDs,
      linkedListIDs: linkedListIDs
    )
  }
  func upsertDailyReviewPreservingLinks(
    date: String?, summary: String, mood: Int?, energyLevel: Int?, wins: String?,
    blockers: String?, learnings: String?
  ) async throws -> DailyReviewEntry {
    await upsertDailyReviewGate?()
    if let upsertDailyReviewError { throw upsertDailyReviewError }
    return try await preview.upsertDailyReviewPreservingLinks(
      date: date, summary: summary, mood: mood, energyLevel: energyLevel,
      wins: wins, blockers: blockers, learnings: learnings)
  }
  func saveDailyReviewEdits(date: String, base: DailyReviewDraftFields, draft: DailyReviewDraftFields)
    async throws -> DailyReviewEntry
  {
    await upsertDailyReviewGate?()
    if let upsertDailyReviewError { throw upsertDailyReviewError }
    let saved = try await preview.saveDailyReviewEdits(date: date, base: base, draft: draft)
    await dailyReviewSaveResultGate?()
    return saved
  }
  func loadMemory() async throws -> MemorySnapshot {
    loadMemoryCallCount += 1
    try await loadMemoryGate?()
    return try await preview.loadMemory()
  }
  func loadRuntimeDiagnostics() async throws -> RuntimeDiagnosticsSnapshot {
    loadRuntimeDiagnosticsCallCount += 1
    if let loadRuntimeDiagnosticsError {
      throw loadRuntimeDiagnosticsError
    }
    return try await preview.loadRuntimeDiagnostics()
  }
  func loadSyncStatus() async throws -> SyncStatusSnapshot {
    loadSyncStatusCallCount += 1
    if let loadSyncStatusError {
      throw loadSyncStatusError
    }
    return try await preview.loadSyncStatus()
  }

  // MARK: Data-export reads — delegated so a test exercising export through
  // this stub gets the same complete categories as the backing core, rather
  // than a stub-specific hole.
  func loadTasksForDataExport() async throws -> [ExportTask] {
    try await preview.loadTasksForDataExport()
  }

  func loadTaskExportBundleForDataExport() async throws -> TaskDataExportBundle {
    try await preview.loadTaskExportBundleForDataExport()
  }
  func loadTagsForDataExport() async throws -> [ExportTag] {
    try await preview.loadTagsForDataExport()
  }
  func loadCalendarEventsForDataExport() async throws -> [ExportCalendarEvent] {
    try await preview.loadCalendarEventsForDataExport()
  }
  func loadCalendarBundleForDataExport() async throws -> ExportCalendarBundle {
    try await preview.loadCalendarBundleForDataExport()
  }
  func loadDailyBriefingsForDataExport() async throws -> [ExportDailyBriefing] {
    try await preview.loadDailyBriefingsForDataExport()
  }
  func loadTaskCalendarEventLinksForDataExport() async throws -> [ExportTaskCalendarEventLink] {
    try await preview.loadTaskCalendarEventLinksForDataExport()
  }
  func loadMemoryForDataExport() async throws -> [ExportMemoryEntry] {
    try await preview.loadMemoryForDataExport()
  }
}
