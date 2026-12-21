import Foundation
import LorvexCore
import Testing

@testable import LorvexApple
@testable import LorvexMobile

// Finishing a task cancels its reminders, and cancelling one also drops its
// plan and what it waits on. Undoing the completion or the cancellation gives
// all of it back; a plain Reopen does not.

private struct Fixture {
  let core: SwiftLorvexCoreService
  let task: LorvexTask
  let blocker: LorvexTask

  /// A task planned for today at 21:00 with a reminder tomorrow, started, or
  /// parked in Someday and waiting on another one.
  static func make(started: Bool) async throws -> Fixture {
    let core = try makeInMemoryCore()
    let day = try #require(
      LorvexDateFormatters.ymdUTC.date(from: try await core.getSessionContext().date))
    let reminderAt = LorvexDateFormatters.iso8601Fractional.string(
      from: Date().addingTimeInterval(86_400))
    let blocker = try await core.createTask(title: "Book the room", notes: "")
    let created = try await core.createTask(title: "Send the invitations", notes: "")
    _ = try await core.updateTask(
      TaskUpdateDraft(id: created.id, plannedDate: .set(day), plannedTime: .set(1260..<1290)))
    _ = try await core.setTaskReminders(taskID: created.id, reminderAts: [reminderAt])
    if started {
      _ = try await core.startTask(id: created.id)
    } else {
      _ = try await core.updateTask(TaskUpdateDraft(id: created.id, dependsOn: [blocker.id]))
      _ = try await core.markTaskSomeday(id: created.id)
    }
    let task = try await core.loadTask(id: created.id)
    return Fixture(core: core, task: task, blocker: blocker)
  }

  func expectRestored() async throws {
    #expect(!task.reminders.isEmpty)
    let restored = try await core.loadTask(id: task.id)
    #expect(restored.status == task.status)
    #expect(restored.plannedDate == task.plannedDate)
    #expect(restored.plannedTime == task.plannedTime)
    #expect(restored.dependsOn == task.dependsOn)
    #expect(restored.reminders.map(\.reminderAt) == task.reminders.map(\.reminderAt))
  }
}

/// The undo runs in a task of its own; the status is among the last it restores.
@MainActor
private func waitUntilRestored(_ fixture: Fixture) async throws {
  for _ in 0..<1_000 {
    let now = try await fixture.core.loadTask(id: fixture.task.id)
    if now.status == fixture.task.status, now.dependsOn == fixture.task.dependsOn { return }
    try await Task.sleep(for: .milliseconds(10))
  }
  Issue.record("the undo did not restore the task in time")
}

@MainActor
@Test("On the Mac, undoing a completion gives the task its reminder and status back", arguments: [true, false])
func macUndoOfACompletionRestoresTheTask(started: Bool) async throws {
  let fixture = try await Fixture.make(started: started)
  let store = AppStore(core: fixture.core)
  await store.refresh()
  let undoManager = UndoManager()

  await store.completeTask(id: fixture.task.id, undoManager: undoManager)
  #expect(try await fixture.core.loadTask(id: fixture.task.id).status == .completed)
  undoManager.undo()

  try await waitUntilRestored(fixture)
  try await fixture.expectRestored()
  #expect(store.errorMessage == nil)
}

@MainActor
@Test("On the Mac, undoing a cancellation gives the task its plan and dependencies back", arguments: [true, false])
func macUndoOfACancellationRestoresTheTask(started: Bool) async throws {
  let fixture = try await Fixture.make(started: started)
  let store = AppStore(core: fixture.core)
  await store.refresh()
  let undoManager = UndoManager()

  await store.cancelTask(id: fixture.task.id, undoManager: undoManager)
  #expect(try await fixture.core.loadTask(id: fixture.task.id).status == .cancelled)
  undoManager.undo()

  try await waitUntilRestored(fixture)
  try await fixture.expectRestored()
}

@MainActor
@Test("On iPhone, Undo gives a completed or cancelled task back whole", arguments: [true, false], [true, false])
func mobileUndoRestoresTheTask(completes: Bool, started: Bool) async throws {
  let fixture = try await Fixture.make(started: started)
  let store = MobileStore(core: fixture.core)
  await store.refresh()

  if completes {
    #expect(await store.completeTask(fixture.task.id))
  } else {
    #expect(await store.cancelTask(fixture.task.id))
  }
  await store.performUndoOffer()

  try await fixture.expectRestored()
  #expect(store.errorMessage == nil)
}

@MainActor
@Test("On iPhone, one Undo restores every task of a batch")
func mobileUndoRestoresABatch() async throws {
  let fixture = try await Fixture.make(started: true)
  let store = MobileStore(core: fixture.core)
  await store.refresh()

  #expect(await store.completeTasks([fixture.task.id, fixture.blocker.id]))
  await store.performUndoOffer()

  try await fixture.expectRestored()
  #expect(try await fixture.core.loadTask(id: fixture.blocker.id).status == .open)
}

@Test("A reminder whose time has passed is not set again")
func restoreLeavesAPassedReminderOff() async throws {
  let fixture = try await Fixture.make(started: true)
  let before = await fixture.core.tasksBeforeFinishing([fixture.task.id])
  _ = try await fixture.core.completeTask(id: fixture.task.id)
  _ = try await fixture.core.reopenTask(id: fixture.task.id)

  try await fixture.core.restoreReopenedTasks(before, now: Date().addingTimeInterval(2 * 86_400))

  #expect(try await fixture.core.loadTask(id: fixture.task.id).reminders.isEmpty)
}

@Test("A task finished again before the restore runs is left finished")
func restoreLeavesAFinishedTaskAlone() async throws {
  let fixture = try await Fixture.make(started: true)
  let before = await fixture.core.tasksBeforeFinishing([fixture.task.id])
  _ = try await fixture.core.completeTask(id: fixture.task.id)

  try await fixture.core.restoreReopenedTasks(before)

  #expect(try await fixture.core.loadTask(id: fixture.task.id).status == .completed)
}

@Test("A completed task that still waits on another is reopened without starting it")
func restoreDoesNotStartABlockedTask() async throws {
  let fixture = try await Fixture.make(started: true)
  _ = try await fixture.core.updateTask(
    TaskUpdateDraft(id: fixture.task.id, dependsOn: [fixture.blocker.id]))
  let before = await fixture.core.tasksBeforeFinishing([fixture.task.id])
  _ = try await fixture.core.completeTask(id: fixture.task.id)
  _ = try await fixture.core.reopenTask(id: fixture.task.id)

  try await fixture.core.restoreReopenedTasks(before)

  let restored = try await fixture.core.loadTask(id: fixture.task.id)
  #expect(restored.status == .open)
  #expect(restored.dependsOn == [fixture.blocker.id])
  #expect(restored.reminders.count == 1)
}

@Test("An archived prerequisite does not cost the restored task its others")
func restoreSkipsAnArchivedPrerequisite() async throws {
  let core = try makeInMemoryCore()
  let archived = try await core.createTask(title: "Book the room", notes: "")
  let open = try await core.createTask(title: "Agree on a date", notes: "")
  let task = try await core.createTask(title: "Send the invitations", notes: "")
  _ = try await core.updateTask(TaskUpdateDraft(id: task.id, dependsOn: [archived.id, open.id]))
  _ = try await core.archiveTask(id: archived.id)
  let before = await core.tasksBeforeFinishing([task.id])
  _ = try await core.cancelTask(id: task.id)
  _ = try await core.reopenTask(id: task.id)

  try await core.restoreReopenedTasks(before)

  #expect(try await core.loadTask(id: task.id).dependsOn == [open.id])
}
