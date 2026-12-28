import Foundation
import LorvexCore
import Testing

@testable import LorvexMobile

/// Empty Today's "No Open Tasks" card shows only when its title is true: the
/// lists have loaded and none holds an open task. A finished task leaves its
/// list empty in this sense.
@MainActor
@Test
func mobileStoreHasNoOpenTasksOnlyWhenNoListHoldsOpenWork() async throws {
  let core = try makeInMemoryCore()
  let store = MobileStore(core: core)
  #expect(!store.hasNoOpenTasks)

  await store.refresh()
  #expect(store.hasNoOpenTasks)

  let task = try await core.createTask(title: "Water the plants", notes: "")
  await store.refresh()
  #expect(!store.hasNoOpenTasks)

  _ = try await core.completeTask(id: task.id)
  await store.refresh()
  #expect(store.hasNoOpenTasks)
}

@MainActor
@Test("The first task keeps a literal title and lands on the product day")
func firstTaskOnEmptyTodayKeepsTitleAndPlan() async throws {
  let core = try makeInMemoryCore()
  let store = MobileStore(core: core, todayString: { "1999-12-31" })
  await store.refresh()
  let title = "约明天的会 #42"
  try await store.addTaskForToday(title)
  let task = try #require(store.snapshot.today.tasks.first)
  #expect(task.title == title)
  #expect(task.plannedDate == PlannedDayBridge.storageDate(forLogicalDay: store.logicalTodayString))
  #expect(task.dueDate == nil)
  #expect(!store.hasNoOpenTasks)
}

@MainActor
@Test("Welcome opens the new task when Today already has a task with the same title")
func welcomeOpensItsOwnTaskOnABusyDay() async throws {
  let core = try makeInMemoryCore()
  let store = MobileStore(core: core, isSetupCompleted: false)
  await store.refresh()
  let title = "Book the reading room"
  let existing = try await store.addTaskForToday(title)
  #expect(store.captureReceipt == nil)

  store.routePath = [.task(existing.id)]
  store.selectedTab = .tasks
  try await store.addWelcomeTask(title)

  #expect(store.selectedTab == .today)
  #expect(store.routePath.isEmpty)
  let saved = store.snapshot.today.tasks.filter { $0.title == title }
  #expect(saved.count == 2)
  let added = try #require(saved.first { $0.id != existing.id })
  let receipt = try #require(store.captureReceipt)
  #expect(receipt.entries.map(\.id) == [added.id])
  #expect(receipt.title == title)
  #expect(receipt.entries.first?.plannedDate == PlannedDayBridge.storageDate(forLogicalDay: store.logicalTodayString))
  #expect(receipt.destinations == [LorvexListNaming.localizedInboxName])
  store.openCaptureReceipt(receipt)
  #expect(store.captureReceipt == nil)
  #expect(store.routePath == [.task(added.id)])
  #expect(store.selectedTaskID == added.id)
}

@MainActor
@Test func existingTaskCanBePlannedFromEmptyTodayAndUndone() async throws {
  let core = try makeInMemoryCore()
  let store = MobileStore(core: core)
  await store.refresh()
  let day = store.logicalTodayString
  let later = try #require(PlannedDayBridge.storageDate(forLogicalDay: day, addingDays: 4))
  let list = try await core.createList(name: "Studio", description: nil)
  let task = try await core.createTask(.init(title: "Bring field notes", listID: list.id, dueDate: later))
  _ = try await core.createTask(.init(title: "Reserved for Friday", plannedDate: later))
  _ = try await core.createTask(.init(title: "Hidden until Friday", availableFrom: later))
  await store.refresh()
  #expect(try await store.unplannedTodayCandidates().tasks.map(\.id) == [task.id])
  #expect(await store.addExistingTasksToToday([task], on: day))
  #expect(store.snapshot.today.tasks.contains { $0.id == task.id })
  let planned = try await core.loadTask(id: task.id)
  #expect(planned.listID == list.id && planned.dueDate == later)
  #expect(planned.plannedDate == PlannedDayBridge.storageDate(forLogicalDay: day))
  #expect(try await store.unplannedTodayCandidates().tasks.isEmpty)

  _ = try await core.updateTask(.init(id: task.id, title: "Bring revised field notes"))
  await store.performUndoOffer()
  let restored = try await core.loadTask(id: task.id)
  #expect(restored.plannedDate == nil)
  #expect(restored.title == "Bring revised field notes")
  #expect(restored.listID == list.id && restored.dueDate == later)
  #expect(!store.snapshot.today.tasks.contains { $0.id == task.id })

  // A task assigned elsewhere after the picker was opened keeps its new plan.
  _ = try await core.updateTask(.init(id: task.id, plannedDate: .set(later)))
  #expect(!(await store.addExistingTasksToToday([task], on: day)))
  #expect(try await core.loadTask(id: task.id).plannedDate == later)
  #expect(store.undoOffer == nil)
}

