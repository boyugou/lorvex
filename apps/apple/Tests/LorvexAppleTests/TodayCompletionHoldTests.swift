import Foundation
import LorvexCore
import Testing

@testable import LorvexApple

// MARK: - The day as it was at the click

private func task(_ id: String, status: LorvexTask.Status = .open) -> LorvexTask {
  LorvexTask(
    id: id, title: id, notes: "", priority: .p2, status: status, dueDate: nil,
    plannedDate: nil, plannedTime: nil, estimatedMinutes: nil, tags: [])
}

private func ids(_ tasks: [LorvexTask]) -> [String] { tasks.map(\.id) }

@Test("A held task stands as it was, in its place, whether or not the day still lists it")
func heldTasksStandWhereTheyStood() {
  var hold = TodayCompletionHold()
  let order = ["a", "b", "c", "d"]
  hold.hold(task("b"), order: order)
  hold.hold(task("d", status: .inProgress), order: order)

  // Before the writes return, the day lists them; each keeps its own place.
  let listed = hold.tasksAsCompleted([task("a"), task("b"), task("c"), task("d")])
  #expect(ids(listed) == ["a", "b", "c", "d"])
  #expect(listed[3].status == .inProgress)
  // After them, the day no longer lists them; each goes back after the
  // nearest task before it.
  #expect(ids(hold.tasksAsCompleted([task("a"), task("c")])) == ["a", "b", "c", "d"])
  // A task the day added since stays where the day puts it.
  #expect(ids(hold.tasksAsCompleted([task("a"), task("x"), task("c")])) == ["a", "b", "x", "c", "d"])
  // With no task before it left, a held task comes first.
  #expect(ids(hold.tasksAsCompleted([task("c")])) == ["b", "c", "d"])
  // A day that lists a held task as done still has it as it was.
  #expect(hold.tasksAsCompleted([task("b", status: .completed)]).first?.status == .open)
}

@Test("Only a held task's row is drawn done")
func onlyHeldRowsAreDrawnDone() {
  var hold = TodayCompletionHold()
  hold.hold(task("a", status: .inProgress), order: ["a", "b"])
  #expect(hold.shown(task("a", status: .inProgress)).status == .completed)
  #expect(hold.shown(task("b")).status == .open)
  let item = LorvexCalmToday.Item(task: task("a", status: .inProgress), time: 60..<90, isRunning: true)
  #expect(hold.shown(item).task.status == .completed)
  #expect(!hold.shown(item).isRunning)
  #expect(hold.shown(item).time == 60..<90)
}

@Test("A failed write ends its row's hold, and a written row stays held")
func failedWriteEndsItsRowsHold() {
  var hold = TodayCompletionHold()
  hold.hold(task("a"), order: ["a", "b"])
  hold.hold(task("b"), order: ["a", "b"])
  #expect(hold.isWriting)

  hold.finishWriting(["a"], succeeded: false)
  #expect(hold.ids == ["b"])
  hold.finishWriting(["b"], succeeded: true)
  #expect(!hold.isWriting)
  #expect(hold.ids == ["b"])
}

// MARK: - Today

@MainActor
private func waitUntil(_ condition: () async throws -> Bool) async throws -> Bool {
  // 30 s, not the second the work needs: a full run can starve the main actor.
  for _ in 0..<600 {
    if try await condition() { return true }
    try await Task.sleep(for: .milliseconds(50))
  }
  return false
}

/// A store with a Today page on screen, whose hold never ends on its own
/// unless a test asks.
@MainActor
private func todayStore(
  hold duration: Duration? = .seconds(600)
) async throws -> (store: AppStore, core: StubCoreService) {
  let core = StubCoreService(preview: try await makeSeededInMemoryCore())
  let store = AppStore(core: core)
  store.todayStorage.completionHoldDuration = duration
  store.selection = .today
  store.todayPageAppeared()
  await store.refresh()
  return (store, core)
}

