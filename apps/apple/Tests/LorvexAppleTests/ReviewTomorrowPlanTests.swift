import Foundation
import LorvexCore
import Testing

@testable import LorvexApple
@testable import LorvexMobile

@MainActor
@Test("Tomorrow accounts for overlapping events, timed work, and the chosen unfinished tasks")
func forecastAndMoveReviewSelection() async throws {
  let core = try SwiftLorvexCoreService.inMemory()
  let store = AppStore(core: core)
  await store.refresh()
  let today = store.logicalTodayDateString
  let tomorrow = try #require(LorvexDateFormatters.ymdUTCAddingDays(today, days: 1))
  let from = try #require(PlannedDayBridge.storageDate(forLogicalDay: today))
  let to = try #require(PlannedDayBridge.storageDate(forLogicalDay: tomorrow))
  let carry = try await core.createTask(.init(title: "Carry", estimatedMinutes: 45, plannedDate: from))
  let leave = try await core.createTask(.init(title: "Leave", plannedDate: from))
  let existing = try await core.createTask(.init(title: "Scheduled", plannedDate: to, plannedTime: 720..<750))
  let unknown = try await core.createTask(.init(title: "Estimate later", plannedDate: to))
  for (start, end) in [("08:30", "10:00"), ("09:30", "10:30")] {
    _ = try await core.importCalendarEvent(
      id: UUID().uuidString.lowercased(), title: "Meeting",
      startDate: tomorrow, startTime: start, endDate: tomorrow, endTime: end,
      allDay: false, location: nil, notes: nil, url: nil, color: nil, eventType: "event", personName: nil,
      attendees: nil, timezone: nil, recurrence: nil, seriesId: nil, recurrenceInstanceDate: nil)
  }
  store.navigateToWorkspace(.reviews)
  await store.refresh()
  let agenda = try #require(await store.loadTomorrowAgenda())
  let summary = try await core.loadDaySummary(date: today)
  let chosen = summary.unfinishedTasks.filter { $0.id == carry.id }
  #expect(await store.saveWorkingHoursPreference(start: "09:00", end: "11:00"))
  let window = try #require(store.workdayWindow)
  #expect(window == 540..<660)
  let all = ReviewTomorrowLoad(agenda: agenda, window: window, selected: summary.unfinishedTasks)
  #expect(all.meetingMinutes == 90)
  #expect(all.existingMinutes == 30)
  #expect(all.selectedMinutes == 45)
  #expect(all.unknownCount == 2)
  #expect(all.plannedMinutes - window.count == 45)
  let partial = ReviewTomorrowLoad(agenda: agenda, window: window, selected: chosen)
  #expect(partial.unknownCount == 1)
  let quiet = ReviewTomorrowLoad(agenda: .init(key: tomorrow, events: [], tasks: []), window: window, selected: chosen)
  #expect(window.count - quiet.plannedMinutes == 75)

  let undo = UndoManager()
  undo.groupsByEvent = false
  undo.beginUndoGrouping()
  await store.arrangeReviewTasks(chosen, reviewedOn: today, destination: .day(tomorrow), undoManager: undo)
  undo.endUndoGrouping()
  let moved = try #require(await store.loadTomorrowAgenda())
  #expect(Set(moved.tasks.map(\.id)) == Set([existing.id, unknown.id, carry.id]))
  #expect(try await core.loadTask(id: leave.id).plannedDate == from)
  undo.undo()
  for _ in 0..<150 {
    if try await core.loadTask(id: carry.id).plannedDate == from { break }
    try await Task.sleep(for: .milliseconds(20))
  }
  #expect(try await core.loadTask(id: carry.id).plannedDate == from)
  #expect(Set(try #require(await store.loadTomorrowAgenda()).tasks.map(\.id)) == Set([existing.id, unknown.id]))
}

@Test("A single-day forecast includes actionable work beyond the first fifty calendar rows")
func tomorrowReadsEveryPlannedTask() async throws {
  let core = try SwiftLorvexCoreService.inMemory()
  let date = try #require(PlannedDayBridge.storageDate(forLogicalDay: "2026-10-13"))
  for index in 0..<54 {
    _ = try await core.createTask(.init(title: "Task \(index)", estimatedMinutes: 5, plannedDate: date))
  }
  let agenda = try await LorvexAgendaDay.loadDay(after: "2026-10-12", from: core)
  #expect(agenda.tasks.count == 54)
  #expect(agenda.tasks.compactMap(\.estimatedMinutes).reduce(0, +) == 270)
}

