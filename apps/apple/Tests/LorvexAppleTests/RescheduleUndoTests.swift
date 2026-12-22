import Foundation
import LorvexCore
import Testing

@testable import LorvexApple
@testable import LorvexMobile

// Deferring a task or parking it in Someday drops its time of day, and a
// deferral moves its reminders. Undo puts the task back as it was.

private struct Fixture {
  let core: SwiftLorvexCoreService
  let task: LorvexTask
  let other: LorvexTask

  /// Two tasks planned for today, the first at 21:00 with a reminder.
  static func make(started: Bool = false) async throws -> Fixture {
    let core = try makeInMemoryCore()
    let day = try #require(
      LorvexDateFormatters.ymdUTC.date(from: try await core.getSessionContext().date))
    let created = try await core.createTask(
      .init(title: "Send the invitations", plannedDate: day, plannedTime: 1260..<1290))
    let other = try await core.createTask(.init(title: "Book the room", plannedDate: day))
    _ = try await core.setTaskReminders(
      taskID: created.id,
      reminderAts: [LorvexDateFormatters.iso8601Fractional.string(from: Date().addingTimeInterval(86_400))])
    if started { _ = try await core.startTask(id: created.id) }
    return Fixture(core: core, task: try await core.loadTask(id: created.id), other: other)
  }

  func isRestored() async throws -> Bool {
    let now = try await core.loadTask(id: task.id)
    let second = try await core.loadTask(id: other.id)
    return now.status == task.status && now.plannedDate == task.plannedDate
      && now.plannedTime == task.plannedTime && now.deferCount == task.deferCount
      && now.reminders.map(\.reminderAt) == task.reminders.map(\.reminderAt)
      && second.status == other.status && second.plannedDate == other.plannedDate
  }
}

/// The Mac's undo runs in a task of its own.
@MainActor
private func expectUndoRestores(_ fixture: Fixture, _ undoManager: UndoManager) async throws {
  #expect(try await !fixture.isRestored())
  #expect(undoManager.canUndo)
  undoManager.undo()
  for _ in 0..<1_000 {
    if try await fixture.isRestored() { return }
    try await Task.sleep(for: .milliseconds(10))
  }
  Issue.record("the undo did not restore the task in time")
}

@MainActor
@Test("On the Mac, undo takes back a deferral and a move to Someday", arguments: [true, false])
func macUndoOfARescheduleRestoresTheTask(defers: Bool) async throws {
  let fixture = try await Fixture.make(started: defers)
  let store = AppStore(core: fixture.core)
  await store.refresh()
  let undoManager = UndoManager()

  if defers {
    let later = try #require(store.deferStorageDate(daysFromNow: 3))
    await store.deferTaskFromRow(fixture.task, until: later, undoManager: undoManager)
    #expect(try await fixture.core.loadTask(id: fixture.task.id).plannedDate == later)
  } else {
    await store.markTaskSomeday(id: fixture.task.id, undoManager: undoManager)
    #expect(try await fixture.core.loadTask(id: fixture.task.id).status == .someday)
  }

  try await expectUndoRestores(fixture, undoManager)
  #expect(store.errorMessage == nil)
}

@MainActor
@Test("On the Mac, one undo takes back a whole batch", arguments: [true, false])
func macUndoOfABatchRescheduleRestoresEveryTask(defers: Bool) async throws {
  let fixture = try await Fixture.make()
  let store = AppStore(core: fixture.core)
  await store.refresh()
  store.setTodaySelection([fixture.task.id, fixture.other.id])
  let undoManager = UndoManager()

  if defers {
    await store.deferTodaySelection(undoManager: undoManager)
  } else {
    await store.markTodaySelectionSomeday(undoManager: undoManager)
  }

  #expect(store.today.tasks.isEmpty)
  try await expectUndoRestores(fixture, undoManager)
}

@MainActor
@Test("On iPhone, Undo takes back a deferral, a batch and a move to Someday", arguments: 0..<3)
func mobileUndoOfARescheduleRestoresTheTask(kind: Int) async throws {
  let fixture = try await Fixture.make(started: kind == 0)
  let store = MobileStore(core: fixture.core)
  await store.refresh()

  switch kind {
  case 0: #expect(await store.deferTask(fixture.task.id, byDays: 3))
  case 1: #expect(await store.deferTasksToTomorrow([fixture.task.id, fixture.other.id]))
  default: #expect(await store.markTaskSomeday(fixture.task.id))
  }
  #expect(try await !fixture.isRestored())
  #expect(store.undoOffer != nil)
  await store.performUndoOffer()

  #expect(try await fixture.isRestored())
  #expect(store.errorMessage == nil)
}

@MainActor
@Test("Undo leaves a task alone that was planned again after the deferral")
func undoLeavesANewerPlanAlone() async throws {
  let fixture = try await Fixture.make()
  let store = MobileStore(core: fixture.core)
  await store.refresh()
  let later = try #require(PlannedDayBridge.storageDate(forLogicalDay: store.logicalTodayString, addingDays: 9))

  #expect(await store.deferTask(fixture.task.id, byDays: 1))
  _ = try await fixture.core.updateTask(TaskUpdateDraft(id: fixture.task.id, plannedDate: .set(later)))
  await store.performUndoOffer()

  #expect(try await fixture.core.loadTask(id: fixture.task.id).plannedDate == later)
}

@MainActor
@Test("The week review's move to Someday can be undone on the Mac and on iPhone")
func weekReviewSomedayCanBeUndone() async throws {
  let fixture = try await Fixture.make()
  let mac = AppStore(core: fixture.core)
  await mac.refresh()
  let undoManager = UndoManager()
  await mac.parkReviewTaskInSomeday(fixture.task.id, undoManager: undoManager)
  #expect(try await fixture.core.loadTask(id: fixture.task.id).status == .someday)
  try await expectUndoRestores(fixture, undoManager)

  let phone = MobileStore(core: fixture.core)
  await phone.refresh()
  await phone.parkReviewTaskInSomeday(fixture.task.id)
  #expect(try await fixture.core.loadTask(id: fixture.task.id).status == .someday)
  await phone.performUndoOffer()
  #expect(try await fixture.isRestored())
}

@MainActor
@Test("A deferral made in the task editor sheet can be undone from the window once the sheet closes")
func editorSheetDeferralUndoesFromTheWindow() async throws {
  let fixture = try await Fixture.make()
  let parent = AppStore(core: fixture.core)
  await parent.refresh()
  let window = UndoManager()
  let selection = TaskEditorSheet.Selection(id: fixture.task.id, from: parent, undoManager: window)
  let editor = selection.store
  await editor.loadDetachedTaskWindow(taskID: fixture.task.id)
  let later = try #require(editor.deferStorageDate(daysFromNow: 3))

  await editor.deferTaskFromRow(fixture.task, until: later, undoManager: UndoManager())
  #expect(!window.canUndo)
  editor.reviewUndoDestination?.history.finish()

  try await expectUndoRestores(fixture, window)
  #expect(parent.errorMessage == nil)
}
