import Foundation
import LorvexCore
@testable import LorvexMobile
import Testing

@MainActor
@Test
func mobileStoreCaptureWritesThroughCoreIntoTheInbox() async throws {
  let core = try await makeSeededInMemoryCore()
  let store = MobileStore(
    core: core,
    todayString: { "2026-05-23" },
    now: { Date(timeIntervalSince1970: 1_779_562_800) }
  )

  await store.refresh()
  let selectionBefore = store.selectedTaskID
  store.captureDraft = MobileCaptureDraft(
    title: "  Captured from iPhone  ",
    notes: "Use native mobile capture."
  )
  #expect(store.canSubmitCapture)

  await store.submitCaptureDraft()

  // Captured work is undated, so it belongs to the inbox and not to the day pool.
  let open = try await core.listTasks(
    status: "open", listID: nil, priority: nil, text: nil, limit: 50, offset: 0)
  let created = try #require(open.tasks.first { $0.title == "Captured from iPhone" })
  #expect(created.notes == "Use native mobile capture.")
  #expect(created.plannedDate == nil)
  #expect(created.dueDate == nil)
  #expect(!store.snapshot.today.tasks.contains { $0.id == created.id })
  // The sheet closing is the confirmation: capture pushes no detail route, moves
  // no tab, and leaves the selection alone rather than pointing it at a task the
  // surfaces left on screen could not resolve.
  #expect(!store.isPresentingCapture)
  #expect(store.selectedTaskID == selectionBefore)
  #expect(store.routePath == [])
  #expect(store.captureDraft == MobileCaptureDraft())
  #expect(store.errorMessage == nil)
  #expect(!store.isCapturing)
}

@MainActor
@Test("Capture from a list uses that list, and a named list overrides it for its own line")
func mobileCaptureUsesVisibleListByDefault() async throws {
  let core = try await makeSeededInMemoryCore()
  let reading = try await core.createList(name: "Reading", description: nil)
  let errands = try await core.createList(name: "Errands", description: nil)
  let store = MobileStore(core: core, todayString: { "2026-05-23" })
  await store.refresh()
  store.openListRouteOnCurrentStack(reading.id)
  store.openCaptureFromCurrentScope()
  store.captureDraft.title = "Pick a book\nReturn the parcel #Errands"

  await store.submitCaptureDraft()

  let open = try await core.listTasks(
    status: "open", listID: nil, priority: nil, text: nil, limit: 50, offset: 0)
  #expect(open.tasks.first { $0.title == "Pick a book" }?.listID == reading.id)
  #expect(open.tasks.first { $0.title == "Return the parcel" }?.listID == errands.id)
  #expect(store.captureDraft == MobileCaptureDraft())
}

@MainActor
@Test("Home Screen capture starts in Inbox after dismissing an untouched list capture")
func quickCaptureClearsUnusedListDestination() async throws {
  let core = try await makeSeededInMemoryCore()
  let list = try await core.createList(name: "Reading", description: nil)
  let store = MobileStore(core: core)
  await store.refresh()
  store.openListRouteOnCurrentStack(list.id)
  store.openCaptureFromCurrentScope()
  #expect(store.captureDraft.defaultListID == list.id)

  store.performQuickAction(.quickCapture)
  #expect(store.captureDraft.defaultListID == list.id)

  store.isPresentingCapture = false
  store.performQuickAction(.quickCapture)
  #expect(store.isPresentingCapture)
  #expect(store.captureDraft.defaultListID == nil)
}

@MainActor
@Test("A committed capture can be opened and the next draft started while Today is still loading")
func mobileCaptureConfirmsBeforeReload() async throws {
  let core = StubCoreService(preview: try await makeSeededInMemoryCore())
  let feedback = RecordingFeedbackProvider()
  let store = MobileStore(core: core, feedbackProvider: feedback)
  await store.refresh()

  let reload = ReviewGate()
  core.loadTodayGate = { await reload.hold() }
  store.isPresentingCapture = true
  store.captureDraft = MobileCaptureDraft(title: "Pack the paperback today")
  let save = Task { await store.submitCaptureDraft() }
  await reload.waitUntilHeld()

  #expect(!store.isPresentingCapture)
  #expect(!store.isCapturing)
  #expect(feedback.recorded.contains(.captureSubmitted))
  let receipt = store.captureReceipt
  #expect(receipt?.title == "Pack the paperback")
  if let receipt {
    store.openCaptureReceipt(receipt)
    #expect(store.selectedTask?.title == "Pack the paperback")
  }
  store.isPresentingCapture = true
  store.captureDraft = MobileCaptureDraft(title: "Next thought")
  #expect(store.canSubmitCapture)

  await reload.release()
  await save.value
  #expect(store.isPresentingCapture)
  #expect(store.captureDraft.title == "Next thought")
  #expect(store.captureReceipt == nil)
}