@MainActor
private func openListTasks(_ store: AppStore) -> [LorvexTask] {
  store.todayColumnContent.listItems.map(\.task).filter { $0.status.isActive }
}

/// Noon on the store's product day, in the product day's time zone.
@MainActor
private func noon(_ store: AppStore) throws -> Date {
  let calendar = LorvexDateFormatters.gregorianCalendar(timeZone: store.logicalTimeZone)
  let parts = store.logicalTodayDateString.split(separator: "-").compactMap { Int($0) }
  try #require(parts.count == 3)
  return try #require(
    calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2], hour: 12)))
}

/// Gives `id` a time today, `minutes` since midnight.
@MainActor
private func plan(_ id: LorvexTask.ID, at minutes: Range<Int>, in store: AppStore, core: StubCoreService)
  async throws
{
  _ = try await core.updateTask(
    TaskUpdateDraft(id: id, plannedDate: .set(try noon(store)), plannedTime: .set(minutes)))
}

/// The ids of the in-column schedule's task rows, in its order.
private func scheduleTaskIDs(_ content: TodayColumnContent) -> [LorvexTask.ID] {
  content.schedule.compactMap { row in
    if case .task(let task) = row.kind { return task.id }
    return nil
  }
}

@MainActor
@Test("A task completed on Today stays where it stood, done, then moves to Done with the hold's end")
func completedRowStaysUntilTheHoldEnds() async throws {
  let (store, core) = try await todayStore()
  let before = store.todayColumnContent
  let task = try #require(openListTasks(store).first)
  let openWork = store.calmToday.items.count

  await store.toggleTaskCompletion(task)

  let held = store.todayColumnContent
  #expect(held.listItems.map(\.id) == before.listItems.map(\.id))
  #expect(held.listItems.first { $0.id == task.id }?.task.status == .completed)
  #expect(!held.doneListTasks.contains { $0.id == task.id })
  // Today's own facts stay as they were; every other surface has the task done.
  #expect(held.page.facts == before.page.facts)
  #expect(store.calmToday.items.count == openWork - 1)
  #expect(try await core.loadTask(id: task.id).status == .completed)
  #expect(store.todayOrderedTasks.contains { $0.id == task.id })
  // Today's view reads what is done today again whenever the day changes.
  await store.loadDoneTodayCount()
  #expect(!store.todayColumnContent.doneListTasks.contains { $0.id == task.id })
  #expect(store.todayColumnContent.page.facts == before.page.facts)

  store.releaseTodayCompletionHold(animated: false)

  let moved = store.todayColumnContent
  #expect(!moved.listItems.contains { $0.id == task.id })
  #expect(moved.doneListTasks.contains { $0.id == task.id })
}

@MainActor
@Test("A row shows its task done before the write returns")
func rowShowsDoneBeforeTheWrite() async throws {
  let (store, core) = try await todayStore()
  let task = try #require(openListTasks(store).first)
  let gate = ReviewGate()
  core.completeTaskGate = { await gate.hold() }

  let completing = Task { await store.toggleTaskCompletion(task) }
  await gate.waitUntilHeld()
  #expect(store.today.tasks.contains { $0.id == task.id && $0.status.isActive })
  #expect(store.todayColumnContent.listItems.first { $0.id == task.id }?.task.status == .completed)

  await gate.release()
  await completing.value
  #expect(store.todayColumnContent.listItems.first { $0.id == task.id }?.task.status == .completed)
}

