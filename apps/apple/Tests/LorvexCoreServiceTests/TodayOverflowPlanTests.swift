import Foundation
import LorvexCore
import Testing

@Test("Moving Today overflow preserves carry-over plans and rechecks stale selections")
func moveTodayOverflowAndRestore() async throws {
  let core = try SwiftLorvexCoreService.inMemory()
  let day = try #require(try await core.loadToday().logicalDay)
  let today = try #require(PlannedDayBridge.storageDate(forLogicalDay: day))
  let yesterday = try #require(PlannedDayBridge.storageDate(forLogicalDay: day, addingDays: -1))
  let tomorrow = try #require(PlannedDayBridge.storageDate(forLogicalDay: day, addingDays: 1))
  let historical = try await core.createTask(
    .init(
      title: "Carried from yesterday", estimatedMinutes: 45,
      plannedDate: yesterday, plannedTime: 660..<700))
  let stays = try await core.createTask(.init(title: "Keep today", estimatedMinutes: 20, plannedDate: today))
  let started = try await core.createTask(
    .init(title: "Started in another window", estimatedMinutes: 30, plannedDate: today))
  let deadline = try await core.createTask(.init(title: "Due date added", estimatedMinutes: 30, plannedDate: today))
  let timed = try await core.createTask(.init(title: "Time now booked", estimatedMinutes: 30, plannedDate: today))
  let revised = try await core.createTask(.init(title: "Estimate revised", estimatedMinutes: 30, plannedDate: today))
  let rows = LorvexCalmToday.Overbooked(
    workMinutes: 185, freeMinutes: 30,
    candidates: [historical, stays, started, deadline, timed, revised]
  ).planningRows
  _ = try await core.startTask(id: started.id)
  _ = try await core.updateTask(.init(id: deadline.id, dueDate: .set(today)))
  _ = try await core.saveDayTimes(date: day, times: [.init(taskID: timed.id, time: 660..<690)])
  _ = try await core.updateTask(.init(id: revised.id, estimatedMinutes: .set(90)))
  let chosen = rows.filter { $0.id != stays.id }
  let changes = try await core.moveTodayOverflow(chosen + chosen, on: day)
  #expect(changes.map(\.id) == [historical.id])
  let moved = try await core.loadTask(id: historical.id)
  #expect(moved.plannedDate == tomorrow)
  #expect(moved.plannedTime == nil)
  #expect(try await core.loadTask(id: stays.id).plannedDate == today)
  #expect(try await core.moveTodayOverflow(chosen, on: day).isEmpty)
  try await core.restoreReviewTasks(changes, undo: true)
  let restored = try await core.loadTask(id: historical.id)
  #expect(restored.plannedDate == yesterday)
  #expect(restored.plannedTime == historical.plannedTime)
  #expect(restored.deferCount == historical.deferCount)
  #expect(try await core.moveTodayOverflow(chosen, on: LorvexDateFormatters.ymdUTC.string(from: yesterday)).isEmpty)
}

@Test("Suggest times leaves assistant work in place and schedules around its reservation")
func scheduleAroundAssistantReservations() async throws {
  let core = try SwiftLorvexCoreService.inMemory()
  let day = try #require(try await core.loadToday().logicalDay)
  let target = try #require(LorvexDateFormatters.ymdUTCAddingDays(day, days: 1))
  let date = try #require(PlannedDayBridge.storageDate(forLogicalDay: target))
  let held = try await core.createTask(.init(title: "Find sources", estimatedMinutes: 120, plannedDate: date))
  let booked = try await core.createTask(
    .init(
      title: "Check numbers", estimatedMinutes: 75,
      plannedDate: date, plannedTime: 525..<570))
  let own = try await core.createTask(.init(title: "Make edits", estimatedMinutes: 30, plannedDate: date))
  _ = try await core.delegateTask(id: held.id, request: nil)
  _ = try await core.delegateTask(id: booked.id, request: nil)

  func suggest() async throws -> DayTimesProposal {
    try await core.proposeDayTimes(
      date: target, workingHoursStart: "09:00", workingHoursEnd: "10:00",
      includeCalendarEvents: false, keepFree: [])
  }
  let proposal = try await suggest()
  #expect(proposal.placements.map(\.id) == [booked.id, own.id])
  #expect(proposal.placements.map(\.time) == [525..<570, 570..<600])
  #expect(proposal.unscheduled.isEmpty)
  #expect(proposal.hasSuggestedTimes)
  _ = try await core.delegateTask(id: own.id, request: nil)
  let onlyReservation = try await suggest()
  #expect(!onlyReservation.hasSuggestedTimes)
  #expect(onlyReservation.placements.map(\.id) == [booked.id])
  _ = try await core.returnDelegatedTask(id: held.id, result: "Two sources to review")
  let back = try await suggest()
  #expect(back.unscheduled.map(\.id) == [held.id])
  #expect(back.placesNothing)
  _ = try await core.clearTaskDelegation(id: own.id)
  #expect(try await suggest().hasSuggestedTimes)
}

@Test("An assistant handoff while deciding prevents stale timing and defer actions")
func personalPlannerRechecksHandoffs() async throws {
  let core = try SwiftLorvexCoreService.inMemory()
  let day = try #require(try await core.loadToday().logicalDay)
  let date = try #require(PlannedDayBridge.storageDate(forLogicalDay: day))
  let task = try await core.createTask(.init(title: "Summarize", estimatedMinutes: 20, plannedDate: date))
  let rows = LorvexCalmToday.Overbooked(workMinutes: 90, freeMinutes: 20, candidates: [task]).planningRows
  var proposal = DayTimesProposal(
    date: day, workingHours: 540..<1020, availableMinutes: 60,
    placements: [.init(task: task, time: 540..<560)], unscheduled: [])
  _ = try await core.delegateTask(id: task.id, request: "List three options")
  let committed = try await core.commitDayTimes(.accept(proposal))
  #expect(committed.undo == nil)
  #expect(try await core.loadTask(id: task.id).plannedTime == nil)
  proposal.placements = []
  proposal.unscheduled = [task]
  let skipped = try await core.deferUnscheduledTasks(in: proposal)
  #expect(skipped.skipped == [task.id])
  #expect(try await core.moveTodayOverflow(rows, on: day).isEmpty)
  #expect(try await core.loadTask(id: task.id).plannedDate == date)
}