@MainActor
@Test("A pending or failed write keeps the draft without acknowledging or duplicating it")
func mobileCaptureWaitsForCommit() async throws {
  let core = StubCoreService(preview: try await makeSeededInMemoryCore())
  let feedback = RecordingFeedbackProvider()
  let store = MobileStore(core: core, feedbackProvider: feedback)
  let write = ReviewGate()
  core.createTaskGate = { await write.hold() }
  core.createTaskError = .unsupportedOperation("Write failed")
  let draft = MobileCaptureDraft(title: "Pack the paperback", notes: "For the train")
  store.captureDraft = draft
  store.isPresentingCapture = true
  let save = Task { await store.submitCaptureDraft() }
  await write.waitUntilHeld()
  #expect(store.isCapturing)
  #expect(store.isPresentingCapture)
  #expect(store.captureReceipt == nil)
  await store.submitCaptureDraft()
  await write.release()
  await save.value

  #expect(core.createdTaskTitles == [draft.title])
  #expect(store.captureDraft == draft)
  #expect(store.isPresentingCapture && store.canSubmitCapture)
  #expect(store.captureReceipt == nil)
  #expect(store.errorMessage != nil)
  #expect(!feedback.recorded.contains(.captureSubmitted))
}

@Test
func mobileCaptureLineChoiceKeepsBothEditorsAndResetsForFreshInput() {
  let source = " \r\n First \r\n \r\n  Second\r\n\r\n第三行\r\n "
  var draft = MobileCaptureDraft(title: source, notes: "Extra")
  #expect(draft.parsedTitles == ["First", "Second", "第三行"])
  draft.asOneTask = true
  #expect(draft.parsedTitles == ["First"])
  #expect(draft.plan.notes == "  Second\r\n\r\n第三行\n\nExtra")
  draft.asOneTask = false
  #expect(draft.title == source && draft.plan.notes == "Extra")
  #expect(draft.parsedTitles.count == 3)
  draft.asOneTask = true
  draft.title = "First\n \n"
  #expect(!draft.plan.offersChoice && !draft.asOneTask)
  draft.title += "New item"
  #expect(draft.parsedTitles == ["First", "New item"])
}

@MainActor
@Test
func mobileCaptureCorrectionsFollowOnlyTheSingleTitle() async throws {
  let core = try makeInMemoryCore()
  let store = MobileStore(core: core)
  let first = "Read tomorrow"
  let second = "Call tomorrow"
  store.captureDraft.title = first + "\n" + second
  store.captureDraft.asOneTask = true
  let chosen = try store.captureStorageDate(daysFromLogicalToday: 5)
  let tomorrow = try store.captureStorageDate(daysFromLogicalToday: 1)
  store.captureDraft.chooseDay(chosen, for: store.captureParse(first), logicalDay: store.logicalTodayString)
  store.captureDraft.asOneTask = false
  for line in store.captureDraft.parsedTitles {
    #expect(try store.captureTaskDraft(line: line, notes: "").plannedDate == tomorrow)
  }
  store.captureDraft.asOneTask = true
  #expect(try store.captureTaskDraft(line: first, notes: "").plannedDate == chosen)
  store.captureDraft.title = first
  #expect(!store.captureDraft.plan.offersChoice)
  #expect(try store.captureTaskDraft(line: first, notes: "").plannedDate == chosen)
}