@MainActor
@Test("A failed write shows the row done until it fails, then open where it stood")
func failedWriteShowsTheRowOpenAgain() async throws {
  let (store, core) = try await todayStore()
  let before = store.todayColumnContent.listItems.map(\.id)
  let task = try #require(openListTasks(store).first)
  let gate = ReviewGate()
  core.completeTaskGate = { await gate.hold() }
  core.completeTaskError = CocoaError(.fileWriteUnknown)

  let completing = Task { await store.toggleTaskCompletion(task) }
  await gate.waitUntilHeld()
  #expect(store.todayColumnContent.listItems.first { $0.id == task.id }?.task.status == .completed)
  await gate.release()
  await completing.value

  #expect(store.todayStorage.completionHold.isEmpty)
  #expect(store.todayColumnContent.listItems.map(\.id) == before)
  #expect(store.todayColumnContent.listItems.first { $0.id == task.id }?.task.status.isActive == true)
  #expect(store.errorMessage != nil)
}

@MainActor
@Test("Undo after a failed write leaves a started task started")
func undoAfterAFailedWriteChangesNothing() async throws {
  let (store, core) = try await todayStore()
  let task = try #require(openListTasks(store).first)
  _ = try await core.startTask(id: task.id)
  await store.refresh()
  let started = try #require(store.today.tasks.first { $0.id == task.id })
  try #require(started.status == .inProgress)
  core.completeTaskError = CocoaError(.fileWriteUnknown)
  let undoManager = UndoManager()

  await store.toggleTaskCompletion(started, undoManager: undoManager)
  #expect(undoManager.canUndo)
  await store.reopenTaskForUndo(task.id)

  #expect(try await core.loadTask(id: task.id).status == .inProgress)
}

@MainActor
@Test("A second click on the circle while a failing write runs leaves a started task started")
func reopenDuringAFailingWriteChangesNothing() async throws {
  let (store, core) = try await todayStore()
  let task = try #require(openListTasks(store).first)
  _ = try await core.startTask(id: task.id)
  await store.refresh()
  let started = try #require(store.today.tasks.first { $0.id == task.id })
  let gate = ReviewGate()
  core.completeTaskGate = { await gate.hold() }
  core.completeTaskError = CocoaError(.fileWriteUnknown)

  let completing = Task { await store.toggleTaskCompletion(started) }
  await gate.waitUntilHeld()
  // A started task stands in the featured place.
  let content = store.todayColumnContent
  let held = try #require(([content.featured].compactMap { $0 } + content.listItems).first { $0.id == task.id }?.task)
  #expect(held.status == .completed)
  let reopening = Task { await store.toggleTaskCompletion(held) }
  await gate.release()
  await completing.value
  await reopening.value

  #expect(try await core.loadTask(id: task.id).status == .inProgress)
}

@MainActor
@Test("Each completion restarts the wait, and the held rows leave together")
func eachCompletionRestartsTheWait() async throws {
  let (store, core) = try await todayStore(hold: .milliseconds(400))
  let tasks = Array(openListTasks(store).prefix(2))
  try #require(tasks.count == 2)
  // The hold's time starts counting only once no completion is being written,
  // so holding the writes keeps the first row from leaving before the second
  // completion, however slowly the run goes.
  let gate = ReviewGate()
  core.completeTaskGate = { await gate.hold() }

  let completingFirst = Task { await store.toggleTaskCompletion(tasks[0]) }
  await gate.waitUntilHeld()
  let first = try #require(store.todayStorage.completionHoldStarted)
  try await Task.sleep(for: .milliseconds(10))
  let completingSecond = Task { await store.toggleTaskCompletion(tasks[1]) }
  #expect(try await waitUntil { store.todayStorage.completionHold.ids == Set(tasks.map(\.id)) })
  let second = try #require(store.todayStorage.completionHoldStarted)
  #expect(second > first)
  await gate.release()
  await completingFirst.value
  await completingSecond.value

  #expect(try await waitUntil { store.todayStorage.completionHold.isEmpty })
  await store.loadDoneTodayCount()
  let done = store.todayColumnContent.doneListTasks.map(\.id)
  #expect(tasks.allSatisfy { done.contains($0.id) })
}

