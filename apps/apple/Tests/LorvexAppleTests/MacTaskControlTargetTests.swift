import Foundation
import LorvexCore
import Testing

@testable import LorvexApple

// A control acts on the task it names, and the inspector follows the person:
// a calendar's task need not be on Today or in a list, and a change that is
// still being written must not pull the selection back.

@MainActor
private func makeStore() async throws -> (store: AppStore, core: SwiftLorvexCoreService) {
  let core = try makeInMemoryCore()
  let store = AppStore(core: core)
  await store.refresh()
  return (store, core)
}

private func storageDay(_ core: SwiftLorvexCoreService, adding days: Int) async throws -> Date {
  try #require(
    PlannedDayBridge.storageDate(
      forLogicalDay: try await core.getSessionContext().date, addingDays: days))
}

@MainActor
@Test("Complete, Cancel and Someday reach a task that only the calendar shows")
func calendarTaskCommandsReachTheirTask() async throws {
  let (store, core) = try await makeStore()
  let day = try await storageDay(core, adding: 3)
  var ids: [LorvexTask.ID] = []
  for title in ["Finish", "Drop", "Park"] {
    ids.append(try await core.createTask(TaskCreateDraft(title: title, plannedDate: day)).id)
  }
  store.selection = .calendar
  store.selectedTaskID = ids[0]
  #expect(store.selectedTask == nil, "no pool the selection searches holds the task")

  await store.completeTask(id: ids[0])
  await store.cancelTask(id: ids[1])
  await store.markTaskSomeday(id: ids[2])

  #expect(try await core.loadTask(id: ids[0]).status == .completed)
  #expect(try await core.loadTask(id: ids[1]).status == .cancelled)
  #expect(try await core.loadTask(id: ids[2]).status == .someday)
  #expect(store.errorMessage == nil)
}

@MainActor
@Test("A task opened from the Unplanned rail stays open across a refresh")
func unplannedRailSelectionSurvivesARefresh() async throws {
  let (store, core) = try await makeStore()
  let loose = try await core.createTask(title: "Loose end", notes: "")
  store.selection = .calendar
  await store.showCalendarUnplannedTasks()
  store.selectedTaskID = loose.id

  store.reconcileSelectedTaskAfterRefresh()

  #expect(store.selectedTaskID == loose.id)
}

@MainActor
@Test("A task opened from another one stays open on Today, until the selection moves")
func relatedTaskSurvivesARefresh() async throws {
  let (store, core) = try await makeStore()
  let later = try await core.createTask(
    TaskCreateDraft(title: "Later", plannedDate: try await storageDay(core, adding: 5)))
  store.selection = .today
  store.inspectRelatedTask(later)
  await store.refresh()
  #expect(store.selectedTaskID == later.id)

  store.selectedTaskID = nil
  store.selectedTaskID = later.id
  store.reconcileSelectedTaskAfterRefresh()
  #expect(store.selectedTaskID == nil, "selected as a row, it left the page")
}

@MainActor
@Test("A task deleted elsewhere closes its inspector, unless it holds unsaved edits", arguments: [false, true])
func aDeletedTaskClosesTheInspector(edited: Bool) async throws {
  let (store, core) = try await makeStore()
  let later = try await core.createTask(
    TaskCreateDraft(title: "Later", plannedDate: try await storageDay(core, adding: 5)))
  store.selection = .today
  store.inspectRelatedTask(later)
  await store.loadSelectedTaskDetail()
  if edited { store.taskDetailTitle = "Later, but typed over" }

  try await core.permanentlyDeleteTask(id: later.id)
  await store.refresh()

  #expect(store.selectedTaskID == (edited ? later.id : nil))
  if edited { #expect(store.taskDetailTitle == "Later, but typed over") }
}

@MainActor
@Test("Starting a task leaves a selection made meanwhile where it is")
func startingDoesNotPullTheSelectionBack() async throws {
  let (store, core) = try await makeStore()
  let day = try await storageDay(core, adding: 0)
  let first = try await core.createTask(TaskCreateDraft(title: "First", plannedDate: day))
  let second = try await core.createTask(TaskCreateDraft(title: "Second", plannedDate: day))
  await store.refresh()
  store.selectedTaskID = first.id

  let start = Task { await store.startSelectedTask() }
  await Task.yield()
  store.selectedTaskID = second.id
  await start.value

  #expect(try await core.loadTask(id: first.id).status == .inProgress)
  #expect(store.selectedTaskID == second.id)
}

@MainActor
@Test("A task dropped on Today keeps its time of day, and undo puts its day back")
func droppingOnTodayKeepsTheTimeAndUndoes() async throws {
  let (store, core) = try await makeStore()
  let later = try await storageDay(core, adding: 2)
  let today = try await storageDay(core, adding: 0)
  let task = try await core.createTask(TaskCreateDraft(title: "Call", plannedDate: later))
  _ = try await core.updateTask(TaskUpdateDraft(id: task.id, plannedTime: .set(600..<630)))
  let undoManager = UndoManager()

  await store.planTasksForToday(ids: [task.id], undoManager: undoManager)

  let planned = try await core.loadTask(id: task.id)
  #expect(planned.plannedDate == today)
  #expect(planned.plannedTime == 600..<630)
  #expect(undoManager.canUndo)

  undoManager.undo()
  for _ in 0..<400 where try await core.loadTask(id: task.id).plannedDate != later {
    try await Task.sleep(for: .milliseconds(10))
  }
  let restored = try await core.loadTask(id: task.id)
  #expect(restored.plannedDate == later)
  #expect(restored.plannedTime == 600..<630)
}