@MainActor
@Test
func mobileCaptureOnlyReadsDetailsFromFirstLineWhenSavingNotes() async throws {
  let core = try makeInMemoryCore()
  let project = try await core.createList(name: "Studio", description: nil)
  _ = try await core.createList(name: "House", description: nil)
  let store = MobileStore(core: core)
  await store.refresh()
  let first = "Read tomorrow 20 min"
  let body = "Call every Wednesday #House\n\n  Bring the notes today"
  store.captureDraft = MobileCaptureDraft(title: first + "\n" + body, notes: "Appendix")
  store.captureDraft.defaultListID = project.id
  store.captureDraft.asOneTask = true
  await store.submitCaptureDraft()
  let receipt = try #require(store.captureReceipt)
  #expect(receipt.entries.map(\.title) == ["Read"])
  let saved = try await core.loadTask(id: receipt.entries[0].id)
  #expect(saved.listID == project.id && saved.estimatedMinutes == 20)
  #expect(saved.rawInput == first && saved.recurrence == nil)
  #expect(saved.plannedDate == (try store.captureStorageDate(daysFromLogicalToday: 1)))
  #expect(saved.notes == body + "\n\nAppendix")
  #expect(store.captureDraft == MobileCaptureDraft())
}

@MainActor
@Test
func mobileStoreCaptureCreatesMultipleTasksFromMultilineTitle() async throws {
  let core = try await makeSeededInMemoryCore()
  let store = MobileStore(
    core: core,
    todayString: { "2026-05-23" }
  )

  await store.refresh()
  let selectionBefore = store.selectedTaskID
  store.captureDraft = MobileCaptureDraft(
    title: " First mobile batch task \n\nSecond mobile batch task ",
    notes: "Captured together on mobile."
  )

  await store.submitCaptureDraft()

  let open = try await core.listTasks(
    status: "open", listID: nil, priority: nil, text: nil, limit: 50, offset: 0)
  let first = try #require(open.tasks.first { $0.title == "First mobile batch task" })
  let second = try #require(open.tasks.first { $0.title == "Second mobile batch task" })
  #expect(first.notes == "Captured together on mobile.")
  #expect(second.notes == "Captured together on mobile.")
  // Same inbox contract as the single capture: selection untouched, no route pushed.
  #expect(store.selectedTaskID == selectionBefore)
  #expect(store.routePath == [])
  #expect(store.captureDraft == MobileCaptureDraft())
  #expect(store.errorMessage == nil)
}

@MainActor
@Test
func mobileStoreMutatesTasksThroughNativeMobileActions() async throws {
  let core = try await makeSeededInMemoryCore()
  let controlledTask = try await core.createTask(title: "Controlled mobile defer", notes: "")
  let store = MobileStore(
    core: core,
    todayString: { "2026-05-23" },
    now: { Date(timeIntervalSince1970: 1_779_562_800) }
  )

  await store.refresh()
  let expectedTomorrow = try #require(
    PlannedDayBridge.storageDate(
      forLogicalDay: store.logicalTodayString,
      addingDays: 1))
  let lastTask = try #require(store.snapshot.today.tasks.last)

  #expect(await store.startTask(lastTask.id))
  #expect(store.snapshot.today.tasks.first?.id == lastTask.id, "started work leads Today")
  #expect(store.snapshot.inProgressTasks.map(\.id).contains(lastTask.id))

  #expect(await store.pauseTask(lastTask.id))
  #expect(!store.snapshot.inProgressTasks.map(\.id).contains(lastTask.id))
  #expect(store.snapshot.today.tasks.contains { $0.id == lastTask.id }, "a paused task stays on Today")

  #expect(await store.deferTask(controlledTask.id, byDays: 1))
  // Deferral pushes planned_date to tomorrow, so the task leaves today's pool;
  // the stored row is what carries the result.
  let deferred = try await core.loadTask(id: controlledTask.id)
  #expect(!store.snapshot.today.tasks.contains { $0.id == controlledTask.id })
  #expect(deferred.status == .open)
  // The loaded Today snapshot owns the synced product day; the constructor's
  // device-day closure is only a cold-start fallback before that snapshot.
  #expect(deferred.plannedDate == expectedTomorrow)

  let nextOpenTask = try #require(store.snapshot.today.tasks.first)
  await store.completeTask(nextOpenTask.id)
  // Completed tasks leave the open-only Today snapshot.
  #expect(!store.snapshot.today.tasks.contains { $0.id == nextOpenTask.id })
  #expect(!store.isMutatingTask)
  #expect(store.errorMessage == nil)
}