@MainActor
@Test("Undo pressed while the completion is written waits for it, then shows the row open")
func undoDuringTheWriteWaitsForIt() async throws {
  let (store, core) = try await todayStore()
  let before = store.todayColumnContent.listItems.map(\.id)
  let task = try #require(openListTasks(store).first)
  let gate = ReviewGate()
  core.completeTaskGate = { await gate.hold() }
  let undoManager = UndoManager()

  let completing = Task { await store.toggleTaskCompletion(task, undoManager: undoManager) }
  await gate.waitUntilHeld()
  #expect(undoManager.canUndo)
  undoManager.undo()
  await gate.release()
  await completing.value

  #expect(try await waitUntil { try await core.loadTask(id: task.id).status == .open })
  #expect(try await waitUntil { store.todayStorage.completionHold.isEmpty })
  #expect(store.todayColumnContent.listItems.map(\.id) == before)
  #expect(store.todayColumnContent.listItems.first { $0.id == task.id }?.task.status.isActive == true)
}

@MainActor
@Test("Reopening a held row shows it open where it stands, and Done lets go of it at once")
func reopeningAHeldRowShowsItOpenInPlace() async throws {
  let (store, core) = try await todayStore()
  let before = store.todayColumnContent.listItems.map(\.id)
  let task = try #require(openListTasks(store).first)
  await store.toggleTaskCompletion(task)
  await store.loadDoneTodayCount()
  let doneCount = store.doneTodayCount
  try #require(store.doneTodayTasks.contains { $0.id == task.id })
  let held = try #require(store.todayColumnContent.listItems.first { $0.id == task.id }?.task)

  await store.toggleTaskCompletion(held)

  #expect(try await core.loadTask(id: task.id).status == .open)
  #expect(store.todayStorage.completionHold.isEmpty)
  #expect(store.todayColumnContent.listItems.map(\.id) == before)
  #expect(!store.doneTodayTasks.contains { $0.id == task.id })
  #expect(store.doneTodayCount == doneCount - 1)
}

@MainActor
@Test("Reopen from a row's menu waits for the completion write and ends the row's hold")
func reopeningFromTheMenuWaitsForTheWrite() async throws {
  let (store, core) = try await todayStore()
  let task = try #require(openListTasks(store).first)
  let gate = ReviewGate()
  core.completeTaskGate = { await gate.hold() }

  let completing = Task { await store.toggleTaskCompletion(task) }
  await gate.waitUntilHeld()
  store.selectedTaskID = task.id
  let reopening = Task { await store.reopenSelectedTask() }
  await gate.release()
  await completing.value
  await reopening.value

  #expect(try await core.loadTask(id: task.id).status == .open)
  #expect(store.todayStorage.completionHold.isEmpty)
  #expect(store.todayColumnContent.listItems.first { $0.id == task.id }?.task.status.isActive == true)
}

@MainActor
@Test("Today leaving the screen or a new product day ends the hold at once")
func leavingTodayOrANewDayEndsTheHold() async throws {
  let (store, _) = try await todayStore()
  let tasks = Array(openListTasks(store).prefix(2))
  try #require(tasks.count == 2)

  await store.toggleTaskCompletion(tasks[0])
  #expect(!store.todayStorage.completionHold.isEmpty)
  store.todayPageDisappeared()
  #expect(store.todayStorage.completionHold.isEmpty)

  store.todayPageAppeared()
  await store.toggleTaskCompletion(tasks[1])
  #expect(!store.todayStorage.completionHold.isEmpty)
  var nextDay = store.today
  nextDay.logicalDay = "2099-01-01"
  store.todayStorage.adopt(nextDay)
  #expect(store.todayStorage.completionHold.isEmpty)
}

