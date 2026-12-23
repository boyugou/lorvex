import Foundation
import LorvexCore
import LorvexSystemIntents
import Testing

@testable import LorvexSystemIntents

@Test
func reopenTaskIntentUsesReopenableTaskEntity() {
  let intent = ReopenLorvexTaskIntent(
    task: LorvexReopenableTaskEntity(id: "closed-task-id", title: "Closed task", status: "cancelled")
  )
  #expect(intent.task.id == "closed-task-id")
  #expect(intent.task.title == "Closed task")
  #expect(ReopenLorvexTaskIntent.openAppWhenRun == false)
}

@Test
func reopenableTaskEntityQuerySuggestsOnlyClosedTasks() async throws {
  let core = try await makeSeededInMemoryCore()
  let open = try await core.createTask(title: "Open shortcut task", notes: "")
  let completed = try await core.createTask(title: "Completed shortcut task", notes: "")
  let cancelled = try await core.createTask(title: "Cancelled shortcut task", notes: "")
  let deferred = try await core.createTask(title: "Deferred shortcut task", notes: "")
  _ = try await core.completeTask(id: completed.id)
  _ = try await core.cancelTask(id: cancelled.id)
  _ = try await core.deferTask(id: deferred.id, until: Date(timeIntervalSince1970: 1_779_494_400))

  let suggested = try await LorvexReopenableTaskEntityQuery.suggestedEntities(core: core)

  #expect(!suggested.contains { $0.id == open.id })
  #expect(suggested.contains { $0.id == completed.id && $0.status == "completed" })
  #expect(suggested.contains { $0.id == cancelled.id && $0.status == "cancelled" })
  // A deferred task stays open (defer pushes planned_date), so it is not
  // reopenable and never appears in suggestions.
  #expect(!suggested.contains { $0.id == deferred.id })
}

@Test
func reopenableTaskEntityQueryUsesFullCorpusInsteadOfTodaySnapshot() async throws {
  let core = StubCoreService(preview: try await makeSeededInMemoryCore())
  core.loadTodayError = .unsupportedOperation("loadToday must not feed reopenable task suggestions")
  let completed = try await core.createTask(title: "Completed offscreen shortcut task", notes: "")
  let cancelled = try await core.createTask(title: "Cancelled offscreen shortcut task", notes: "")
  let deferred = try await core.createTask(title: "Deferred offscreen shortcut task", notes: "")
  _ = try await core.completeTask(id: completed.id)
  _ = try await core.cancelTask(id: cancelled.id)
  _ = try await core.deferTask(id: deferred.id, until: Date(timeIntervalSince1970: 1_779_494_400))

  let suggested = try await LorvexReopenableTaskEntityQuery.suggestedEntities(core: core)
  let matches = try await LorvexReopenableTaskEntityQuery.entities(matching: "offscreen", core: core)

  #expect(suggested.contains { $0.id == completed.id && $0.status == "completed" })
  #expect(suggested.contains { $0.id == cancelled.id && $0.status == "cancelled" })
  // The deferred task stays open and is not reopenable.
  #expect(!suggested.contains { $0.id == deferred.id })
  #expect(matches.map(\.id).contains(completed.id))
  #expect(matches.map(\.id).contains(cancelled.id))
  #expect(!matches.map(\.id).contains(deferred.id))
}

@Test
func theReopenPickerFindsATaskFinishedLastAmongManyOthers() async throws {
  let core = try SwiftLorvexCoreService.inMemory()
  let urgent = try await core.batchCreateTasks(
    (1...55).map { TaskCreateDraft(title: "Report \($0)", notes: "", listID: nil, priority: .p1) })
  let last = try await core.createTask(TaskCreateDraft(title: "Report for Ana", notes: "", listID: nil, priority: .p3))
  _ = try await core.batchCompleteTasks(ids: urgent.map(\.id))
  try await Task.sleep(for: .milliseconds(5))
  _ = try await core.completeTask(id: last.id)
  _ = try await core.batchCreateTasks(
    (1...55).map { TaskCreateDraft(title: "Report draft \($0)", notes: "", listID: nil, priority: .p1) })

  let suggested = try await LorvexReopenableTaskEntityQuery.suggestedEntities(core: core)
  #expect(suggested.first?.id == last.id)
  let matches = try await LorvexReopenableTaskEntityQuery.entities(matching: "report", core: core)
  #expect(matches.count == 50, "unfinished matches take no places")
}