@MainActor
@Test
func mobileStoreTracksMutatingTaskIDsDuringTaskActions() async throws {
  let core = StubCoreService(preview: try await makeSeededInMemoryCore())
  core.completeTaskDelayNanoseconds = 150_000_000
  let store = MobileStore(
    core: core,
    todayString: { "2026-05-23" }
  )

  await store.refresh()
  let mutatingTask = try #require(store.snapshot.today.tasks.first)
  let unaffectedTask = try #require(store.snapshot.today.tasks.first { $0.id != mutatingTask.id })

  let mutation = Task { await store.completeTask(mutatingTask.id) }
  for _ in 0..<30 where !store.taskIsMutating(mutatingTask.id) {
    try await Task.sleep(nanoseconds: 10_000_000)
  }

  #expect(store.isMutatingTask)
  #expect(store.taskIsMutating(mutatingTask.id))
  #expect(!store.taskIsMutating(unaffectedTask.id))

  _ = await mutation.value
  #expect(!store.isMutatingTask)
  #expect(!store.taskIsMutating(mutatingTask.id))
  #expect(store.mutatingTaskIDs.isEmpty)
}

@MainActor
@Test
func mobileStoreAllowsDifferentTaskMutationsWhileRejectingSameTaskReentry() async throws {
  let core = StubCoreService(preview: try await makeSeededInMemoryCore())
  // Both completions wait at the gate until the test has looked, however
  // slowly the run goes.
  let gate = ReviewGate()
  core.completeTaskGate = { await gate.hold() }
  let store = MobileStore(
    core: core,
    todayString: { "2026-05-23" }
  )

  await store.refresh()
  let first = try #require(store.snapshot.today.tasks.first)
  let second = try #require(store.snapshot.today.tasks.first { $0.id != first.id })

  let firstMutation = Task { await store.completeTask(first.id) }
  await gate.waitUntilHeld()

  let duplicateMutation = Task { await store.completeTask(first.id) }
  let secondMutation = Task { await store.completeTask(second.id) }
  for _ in 0..<600 where !store.taskIsMutating(second.id) {
    try await Task.sleep(nanoseconds: 10_000_000)
  }

  #expect(store.taskIsMutating(first.id))
  #expect(store.taskIsMutating(second.id))
  #expect(store.isMutatingTask)

  await gate.release()
  let duplicateResult = await duplicateMutation.value
  let firstResult = await firstMutation.value
  let secondResult = await secondMutation.value

  #expect(duplicateResult == false)
  #expect(firstResult)
  #expect(secondResult)
  #expect(!store.isMutatingTask)
  #expect(store.mutatingTaskIDs.isEmpty)
}

@MainActor
@Test
func mobileStoreBatchTaskActionsUseUnscopedMutationGuard() async throws {
  let core = StubCoreService(preview: try await makeSeededInMemoryCore())
  core.batchTaskDelayNanoseconds = 150_000_000
  let store = MobileStore(
    core: core,
    todayString: { "2026-05-23" }
  )

  await store.refresh()
  let first = try #require(store.snapshot.today.tasks.first)
  let second = try #require(store.snapshot.today.tasks.first { $0.id != first.id })

  let batch = Task { await store.completeTasks([first.id, second.id]) }
  for _ in 0..<30 where !store.isMutatingTask {
    try await Task.sleep(nanoseconds: 10_000_000)
  }

  #expect(store.isMutatingTask)
  #expect(!store.taskIsMutating(first.id))
  #expect(!store.taskIsMutating(second.id))

  let duplicate = await store.completeTasks([first.id])
  let didBatch = await batch.value

  #expect(!duplicate)
  #expect(didBatch)
  #expect(core.batchCompleteTaskCallCount == 1)
  #expect(!store.isMutatingTask)
  // Completed tasks leave the open-only Today snapshot; the store rows carry
  // the completion evidence.
  #expect(!store.snapshot.today.tasks.contains { $0.id == first.id })
  #expect(!store.snapshot.today.tasks.contains { $0.id == second.id })
  #expect(try await core.preview.loadTask(id: first.id).status == .completed)
  #expect(try await core.preview.loadTask(id: second.id).status == .completed)
}

@MainActor
@Test
func mobileStoreTogglesChecklistItemFromDetailRoute() async throws {
  let core = try await makeSeededInMemoryCore()
  let store = MobileStore(
    core: core,
    todayString: { "2026-05-23" }
  )

  await store.refresh()
  let task = try #require(store.snapshot.today.tasks.first)
  _ = try await core.addTaskChecklistItem(taskID: task.id, text: "Confirm mobile checklist")
  await store.refresh()
  store.openNavigationTarget(MobileNavigationTarget(route: .task(task.id)))

  #expect(store.selectedTask?.id == task.id)

  // Find an incomplete checklist item (seed data may have pre-completed items).
  let checklistItem = try #require(
    store.selectedTask?.checklistItems.first { $0.completedAt == nil })
  await store.toggleChecklistItem(checklistItem)
  #expect(
    store.selectedTask?.checklistItems.first { $0.id == checklistItem.id }?.completedAt != nil)
  #expect(store.errorMessage == nil)
}