@MainActor
@Test("With no Today page on screen, or with no hold, a completed task moves to Done as its write returns")
func noHoldWithoutTodayOnScreen() async throws {
  let (store, _) = try await todayStore(hold: nil)
  let task = try #require(openListTasks(store).first)
  await store.toggleTaskCompletion(task)
  #expect(store.todayStorage.completionHold.isEmpty)
  #expect(!store.todayColumnContent.listItems.contains { $0.id == task.id })

  // A store whose selection is Today, as a detached window's starts, but
  // with no Today page on screen.
  let (elsewhere, _) = try await todayStore()
  elsewhere.todayPageDisappeared()
  let other = try #require(openListTasks(elsewhere).first)
  await elsewhere.toggleTaskCompletion(other)
  #expect(elsewhere.todayStorage.completionHold.isEmpty)
}

@MainActor
@Test("A batch completed on Today stays in place, done, and leaves the batch selection")
func batchCompletionHoldsItsRows() async throws {
  let (store, core) = try await todayStore()
  let before = store.todayColumnContent.listItems.map(\.id)
  let ids = Set(openListTasks(store).prefix(2).map(\.id))
  try #require(ids.count == 2)
  store.setTodaySelection(ids)

  await store.completeTodaySelection()

  #expect(store.todaySelectionCount == 0)
  #expect(store.todayColumnContent.listItems.map(\.id) == before)
  for id in ids {
    #expect(try await core.loadTask(id: id).status == .completed)
    #expect(store.todayColumnContent.listItems.first { $0.id == id }?.task.status == .completed)
  }
}

@MainActor
@Test("A failed batch shows its rows open again and gives the selection back")
func failedBatchGivesTheSelectionBack() async throws {
  let (store, core) = try await todayStore()
  let ids = Set(openListTasks(store).prefix(2).map(\.id))
  try #require(ids.count == 2)
  store.setTodaySelection(ids)
  core.batchCompleteTasksError = CocoaError(.fileWriteUnknown)

  await store.completeTodaySelection()

  #expect(store.todayStorage.completionHold.isEmpty)
  #expect(store.todayStorage.selectedTaskIDs == ids)
  for id in ids {
    #expect(store.todayColumnContent.listItems.first { $0.id == id }?.task.status.isActive == true)
  }
}

@MainActor
@Test("Undo after a failed batch leaves a started task started")
func undoAfterAFailedBatchChangesNothing() async throws {
  let (store, core) = try await todayStore()
  let tasks = Array(openListTasks(store).prefix(2))
  try #require(tasks.count == 2)
  _ = try await core.startTask(id: tasks[0].id)
  await store.refresh()
  store.setTodaySelection(Set(tasks.map(\.id)))
  core.batchCompleteTasksError = CocoaError(.fileWriteUnknown)
  let undoManager = UndoManager()

  await store.completeTodaySelection(undoManager: undoManager)
  #expect(undoManager.canUndo)
  await store.reopenTasksForUndo(tasks.map(\.id))

  #expect(try await core.loadTask(id: tasks[0].id).status == .inProgress)
  #expect(try await core.loadTask(id: tasks[1].id).status == .open)
}

@MainActor
@Test("The batch bar's Reopen during a failing write leaves a started task started")
func batchReopenDuringAFailingWriteChangesNothing() async throws {
  let (store, core) = try await todayStore()
  let tasks = Array(openListTasks(store).prefix(2))
  try #require(tasks.count == 2)
  _ = try await core.startTask(id: tasks[0].id)
  await store.refresh()
  let started = try #require(store.today.tasks.first { $0.id == tasks[0].id })
  store.setTodaySelection(Set(tasks.map(\.id)))
  let gate = ReviewGate()
  core.completeTaskGate = { await gate.hold() }
  core.completeTaskError = CocoaError(.fileWriteUnknown)

  let completing = Task { await store.toggleTaskCompletion(started) }
  await gate.waitUntilHeld()
  let reopening = Task { await store.reopenTodaySelection() }
  await gate.release()
  await completing.value
  await reopening.value

  #expect(try await core.loadTask(id: tasks[0].id).status == .inProgress)
}

