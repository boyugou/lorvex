import LorvexCore
@testable import LorvexMobile
import Testing

@MainActor
@Test
func mobileStoreAddsAndRemovesChecklistItemsThroughCore() async throws {
  let core = try await makeSeededInMemoryCore()
  let store = MobileStore(core: core, todayString: { "2026-05-23" })

  await store.refresh()
  let task = try #require(store.snapshot.today.tasks.first)

  let blankSaved = await store.addChecklistItem(taskID: task.id, text: "   ")
  #expect(!blankSaved)

  let initialCount = store.snapshot.today.tasks.first { $0.id == task.id }?.checklistItems.count ?? 0
  let added = await store.addChecklistItem(taskID: task.id, text: " Confirm native checklist ")
  let item = try #require(
    store.snapshot.today.tasks.first { $0.id == task.id }?.checklistItems.first {
      $0.text == "Confirm native checklist"
    }
  )

  #expect(added)

  let removed = await store.removeChecklistItem(item)

  #expect(removed)
  #expect(store.snapshot.today.tasks.first { $0.id == task.id }?.checklistItems.count == initialCount)
  #expect(store.errorMessage == nil)
}

@MainActor
@Test
func mobileStoreChecklistMutationsDoNotReloadPlanningSnapshots() async throws {
  let core = StubCoreService(preview: try await makeSeededInMemoryCore())
  let store = MobileStore(core: core, todayString: { "2026-05-23" })

  await store.refresh()
  let listLoads = core.loadListsCallCount
  let habitLoads = core.loadHabitsCallCount
  let calendarLoads = core.loadCalendarTimelineCallCount
  let task = try #require(store.snapshot.today.tasks.first)

  let added = await store.addChecklistItem(taskID: task.id, text: "Targeted checklist")

  #expect(added)
  #expect(core.loadListsCallCount == listLoads)
  #expect(core.loadHabitsCallCount == habitLoads)
  #expect(core.loadCalendarTimelineCallCount == calendarLoads)
  #expect(
    store.resolveTask(task.id)?.checklistItems.contains { $0.text == "Targeted checklist" } == true)
  #expect(store.errorMessage == nil)
}

@MainActor
@Test
func mobileChecklistEditingPreservesCompletedStepAndOrderAfterReload() async throws {
  let core = try await makeSeededInMemoryCore()
  let store = MobileStore(core: core, todayString: { "2026-05-23" })
  await store.refresh()
  let id = try #require(store.snapshot.today.tasks.first?.id)
  for text in ["Send draft", "Book room"] {
    let added = await store.addChecklistItem(taskID: id, text: text)
    try #require(added)
  }
  let steps = try #require(store.resolveTask(id)?.checklistItems)
  let step = try #require(steps.first { $0.text == "Send draft" })
  let completed = await store.toggleChecklistItem(step)
  let done = try #require(completed)
  let blank = await store.updateChecklistItem(done, text: "  \n")
  #expect(!blank)
  let saved = await store.updateChecklistItem(done, text: "  Send revised draft  ")
  try #require(saved)
  let fresh = MobileStore(core: core, todayString: { "2026-05-23" })
  await fresh.refresh()
  let reloaded = try #require(fresh.resolveTask(id)?.checklistItems)
  #expect(reloaded.map(\.id) == steps.map(\.id))
  let updated = try #require(reloaded.first { $0.id == step.id })
  #expect(updated.position == step.position)
  #expect(updated.completedAt != nil && updated.completedAt == done.completedAt)
  #expect(updated.text == "Send revised draft")
  #expect(reloaded.contains { $0.text == "Book room" })
}
