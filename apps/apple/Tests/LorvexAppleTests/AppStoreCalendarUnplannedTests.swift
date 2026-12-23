import Foundation
import LorvexCore
import Testing

@testable import LorvexApple

// The Calendar's "Unplanned Tasks" rail lists the open tasks that have no
// planned day and follows every task change while it is shown.

@MainActor
private func makeStore() async throws -> (store: AppStore, core: any LorvexCoreServicing) {
  let core = try await makeSeededInMemoryCore()
  let store = AppStore(core: core)
  await store.refresh()
  return (store, core)
}

private func tomorrow() throws -> Date {
  try #require(Calendar.current.date(byAdding: .day, value: 1, to: Date()))
}

@MainActor
@Test
func theRailListsOpenTasksWithNoPlannedDay() async throws {
  let (store, core) = try await makeStore()
  let loose = try await core.createTask(title: "Loose end", notes: "")
  let planned = try await core.createTask(title: "Has a day", notes: "")
  _ = try await core.updateTask(
    TaskUpdateDraft(
      id: planned.id,
      plannedDate: .set(PlannedDayBridge.storageDate(forLocalInstant: try tomorrow()))))
  let finished = try await core.createTask(title: "Already done", notes: "")
  _ = try await core.completeTask(id: finished.id)

  await store.showCalendarUnplannedTasks()

  let ids = Set((store.calendarUnplannedTasks ?? []).map(\.id))
  #expect(ids.contains(loose.id))
  #expect(!ids.contains(planned.id))
  #expect(!ids.contains(finished.id))
  #expect(store.calendarUnplannedTotal == store.calendarUnplannedTasks?.count)
}

@MainActor
@Test
func theRailMarksATaskThatWaitsOnAnUnfinishedOne() async throws {
  let (store, core) = try await makeStore()
  let blocker = try await core.createTask(title: "Book the room", notes: "")
  let waiting = try await core.createTask(
    TaskCreateDraft(title: "Send the invitations", dependsOn: [blocker.id]))

  await store.showCalendarUnplannedTasks()

  #expect(store.isBlocked(waiting))
  #expect(!store.isBlocked(blocker))

  _ = try await core.completeTask(id: blocker.id)
  await store.reloadCalendarUnplannedTasksIfShown()
  #expect(!store.isBlocked(waiting))

  store.hideCalendarUnplannedTasks()
  #expect(store.calendarStorage.unplanned.blockedIDs.isEmpty)
}

@MainActor
@Test
func aTaskDeferredToALaterDayIsNotYetSomethingToPlan() async throws {
  let (store, core) = try await makeStore()
  let waiting = try await core.createTask(title: "Wait a week", notes: "")
  let nextWeek = try #require(Calendar.current.date(byAdding: .day, value: 7, to: Date()))
  _ = try await core.batchDeferTasks(ids: [waiting.id], until: PlannedDayBridge.storageDate(forLocalInstant: nextWeek))

  await store.showCalendarUnplannedTasks()

  #expect(!(store.calendarUnplannedTasks ?? []).map(\.id).contains(waiting.id))
}

@MainActor
@Test
func planningATaskTakesItOffTheRail() async throws {
  let (store, core) = try await makeStore()
  let task = try await core.createTask(title: "Plan me", notes: "")
  await store.showCalendarUnplannedTasks()
  #expect((store.calendarUnplannedTasks ?? []).map(\.id).contains(task.id))
  let before = store.calendarUnplannedTotal

  await store.planTasks(ids: [task.id], on: try tomorrow(), time: .start(9 * 60))

  #expect(!(store.calendarUnplannedTasks ?? []).map(\.id).contains(task.id))
  #expect(store.calendarUnplannedTotal == before - 1)
}

@MainActor
@Test
func completingATaskTakesItOffTheRail() async throws {
  let (store, core) = try await makeStore()
  let task = try await core.createTask(title: "Finish me", notes: "")
  await store.showCalendarUnplannedTasks()
  let listed = try #require((store.calendarUnplannedTasks ?? []).first { $0.id == task.id })

  await store.toggleTaskCompletion(listed, undoManager: nil)

  #expect(!(store.calendarUnplannedTasks ?? []).map(\.id).contains(task.id))
}

@MainActor
@Test
func aTaskCreatedWhileTheRailIsShownJoinsIt() async throws {
  let (store, core) = try await makeStore()
  await store.showCalendarUnplannedTasks()
  let task = try await core.createTask(title: "Fresh idea", notes: "")

  await store.reloadTaskWorkspaceIfLoaded()

  #expect((store.calendarUnplannedTasks ?? []).map(\.id).contains(task.id))
}

@MainActor
@Test
func theRailStopsFollowingTaskChangesOnceHidden() async throws {
  let (store, core) = try await makeStore()
  await store.showCalendarUnplannedTasks()
  #expect(store.calendarUnplannedTasks != nil)

  store.hideCalendarUnplannedTasks()
  _ = try await core.createTask(title: "Unseen", notes: "")
  await store.reloadTaskWorkspaceIfLoaded()

  #expect(store.calendarUnplannedTasks == nil)
  #expect(store.calendarUnplannedTotal == 0)
}