@MainActor
@Test("A failed batch gives the selection back when it also held a finished row")
func failedBatchGivesBackASelectionWithAFinishedRow() async throws {
  let (store, core) = try await todayStore()
  let tasks = Array(openListTasks(store).prefix(3))
  try #require(tasks.count == 3)
  await store.toggleTaskCompletion(tasks[0])
  store.releaseTodayCompletionHold(animated: false)
  await store.loadDoneTodayCount()
  try #require(store.todayColumnContent.doneListTasks.contains { $0.id == tasks[0].id })
  let selection = Set(tasks.map(\.id))
  store.setTodaySelection(selection)
  core.batchCompleteTasksError = CocoaError(.fileWriteUnknown)

  await store.completeTodaySelection()

  #expect(store.todayStorage.selectedTaskIDs == selection)
}

@MainActor
@Test("A day read before a completion was written leaves its held row done")
func staleDayLeavesTheHeldRowDone() async throws {
  let (store, _) = try await todayStore()
  let stale = store.today
  let task = try #require(openListTasks(store).first)
  await store.toggleTaskCompletion(task)

  store.todayStorage.adopt(stale)

  #expect(store.todayColumnContent.listItems.first { $0.id == task.id }?.task.status == .completed)
}

@MainActor
@Test("A reopen the day does not show keeps its task in Done")
func reopenTheDayDoesNotShowKeepsDone() async throws {
  let (store, _) = try await todayStore(hold: nil)
  let task = try #require(openListTasks(store).first)
  await store.toggleTaskCompletion(task)
  await store.loadDoneTodayCount()
  let count = store.doneTodayCount
  try #require(store.doneTodayTasks.contains { $0.id == task.id })

  // The day still lists the task as done, as after a reopen the core refused.
  store.adoptReopenedDay(store.today, reopened: [task.id])

  #expect(store.doneTodayTasks.contains { $0.id == task.id })
  #expect(store.doneTodayCount == count)
}

@MainActor
@Test("Rows the hold moves to Done leave the batch selection")
func releaseLetsGoOfMovedRows() async throws {
  let (store, _) = try await todayStore()
  store.isTodayDoneCollapsed = true
  let tasks = Array(openListTasks(store).prefix(3))
  try #require(tasks.count == 3)
  store.setTodaySelection(Set(tasks.map(\.id)))
  await store.toggleTaskCompletion(tasks[0])
  await store.toggleTaskCompletion(tasks[1])
  #expect(store.todaySelectionCount == 3)

  store.releaseTodayCompletionHold(animated: false)

  #expect(store.todayStorage.selectedTaskIDs == [tasks[2].id])
}

@MainActor
@Test("A held task that was featured keeps the featured place, without its cue")
func heldFeaturedTaskKeepsItsPlace() async throws {
  let (store, _) = try await todayStore()
  let task = try #require(openListTasks(store).first)
  await store.startTaskFromRow(task)
  let featured = try #require(store.todayColumnContent.featured)
  try #require(store.todayColumnContent.workCue != nil)
  let started = try #require(store.today.tasks.first { $0.id == featured.id })

  await store.toggleTaskCompletion(started)

  let held = store.todayColumnContent
  #expect(held.featured?.id == featured.id)
  #expect(held.featured?.task.status == .completed)
  #expect(held.workCue == nil)
  #expect(!held.listItems.contains { $0.id == featured.id })
}