@MainActor
@Test func planningABatchKeepsNewerPlansAndUndoesOnlyTheCommittedRows() async throws {
  let core = try makeInMemoryCore()
  let store = MobileStore(core: core)
  await store.refresh()
  let day = store.logicalTodayString
  let later = try #require(PlannedDayBridge.storageDate(forLogicalDay: day, addingDays: 2))
  let first = try await core.createTask(.init(title: "Outline", dueDate: later))
  let second = try await core.createTask(.init(title: "Print"))
  let moved = try await core.createTask(.init(title: "Booked elsewhere"))
  let done = try await core.createTask(.init(title: "Finished elsewhere"))
  let hidden = try await core.createTask(.init(title: "Later", availableFrom: later))
  _ = try await core.updateTask(.init(id: moved.id, plannedDate: .set(later)))
  _ = try await core.completeTask(id: done.id)
  await store.refresh()
  #expect(!(await store.addExistingTasksToToday([first], on: "1999-01-01")))
  #expect(await store.addExistingTasksToToday([first, second, first, moved, hidden, done], on: day))
  #expect(Set(store.snapshot.today.tasks.map(\.id)) == [first.id, second.id])
  #expect(store.errorMessage?.contains(moved.title) == true)
  #expect(try await core.loadTask(id: done.id).plannedDate == nil)
  #expect(try await core.loadTask(id: hidden.id).plannedDate == nil)
  _ = try await core.updateTask(.init(id: second.id, plannedDate: .set(later)))
  await store.performUndoOffer()
  let original = try await core.loadTask(id: first.id)
  #expect(original.plannedDate == nil && original.dueDate == later)
  #expect(try await core.loadTask(id: second.id).plannedDate == later)
  #expect(try await core.loadTask(id: moved.id).plannedDate == later)
  #expect(store.undoOffer == nil)
}

