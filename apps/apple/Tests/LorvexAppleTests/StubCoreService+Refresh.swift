import Foundation
import LorvexCore
import LorvexMobile
import Testing

extension StubCoreService {
  func loadToday() async throws -> TodaySnapshot {
    loadTodayCallCount += 1
    loadTodayAppliedInboundBatchCounts.append(appliedInboundBatchCount())
    if let loadTodayError {
      throw loadTodayError
    }
    // Capture the result BEFORE gating so a gated caller returns the data as
    // of its entry — modelling an older read whose completion lands after a
    // newer read committed.
    let result: TodaySnapshot
    if let todayOverride {
      result = todayOverride
    } else {
      result = try await preview.loadToday()
    }
    if let loadTodayGate {
      await loadTodayGate()
    }
    return result
  }
  func loadWeeklyReview() async throws -> WeeklyReviewSnapshot {
    if let loadWeeklyReviewError {
      throw loadWeeklyReviewError
    }
    return try await preview.loadWeeklyReview()
  }
  func createTask(title: String, notes: String) async throws -> LorvexTask {
    createdTaskTitles.append(title)
    return try await preview.createTask(title: title, notes: notes)
  }
  func createTask(_ draft: TaskCreateDraft) async throws -> LorvexTask {
    createdTaskTitles.append(draft.title)
    await createTaskGate?()
    if let createTaskError {
      throw createTaskError
    }
    return try await preview.createTask(draft)
  }
  func batchCreateTasks(_ drafts: [TaskCreateDraft]) async throws -> [LorvexTask] {
    try await preview.batchCreateTasks(drafts)
  }
  func batchUpdateTasks(_ drafts: [TaskUpdateDraft]) async throws -> [LorvexTask] {
    try await preview.batchUpdateTasks(drafts)
  }
  func batchCancelTasks(ids: [LorvexTask.ID], cancelSeries: Bool) async throws
    -> TaskBatchCancelByIdResult
  {
    try await preview.batchCancelTasks(ids: ids, cancelSeries: cancelSeries)
  }
  func completeTask(id: LorvexTask.ID) async throws -> TodaySnapshot {
    if completeTaskDelayNanoseconds > 0 {
      try await Task.sleep(nanoseconds: completeTaskDelayNanoseconds)
    }
    if let completeTaskGate { await completeTaskGate() }
    if let completeTaskError { throw completeTaskError }
    return try await preview.completeTask(id: id)
  }
  func cancelTask(id: LorvexTask.ID) async throws -> TodaySnapshot {
    try await preview.cancelTask(id: id)
  }
  func reopenTask(id: LorvexTask.ID) async throws -> TodaySnapshot {
    try await preview.reopenTask(id: id)
  }
  func startTask(id: LorvexTask.ID) async throws -> TodaySnapshot {
    try await preview.startTask(id: id)
  }
  func pauseTask(id: LorvexTask.ID) async throws -> TodaySnapshot {
    try await preview.pauseTask(id: id)
  }
  func deferTask(id: LorvexTask.ID, until date: Date, reason: String?, note: String?) async throws
    -> TodaySnapshot
  {
    try await preview.deferTask(id: id, until: date, reason: reason, note: note)
  }
  func completeTaskReturningTask(id: LorvexTask.ID) async throws -> LorvexTask {
    try await preview.completeTaskReturningTask(id: id)
  }
  func startTaskReturningTask(id: LorvexTask.ID) async throws -> LorvexTask {
    try await preview.startTaskReturningTask(id: id)
  }
  func pauseTaskReturningTask(id: LorvexTask.ID) async throws -> LorvexTask {
    try await preview.pauseTaskReturningTask(id: id)
  }
  func cancelTaskReturningTask(id: LorvexTask.ID) async throws -> LorvexTask {
    try await preview.cancelTaskReturningTask(id: id)
  }
  func reopenTaskReturningTask(id: LorvexTask.ID) async throws -> LorvexTask {
    try await preview.reopenTaskReturningTask(id: id)
  }
  func deferTaskReturningTask(
    id: LorvexTask.ID, until date: Date, reason: String?, note: String?
  ) async throws -> LorvexTask {
    try await preview.deferTaskReturningTask(id: id, until: date, reason: reason, note: note)
  }
  func searchTasks(
    query: String, status: String, listID: String?, priority: Int?, requiresScheduledDate: Bool,
    limit: Int, offset: Int
  ) async throws -> TaskSearchResult {
    try await preview.searchTasks(
      query: query, status: status, listID: listID, priority: priority,
      requiresScheduledDate: requiresScheduledDate, limit: limit, offset: offset)
  }

  func searchActionableTasks(
    query: String, listID: String?, priority: Int?, deferred: Bool, limit: Int, offset: Int
  ) async throws -> TaskSearchResult {
    try await preview.searchActionableTasks(
      query: query, listID: listID, priority: priority, deferred: deferred, limit: limit, offset: offset)
  }

  func listTasks(query: TaskListQueryRequest) async throws -> TaskPageResult {
    listTasksCallCount += 1
    if let listTasksError { throw listTasksError }
    if let listTasksGate { await listTasksGate() }
    return try await preview.listTasks(query: query)
  }

  func searchTasks(query: String, status: String, limit: Int, offset: Int) async throws
    -> TaskSearchResult
  {
    if let searchTasksGate { try await searchTasksGate(query) }
    return try await preview.searchTasks(query: query, status: status, limit: limit, offset: offset)
  }
  func listTasks(
    status: String,
    listID: LorvexList.ID?,
    priority: Int?,
    text: String?,
    limit: Int,
    offset: Int
  ) async throws -> TaskPageResult {
    try await listTasks(
      query: TaskListQueryRequest(
        status: status, listID: listID, priority: priority, text: text, limit: limit, offset: offset))
  }
  func getScheduledTasks(from: String, to: String, limit: Int) async throws -> [LorvexTask] {
    scheduledTasksCallCount += 1
    return try await preview.getScheduledTasks(from: from, to: to, limit: limit)
  }
  func loadAgendaTasks(from first: String, to last: String) async throws -> [LorvexTask] {
    scheduledTasksCallCount += 1
    return try await preview.loadAgendaTasks(from: first, to: last)
  }
  func getHiddenScheduledTasks(limit: Int, offset: Int) async throws -> TaskPageResult {
    try await preview.getHiddenScheduledTasks(limit: limit, offset: offset)
  }
  func getTasksWithUpcomingReminders(hoursAhead: Int, limit: Int) async throws -> [LorvexTask] {
    upcomingReminderTaskCallCount += 1
    if let upcomingReminderTasksError {
      throw upcomingReminderTasksError
    }
    return try await preview.getTasksWithUpcomingReminders(hoursAhead: hoursAhead, limit: limit)
  }
  func getDeferredTasks(listID: LorvexList.ID?, limit: Int, offset: Int) async throws
    -> TaskPageResult
  {
    try await preview.getDeferredTasks(listID: listID, limit: limit, offset: offset)
  }
  func blockedTaskIDs(among taskIDs: [LorvexTask.ID]) async throws -> Set<LorvexTask.ID> {
    try await preview.blockedTaskIDs(among: taskIDs)
  }
  func taskIDsWaiting(on taskID: LorvexTask.ID) async throws -> Set<LorvexTask.ID> {
    try await preview.taskIDsWaiting(on: taskID)
  }

  func openOccurrence(inSeriesOf taskID: LorvexTask.ID) async throws -> LorvexTask? {
    try await preview.openOccurrence(inSeriesOf: taskID)
  }
}