@MainActor
@Test("Completing the featured task brings no other task to the top until the hold ends")
func completingTheFeaturedTaskBringsNoOtherToTheTop() async throws {
  let (store, core) = try await todayStore()
  let tick = try noon(store)
  let tasks = Array(openListTasks(store).filter { !store.isBlocked($0) }.prefix(2))
  try #require(tasks.count == 2)
  // Both run at noon; the earlier start leads, and the other leads once it is done.
  try await plan(tasks[0].id, at: 11 * 60..<13 * 60, in: store, core: core)
  try await plan(tasks[1].id, at: 11 * 60 + 30..<12 * 60 + 30, in: store, core: core)
  await store.refresh()
  let before = store.todayColumnContent(at: tick)
  try #require(before.featured?.id == tasks[0].id)
  try #require(before.workCue != nil)
  let lead = try #require(store.today.tasks.first { $0.id == tasks[0].id })

  await store.toggleTaskCompletion(lead)
  await store.loadDoneTodayCount()

  let held = store.todayColumnContent(at: tick)
  #expect(held.featured?.id == tasks[0].id)
  #expect(held.featured?.task.status == .completed)
  #expect(held.workCue == nil)
  #expect(scheduleTaskIDs(held) == scheduleTaskIDs(before))
  #expect(held.listItems.map(\.id) == before.listItems.map(\.id))
  #expect(held.page.overbooked == before.page.overbooked)

  store.releaseTodayCompletionHold(animated: false)
  // The case is real: with the hold over, the other task is brought to the top.
  #expect(store.todayColumnContent(at: tick).featured?.id == tasks[1].id)
}

@MainActor
@Test("A held timed row that would be past is not folded away until the hold ends")
func heldTimedRowIsNotFoldedAway() async throws {
  let (store, core) = try await todayStore()
  let tick = try noon(store)
  let tasks = Array(openListTasks(store).prefix(2))
  try #require(tasks.count == 2)
  try await plan(tasks[0].id, at: 15..<45, in: store, core: core)
  try await plan(tasks[1].id, at: 60..<90, in: store, core: core)
  await store.refresh()
  let before = store.todayColumnContent(at: tick)
  try #require(scheduleTaskIDs(before).prefix(2) == [tasks[0].id, tasks[1].id])
  try #require(LorvexTodayTimeline.earlierFold(before.schedule).isEmpty)
  let first = try #require(store.today.tasks.first { $0.id == tasks[0].id })

  await store.toggleTaskCompletion(first)
  await store.loadDoneTodayCount()

  let held = store.todayColumnContent(at: tick)
  #expect(scheduleTaskIDs(held) == scheduleTaskIDs(before))
  #expect(LorvexTodayTimeline.earlierFold(held.schedule).isEmpty)
  let row = try #require(held.schedule.first { $0.id == "task:\(first.id)" })
  if case .task(let shown) = row.kind { #expect(shown.status == .completed) }

  store.releaseTodayCompletionHold(animated: false)
  // The case is real: once the hold ends, the finished row folds away as past.
  let fold = LorvexTodayTimeline.earlierFold(store.todayColumnContent(at: tick).schedule)
  #expect(store.todayColumnContent(at: tick).schedule[fold].map(\.id) == ["task:\(first.id)"])
}

@MainActor
@Test("A held timed row keeps its place among rows that start with it")
func heldTimedRowKeepsItsPlaceAmongTies() async throws {
  let (store, core) = try await todayStore()
  let tick = try noon(store)
  let tasks = Array(openListTasks(store).prefix(2))
  try #require(tasks.count == 2)
  for task in tasks { try await plan(task.id, at: 60..<90, in: store, core: core) }
  await store.refresh()
  let order = scheduleTaskIDs(store.todayColumnContent(at: tick))
  try #require(order.count >= 2)
  let first = try #require(store.today.tasks.first { $0.id == order[0] })

  await store.toggleTaskCompletion(first)
  await store.loadDoneTodayCount()
  #expect(scheduleTaskIDs(store.todayColumnContent(at: tick)) == order)

  store.releaseTodayCompletionHold(animated: false)
  // The case is real: once the hold ends, the finished row follows the open one.
  let after = scheduleTaskIDs(store.todayColumnContent(at: tick))
  #expect(after.firstIndex(of: order[0]) ?? 0 > after.firstIndex(of: order[1]) ?? 0)
}