@MainActor
@Test
func mobileStoreKeepsInvalidCaptureLocal() async throws {
  let store = MobileStore(
    core: try await makeSeededInMemoryCore(),
    todayString: { "2026-05-23" }
  )
  store.captureDraft = MobileCaptureDraft(title: "   ", notes: "No title.")

  await store.submitCaptureDraft()

  #expect(store.captureDraft.notes == "No title.")
  #expect(store.snapshot.today == .empty)
  #expect(!store.isCapturing)
}

@MainActor
@Test
func mobileCaptureReadsDetailsOutOfEachLine() async throws {
  let core = try await makeSeededInMemoryCore()
  let store = MobileStore(core: core, todayString: { "2026-05-23" })
  await store.refresh()
  let list = try #require(store.lists?.lists.first)
  let hashName = list.name.filter { $0.isLetter || $0.isNumber }

  let preview = store.capturePreview("Call the caterer tomorrow 20 min #\(hashName)")
  #expect(preview.title == "Call the caterer")
  #expect(preview.words.map(\.id) == ["when", "length", "list"])
  #expect(store.capturePreview("Water the plants") == .empty)

  store.captureDraft = MobileCaptureDraft(
    title: "Call the caterer tomorrow 20 min #\(hashName)\nSort photos low priority")
  await store.submitCaptureDraft()

  #expect(store.errorMessage == nil)
  let open = try await core.listTasks(
    status: "open", listID: nil, priority: nil, text: nil, limit: 50, offset: 0)
  let caterer = try #require(open.tasks.first { $0.title == "Call the caterer" })
  #expect(caterer.plannedDate == (try store.captureStorageDate(daysFromLogicalToday: 1)))
  #expect(caterer.estimatedMinutes == 20)
  #expect(caterer.listID == list.id)
  #expect(caterer.rawInput == "Call the caterer tomorrow 20 min #\(hashName)")
  let photos = try #require(open.tasks.first { $0.title == "Sort photos" })
  #expect(photos.priority == .p3)
  #expect(photos.plannedDate == nil)
}

@Test
func batchCreateKeepsEveryDraftField() async throws {
  // The batch path writes the same fields as the single create, raw input and
  // hide-until included.
  let core = try await makeSeededInMemoryCore()
  let day = try #require(LorvexDateFormatters.ymdUTC.date(from: "2026-06-01"))
  var draft = TaskCreateDraft(title: "Batch with details")
  draft.rawInput = "Batch with details tomorrow"
  draft.availableFrom = day
  let created = try await core.batchCreateTasks([draft, TaskCreateDraft(title: "Second")])
  let task = try #require(created.first { $0.title == "Batch with details" })
  #expect(task.rawInput == "Batch with details tomorrow")
  #expect(task.availableFrom == day)
}

@MainActor
@Test
func mobileCaptureOfSeveralLinesKeepsTimesAndRepeats() async throws {
  let core = try await makeSeededInMemoryCore()
  // The core's own logical today: a repeating task's first occurrence is
  // never earlier than it.
  let store = MobileStore(core: core)
  await store.refresh()
  let firstOccurrence = try #require(store.captureParse("Standup every mon and thu 9:30am").resolvedDueDayOffset)

  #expect(
    store.capturePreview("Standup every mon and thu 9:30am").words.map(\.id) == ["when", "time", "repeats"])

  store.captureDraft = MobileCaptureDraft(title: "Standup every mon and thu 9:30am\nDentist 4pm")
  await store.submitCaptureDraft()

  #expect(store.errorMessage == nil)
  let open = try await core.listTasks(
    status: "open", listID: nil, priority: nil, text: nil, limit: 50, offset: 0)
  let standup = try #require(open.tasks.first { $0.title == "Standup" })
  #expect(standup.recurrence?.byDay == ["MO", "TH"])
  let monday = try store.captureStorageDate(daysFromLogicalToday: firstOccurrence)
  #expect(standup.dueDate == monday)
  #expect(standup.plannedDate == monday)
  #expect(standup.plannedTime == (9 * 60 + 30)..<(10 * 60))
  let dentist = try #require(open.tasks.first { $0.title == "Dentist" })
  #expect(dentist.plannedDate == (try store.captureStorageDate(daysFromLogicalToday: 0)))
  #expect(dentist.plannedTime == (16 * 60)..<(16 * 60 + 30))
  #expect(dentist.recurrence == nil)
}