@Test("Planning tomorrow leaves earlier deadlines for an explicit choice")
func tomorrowSelectionFollowsDisplayedDeadlines() {
  let day = "2026-12-01"
  let tasks = [nil, "2026-11-29", "2026-11-30", day, "2026-12-02"].enumerated().map { i, due in
    ReviewTaskSummary(id: String(i), title: "Task", status: "open", deferCount: 0, dueDate: due)
  }
  var selection = ReviewTomorrowSelection(movingTo: day, tasks: tasks)
  #expect(tasks.filter { selection[$0] }.map(\.id) == ["0", "3", "4"])
  selection[tasks[2]] = true
  #expect(selection[tasks[2]])
  var changed = tasks[2]
  changed.dueDate = "2026-11-28"
  #expect(!selection[changed])
  let suggested = ReviewTomorrowSelection(movingTo: day, tasks: tasks, suggestedIDs: ["1", "4"])
  #expect(tasks.filter { suggested[$0] }.map(\.id) == ["4"])
}

@Test("A deadline brought forward after preview is rechecked when the move is saved")
func changedDeadlineDuringTomorrowPreview() async throws {
  let core = try makeInMemoryCore()
  let day = try #require(try await core.loadToday().logicalDay)
  let tomorrow = try #require(LorvexDateFormatters.ymdUTCAddingDays(day, days: 1))
  let from = try #require(PlannedDayBridge.storageDate(forLogicalDay: day))
  let to = try #require(PlannedDayBridge.storageDate(forLogicalDay: tomorrow))
  let task = try await core.createTask(.init(title: "Submit draft", plannedDate: from))
  let ready = try await core.createTask(.init(title: "Book the room", plannedDate: from))
  let shown = try await core.loadDaySummary(date: day).unfinishedTasks
  _ = try await core.updateTask(.init(id: task.id, dueDate: .set(from)))
  let changes = try await core.arrangeReviewTasks(shown, reviewedOn: day, destination: .day(tomorrow))
  #expect(changes.map(\.id) == [ready.id])
  let notice = try #require(ReviewTaskChange.unmovedNotice(for: shown, changes: changes))
  #expect(notice.contains(task.title) && !notice.contains(ready.title))
  #expect(try await core.loadTask(id: task.id).plannedDate == from)
  let revised = try await core.loadDaySummary(date: day).unfinishedTasks
  #expect(try await core.arrangeReviewTasks(revised, reviewedOn: day, destination: .day(tomorrow)).count == 1)
  let moved = try await core.loadTask(id: task.id)
  #expect(moved.plannedDate == to)
  #expect(moved.dueDate == from)
}

@MainActor
@Test(
  "A failed move keeps the picker open, and retry closes it at commit even if refreshing Today fails",
  arguments: [false, true])
func retryTomorrowMove(onPhone: Bool) async throws {
  let core = try makeInMemoryCore()
  let stub = StubCoreService(preview: core)
  let day = try #require(try await core.loadToday().logicalDay)
  let next = try #require(LorvexDateFormatters.ymdUTCAddingDays(day, days: 1))
  let from = try #require(PlannedDayBridge.storageDate(forLogicalDay: day))
  let to = try #require(PlannedDayBridge.storageDate(forLogicalDay: next))
  let task = try await core.createTask(.init(title: "Chosen", plannedDate: from))
  let rows = try await core.loadDaySummary(date: day).unfinishedTasks
  let phone = MobileStore(core: stub, todayString: { day })
  let mac = AppStore(core: stub)
  if onPhone { await phone.refresh() } else { await mac.refresh() }

  let submission = ReviewTomorrowSubmission()
  var closed = 0
  func submit(to destination: String) -> Task<Void, Never>? {
    let readsBeforeWrite = stub.loadTodayCallCount
    return submission.submit(rows) { selected, committed in
      if onPhone {
        await phone.arrangeReviewTasks(
          selected, reviewedOn: day, destination: .day(destination),
          tomorrow: next, onCommitted: committed)
      } else {
        await mac.arrangeReviewTasks(
          selected, reviewedOn: day, destination: .day(destination),
          undoManager: nil, onCommitted: committed)
      }
    } dismiss: {
      #expect(stub.loadTodayCallCount == readsBeforeWrite)
      closed += 1
    }
  }

  let first = try #require(submit(to: "invalid"))
  #expect(submit(to: next) == nil)
  await first.value
  #expect(closed == 0 && submission.needsRetry && !submission.isSaving)
  #expect(try await core.loadTask(id: task.id).plannedDate == from)
  #expect((onPhone ? phone.errorMessage : mac.errorMessage) != nil)
  phone.errorMessage = nil
  mac.errorMessage = nil
  stub.loadTodayError = .unsupportedOperation("Today unavailable after commit")
  let retry = try #require(submit(to: next))
  #expect(submission.isSaving && !submission.needsRetry)
  await retry.value
  // A committed submission stays saving while its picker slides away.
  #expect(closed == 1 && !submission.needsRetry && submission.isSaving)
  #expect(try await core.loadTask(id: task.id).plannedDate == to)
  #expect((onPhone ? phone.errorMessage : mac.errorMessage) == nil)
}