@MainActor
@Test func choosingFromTodaySearchesBeyondTheFirstPageAndUndoHonorsNewPlans() async throws {
  let core = try makeInMemoryCore()
  let store = MobileStore(core: core)
  await store.refresh()
  let day = store.logicalTodayString
  let later = try #require(PlannedDayBridge.storageDate(forLogicalDay: day, addingDays: 2))
  for word in ["Alpha", "Beta", "Gamma"] {
    _ = try await core.createTask(.init(title: "Notebook " + word))
  }
  let first = try await store.unplannedTodayCandidates(limit: 2)
  let second = try await store.unplannedTodayCandidates(offset: #require(first.nextOffset), limit: 2)
  let last = try #require(second.tasks.first)
  #expect(try await store.unplannedTodayCandidates(text: last.title).tasks.map(\.id) == [last.id])
  #expect(await store.addExistingTasksToToday([last], on: day))
  _ = try await core.updateTask(.init(id: last.id, plannedDate: .set(later)))
  await store.performUndoOffer()
  #expect(try await core.loadTask(id: last.id).plannedDate == later)
}

@MainActor
struct MobileTodayEmptyStateTests {
  @Test("A free day can start a task even when every open task is already scheduled")
  func entryChoice() async throws {
    let core = try makeInMemoryCore()
    let store = MobileStore(core: core)
    #expect(store.emptyDayEntry == .quiet)
    await store.refresh()
    #expect(store.emptyDayEntry == .firstTask)
    #expect(!store.hasTodayScheduleContent)
    let later = try store.captureStorageDate(daysFromLogicalToday: 4)
    _ = try await core.createTask(.init(title: "Planned", plannedDate: later))
    await store.refresh()
    #expect(try await store.unplannedTodayCandidates().tasks.isEmpty)
    #expect(store.emptyDayEntry == .plan)
    #expect(!store.hasTodayScheduleContent)
    store.isSetupCompleted = false
    #expect(store.emptyDayEntry == .quiet)
    store.isSetupCompleted = true
    let task = try await core.createTask(title: "Finished", notes: "")
    _ = try await core.completeTask(id: task.id)
    await store.loadDoneTodayCount()
    #expect(store.emptyDayEntry == .quiet)
  }

  @Test("An appointment on its own keeps the iPad schedule visible")
  func eventWithoutTasks() async throws {
    let core = try makeInMemoryCore()
    let store = MobileStore(core: core)
    await store.refresh()
    let day = store.logicalTodayString
    _ = try await core.createCalendarEvent(
      title: "Standup", startDate: day, endDate: day, startTime: "15:00", endTime: "15:30",
      allDay: false, location: nil, notes: nil)
    await store.refresh()
    #expect(store.snapshot.today.tasks.isEmpty)
    #expect(store.hasTodayScheduleContent)
  }

  @Test("An empty Today sheet can be swiped away without dating the next Inbox task")
  func swipeAway() throws {
    let store = MobileStore(core: try makeInMemoryCore(), todayString: { "2026-12-31" })
    store.openCaptureForToday()
    #expect(store.isPresentingCapture)
    #expect(store.captureDraft.defaultPlannedDate == PlannedDayBridge.storageDate(forLogicalDay: "2026-12-31"))
    #expect(!store.captureDraft.hasContent)
    let closing = store.captureDraft
    store.isPresentingCapture = false
    #expect(store.closingCaptureDraft == closing)
    #expect(store.captureDraft == MobileCaptureDraft())
    store.openCaptureFromCurrentScope()
    #expect(store.closingCaptureDraft == nil)
    #expect(store.captureDraft.defaultPlannedDate == nil)
    store.closeCaptureEmptyingDraft()

    store.openCaptureForToday()
    store.captureDraft.defaultPlannedDate = nil
    #expect(try store.captureTaskDraft(line: "Read", notes: "").plannedDate == nil)
    store.isPresentingCapture = false
    #expect(store.captureDraft == MobileCaptureDraft())
  }

  @Test("The Today shortcut preserves an unfinished capture and protects edits to its date")
  func preserveDraft() throws {
    let store = MobileStore(core: try makeInMemoryCore())
    store.captureDraft.notes = "Keep this note"
    store.openCaptureForToday()
    #expect(!store.isPresentingCapture)
    #expect(store.captureDraft.notes == "Keep this note")
    #expect(store.captureDraft.defaultPlannedDate == nil)

    store.captureDraft.notes = ""
    store.openCaptureForToday()
    store.captureDraft.defaultPlannedDate = try store.captureStorageDate(daysFromLogicalToday: 2)
    #expect(store.captureDraft.hasContent)
    let edited = store.captureDraft
    store.isPresentingCapture = false
    store.openCaptureForToday()
    #expect(store.captureDraft == edited)
    #expect(!store.isPresentingCapture)
  }

  @Test("Today plans a new task without adding a deadline and respects explicit dates on other lines")
  func saveForToday() async throws {
    let core = try makeInMemoryCore()
    let store = MobileStore(core: core)
    await store.refresh()
    let today = try store.captureStorageDate(daysFromLogicalToday: 0)
    let tomorrow = try store.captureStorageDate(daysFromLogicalToday: 1)
    store.openCaptureForToday()
    store.captureDraft.title = "Read\nCall tomorrow"
    await store.submitCaptureDraft()
    #expect(store.errorMessage == nil)
    let rows = try await core.listTasks(
      status: "open", listID: nil, priority: nil, text: nil, limit: 10, offset: 0
    ).tasks
    let read = try #require(rows.first { $0.title == "Read" })
    #expect(read.plannedDate == today && read.dueDate == nil)
    #expect(store.hasTodayScheduleContent)
    #expect(rows.first { $0.title == "Call" }?.plannedDate == tomorrow)
    #expect(store.captureDraft == MobileCaptureDraft())
  }
}