@MainActor
@Test
func mobileCaptureCanSaveOriginalTitlesAcrossABatch() async throws {
  let core = try await makeSeededInMemoryCore()
  let store = MobileStore(core: core)
  let titles = ["看 Watch The Day After Tomorrow", "Read #work at 3pm"]
  store.captureDraft = MobileCaptureDraft(title: titles.joined(separator: "\n"), notes: "Film club")
  store.captureDraft.keepsOriginalTitle = true
  await store.submitCaptureDraft()
  #expect(store.captureDraft == MobileCaptureDraft())

  let rows = try await core.listTasks(
    status: "open", listID: nil, priority: nil, text: nil, limit: 100, offset: 0
  ).tasks
  for title in titles {
    let task = try #require(rows.first { $0.title == title })
    #expect(task.plannedDate == nil && task.dueDate == nil && task.plannedTime == nil)
    #expect(task.tags.isEmpty && task.notes == "Film club")
  }
}

@Test func captureReceiptDistinguishesWorkTimesFromDeadlines() throws {
  let day = "2026-12-31"
  let today = try #require(PlannedDayBridge.storageDate(forLogicalDay: day))
  let tomorrow = try #require(PlannedDayBridge.storageDate(forLogicalDay: day, addingDays: 1))
  var session = LorvexTask(
    id: "one", title: "Studio session", notes: "", priority: .p2,
    status: .open, dueDate: tomorrow, plannedDate: today, plannedTime: 555..<585, estimatedMinutes: nil, tags: [])
  let single = try #require(MobileCaptureReceipt(tasks: [session], lists: []))
  let schedule = try #require(single.entries[0].schedule(on: day))
  let work = LorvexDayPhrase.phrase(for: today, logicalDay: day, position: .leading)
  let due = LorvexTaskRowPlan.dueLabel(LorvexDayPhrase.phrase(for: tomorrow, logicalDay: day, position: .inline))
  let slot = lorvexClockRangeLabel(startMinutes: 555, endMinutes: 585)
  #expect(schedule == [work, slot, due].joined(separator: " · "))
  let confirmation = try #require(single.detail(on: day))
  #expect(confirmation.contains(schedule) && confirmation.contains(LorvexListNaming.localizedInboxName))
  #expect(single.entries[0].schedule(on: "2027-01-01") != schedule)

  session.plannedDate = tomorrow
  let shared = MobileCaptureReceipt.Entry(session, listName: nil)
  let both = LorvexTaskRowPlan.plannedAndDueLabel(
    LorvexDayPhrase.phrase(for: tomorrow, logicalDay: day, position: .inline))
  #expect(shared.schedule(on: day) == [both, slot].joined(separator: " · "))
  session.plannedDate = nil
  session.plannedTime = nil
  #expect(MobileCaptureReceipt.Entry(session, listName: nil).schedule(on: day) == due)
  session.dueDate = nil
  #expect(MobileCaptureReceipt.Entry(session, listName: nil).schedule(on: day) == nil)
}