@Test("A hand-off made after opening Review keeps its time and stays out of tomorrow and Someday")
func reviewHandoffReservation() async throws {
  let core = try await makeSeededInMemoryCore()
  let day = seedToday()
  let tomorrow = seedToday(addingDays: 1)
  let today = try #require(PlannedDayBridge.storageDate(forLogicalDay: day))
  let personal = try await core.createTask(.init(title: "Packing", plannedDate: today))
  let task = try await core.createTask(.init(title: "Compare routes", plannedDate: today, plannedTime: 600..<630))
  let stale = try await core.loadDaySummary(date: day).unfinishedTasks.filter {
    [personal.id, task.id].contains($0.id)
  }
  #expect(stale.count == 2)
  _ = try await core.delegateTask(id: task.id, request: nil)
  let live = try await core.loadDaySummary(date: day).unfinishedTasks
  let held = try #require(live.first { $0.id == task.id })
  #expect(!held.canMoveToTomorrow(tomorrow))
  let moved = try await core.arrangeReviewTasks(stale, reviewedOn: day, destination: .day(tomorrow))
  #expect(moved.map(\.id) == [personal.id])
  // Undo uses the same plan across Review, Today and Calendar. A later
  // handoff does not change that plan's dates, but still takes precedence.
  _ = try await core.delegateTask(id: personal.id, request: nil)
  try await core.restoreReviewTasks(moved, undo: true)
  #expect(try await core.loadTask(id: personal.id).plannedDate == PlannedDayBridge.storageDate(forLogicalDay: tomorrow))
  let parked = try await core.arrangeReviewTasks([held], reviewedOn: day, destination: .someday)
  #expect(parked.isEmpty)
  let remaining = try await core.loadTask(id: task.id)
  #expect(remaining.plannedTime == 600..<630)
  #expect(remaining.status == .open)
  _ = try await core.returnDelegatedTask(id: task.id, result: "Done")
  let replied = try await core.loadDaySummary(date: day).unfinishedTasks
  #expect(replied.first { $0.id == task.id }?.canMoveToTomorrow(tomorrow) == true)
}

@Test("A repeatedly deferred task held by the assistant is evidence, never a Someday suggestion")
func reviewHandoffDecision() async throws {
  let core = try await makeSeededInMemoryCore()
  let today = try #require(PlannedDayBridge.storageDate(forLogicalDay: seedToday()))
  let task = try await core.createTask(.init(title: "Compare venues"))
  for _ in 0..<3 {
    _ = try await core.deferTask(id: task.id, until: today, reason: "not_today", note: nil)
  }
  let original = try await core.loadWeeklyReview()
  #expect(LorvexWeekReviewSentence.decisionTask(original)?.id == task.id)
  _ = try await core.delegateTask(id: task.id, request: nil)
  let review = try await core.loadWeeklyReview()
  #expect(review.frequentlyDeferred.first { $0.id == task.id }?.handoff == .withAssistant)
  #expect(LorvexWeekReviewSentence.decisionTask(review)?.id != task.id)
  #expect(try await core.parkReviewTaskInSomeday(id: task.id)?.changedIDs == nil)
  _ = try await core.returnDelegatedTask(id: task.id, result: "Two options ready")
  let replied = try await core.getWeeklyReviewSnapshot(weekOf: seedToday())
  #expect(replied.frequentlyDeferred.first { $0.id == task.id }?.handoff == .assistantReplied)
  #expect(LorvexWeekReviewSentence.decisionTask(replied)?.id != task.id)
  #expect(try await core.parkReviewTaskInSomeday(id: task.id)?.changedIDs == nil)
  _ = try await core.clearTaskDelegation(id: task.id)
  #expect(try await core.parkReviewTaskInSomeday(id: task.id)?.changedTasks.first?.status == .someday)
}