@MainActor
@Test
func theRailListsTheFirstTasksAndCountsTheRest() async throws {
  let (store, core) = try await makeStore()
  for index in 0..<(AppStore.calendarUnplannedLimit + 5) {
    _ = try await core.createTask(title: "Backlog \(index)", notes: "")
  }

  await store.showCalendarUnplannedTasks()

  #expect(store.calendarUnplannedTasks?.count == AppStore.calendarUnplannedLimit)
  #expect(store.calendarUnplannedTotal >= AppStore.calendarUnplannedLimit + 5)
}

@MainActor
@Test
func aStartedTaskWithNoPlannedDayIsListedToo() async throws {
  let (store, core) = try await makeStore()
  let started = try await core.createTask(title: "Already started", notes: "")
  _ = try await core.startTask(id: started.id)
  let waiting = try await core.createTask(title: "Wait a week", notes: "")
  let nextWeek = try #require(Calendar.current.date(byAdding: .day, value: 7, to: Date()))
  _ = try await core.batchDeferTasks(ids: [waiting.id], until: PlannedDayBridge.storageDate(forLocalInstant: nextWeek))

  await store.showCalendarUnplannedTasks()

  let ids = Set((store.calendarUnplannedTasks ?? []).map(\.id))
  #expect(ids.contains(started.id))
  #expect(!ids.contains(waiting.id))
}

@MainActor
@Test
func railSearchFindsNotesBeyondTheFirstPageAndKeepsPlanningInScope() async throws {
  let db = try makeInMemoryCore()
  let store = AppStore(core: db)
  let target = try await db.createTask(
    TaskCreateDraft(title: "Call the supplier", notes: "Atlas shipment", priority: .p3))
  for index in 0..<AppStore.calendarUnplannedLimit {
    _ = try await db.createTask(TaskCreateDraft(title: "Call \(index)", priority: .p1))
  }
  await store.showCalendarUnplannedTasks()
  #expect(store.calendarUnplannedTasks?.contains { $0.id == target.id } == false)
  await store.showCalendarUnplannedTasks(matching: " Atlas ")
  #expect(store.calendarUnplannedTasks?.map(\.id) == [target.id])
  #expect(store.calendarUnplannedTotal == 1)
  await store.planTasks(ids: [target.id], on: try tomorrow(), time: .unchanged)
  #expect(store.calendarUnplannedTasks == [])
  #expect(store.calendarUnplannedTotal == 0)
  await store.showCalendarUnplannedTasks(matching: "")
  #expect(store.calendarUnplannedTotal == AppStore.calendarUnplannedLimit)
}

@MainActor
@Test
func expandingTheRailReachesBeyondTheCorePageSizeAndRefreshesTheVisibleRows() async throws {
  let db = try makeInMemoryCore()
  let store = AppStore(core: db)
  var created = Set<LorvexTask.ID>()
  for index in 0..<505 {
    let task = try await db.createTask(title: "Backlog \(index)", notes: "")
    created.insert(task.id)
  }
  await store.showCalendarUnplannedTasks()
  for _ in 0..<12 { await store.loadMoreCalendarUnplannedTasks() }
  let expanded = try #require(store.calendarUnplannedTasks)
  #expect(expanded.count == 505)
  #expect(Set(expanded.map(\.id)) == created)
  let first = try #require(expanded.first)
  _ = try await db.completeTask(id: first.id)
  await store.reloadCalendarUnplannedTasksIfShown()
  #expect(store.calendarUnplannedTasks?.count == 504)
  #expect(store.calendarUnplannedTasks?.contains { $0.id == first.id } == false)
  store.hideCalendarUnplannedTasks()
  await store.showCalendarUnplannedTasks()
  #expect(store.calendarUnplannedTasks?.count == AppStore.calendarUnplannedLimit)
}

@MainActor
@Test
func delayedRailReadCannotReplaceAnotherSearchAndARetryRecoversTheFirstPage() async throws {
  let db = try makeInMemoryCore()
  let core = StubCoreService(preview: db)
  let store = AppStore(core: core)
  let alpha = try await db.createTask(title: "Alpha", notes: "")
  let beta = try await db.createTask(title: "Beta", notes: "")
  core.listTasksError = .unsupportedOperation("unavailable")
  await store.showCalendarUnplannedTasks(matching: "Alpha")
  #expect(store.calendarStorage.unplanned.readFailed)
  core.listTasksError = nil
  await store.reloadCalendarUnplannedTasksIfShown()
  #expect(store.calendarUnplannedTasks?.map(\.id) == [alpha.id])
  #expect(!store.calendarStorage.unplanned.readFailed)

  let gate = ReviewGate()
  core.listTasksGate = { await gate.hold() }
  let oldSearch = Task { await store.reloadCalendarUnplannedTasksIfShown() }
  await gate.waitUntilHeld()
  core.listTasksGate = nil
  store.hideCalendarUnplannedTasks()
  await store.showCalendarUnplannedTasks(matching: "Beta")
  await gate.release()
  await oldSearch.value
  #expect(store.calendarUnplannedTasks?.map(\.id) == [beta.id])
}