@MainActor
@Test
func captureReceiptOpensCommittedTasksOnTheCurrentTab() async throws {
  let core = try await makeSeededInMemoryCore()
  let store = MobileStore(core: core, todayString: { "2026-05-23" })
  await store.refresh()
  let list = try #require(store.lists?.lists.first { !$0.isInbox })
  let token = list.name.filter { $0.isLetter || $0.isNumber }
  store.selectedTab = .calendar
  store.captureDraft = MobileCaptureDraft(title: "Call the cinema tomorrow #\(token)\nPick seats")
  await store.submitCaptureDraft()

  let batch = try #require(store.captureReceipt)
  #expect(batch.entries.map(\.title) == ["Call the cinema", "Pick seats"])
  let first = try await core.loadTask(id: batch.entries[0].id)
  #expect(batch.entries[0].plannedDate == first.plannedDate)
  #expect(batch.entries[0].schedule(on: store.logicalTodayString) != nil)
  #expect(batch.entries[1].schedule(on: store.logicalTodayString) == nil)
  #expect(batch.destinations == [list.displayName, LorvexListNaming.localizedInboxName])
  #expect(store.calendarRoutePath.isEmpty)
  store.openCaptureReceipt(batch)
  #expect(store.selectedTab == .calendar)
  #expect(store.calendarRoutePath == [.capturedTasks(batch)])
  #expect(store.captureReceipt == nil)
  store.openTaskRouteOnCurrentStack(batch.entries[1].id)
  #expect(store.calendarRoutePath.last == .task(batch.entries[1].id))

  store.selectedTab = .today
  store.captureDraft = MobileCaptureDraft(title: "Find the ticket")
  await store.submitCaptureDraft()
  let single = try #require(store.captureReceipt)
  #expect(single.title == "Find the ticket")
  #expect(single.destinations == [LorvexListNaming.localizedInboxName])
  store.openCaptureReceipt(batch)
  #expect(store.captureReceipt == single)
  #expect(store.routePath.isEmpty)
  store.openCaptureReceipt(single)
  #expect(store.routePath == [.task(single.id)])
  #expect(store.selectedTaskID == single.id)
}

@MainActor
@Test("A list shortcut starts capture without navigating or moving an unfinished draft")
func listShortcutCapturesInPlace() async throws {
  let core = try await makeSeededInMemoryCore()
  let store = MobileStore(core: core)
  await store.refresh()
  let list = try #require(store.lists?.lists.first { !$0.isInbox })
  let inbox = try #require(store.lists?.lists.first { $0.isInbox })
  store.openWorkspaceDestination(.tasks)
  store.openCapture(in: list)
  #expect(store.isPresentingCapture)
  #expect(store.captureDraft.defaultListID == list.id)
  #expect(store.tasksRoutePath.isEmpty)
  store.captureDraft.title = "Sketch the cover"
  await store.submitCaptureDraft()
  let open = try await core.listTasks(
    status: "open", listID: list.id, priority: nil, text: nil, limit: 50, offset: 0)
  #expect(open.tasks.contains { $0.title == "Sketch the cover" })
  #expect(store.tasksRoutePath.isEmpty)

  store.captureDraft.notes = "Keep this note"
  store.openCapture(in: list)
  #expect(!store.isPresentingCapture)
  #expect(store.captureDraft.defaultListID == nil)
  #expect(store.captureDraft.notes == "Keep this note")
  store.captureDraft = MobileCaptureDraft()
  store.openCapture(in: list)
  store.isPresentingCapture = false
  store.openCapture(in: inbox)
  #expect(store.isPresentingCapture)
  #expect(store.captureDraft.defaultListID == inbox.id)
}

@MainActor
@Test("An obsolete list action cannot send the new task to Inbox")
func archivedListShortcutRefusesCapture() async throws {
  let store = MobileStore(core: try await makeSeededInMemoryCore())
  await store.refresh()
  let list = try #require(store.lists?.lists.first { !$0.isInbox })
  #expect(await store.setListArchived(list, archived: true))
  store.openCapture(in: list)
  #expect(!store.isPresentingCapture)
  #expect(store.captureDraft == MobileCaptureDraft())
}

@MainActor
@Test("A closed capture sheet keeps showing its draft until it opens again")
func mobileCaptureKeepsTheClosedDraftForTheSheet() async throws {
  let core = try await makeSeededInMemoryCore()
  let reading = try await core.createList(name: "Reading", description: nil)
  let store = MobileStore(core: core, todayString: { "2026-05-23" })
  await store.refresh()
  store.openListRouteOnCurrentStack(reading.id)

  // Cancel on an untouched sheet opened from a list.
  store.openCaptureFromCurrentScope()
  store.closeCaptureEmptyingDraft()
  #expect(!store.isPresentingCapture)
  #expect(store.captureDraft == MobileCaptureDraft())
  #expect(store.closingCaptureDraft?.defaultListID == reading.id)

  // Opening again starts from the list in view, with nothing kept.
  store.openCaptureFromCurrentScope()
  #expect(store.closingCaptureDraft == nil)
  #expect(store.captureDraft.defaultListID == reading.id)

  // Add.
  store.captureDraft.title = "Pick a book"
  await store.submitCaptureDraft()
  #expect(store.captureDraft == MobileCaptureDraft())
  #expect(store.closingCaptureDraft?.title == "Pick a book")
  #expect(store.closingCaptureDraft?.defaultListID == reading.id)
}
