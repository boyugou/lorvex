import XCTest

@testable import LorvexCore

/// The list of what assistants did names each item in its own words and says what happened to it,
/// also after the item is gone.
final class AssistantActivityTests: XCTestCase {
  private func assist<Value: Sendable>(
    _ tool: String, _ write: @Sendable () async throws -> Value
  ) async throws -> Value {
    try await SwiftLorvexCoreService.$currentInitiator.withValue(
      SwiftLorvexCoreService.ChangelogInitiator.assistant
    ) {
      try await SwiftLorvexCoreService.$currentMCPTool.withValue(tool) { try await write() }
    }
  }

  private func newest(_ service: SwiftLorvexCoreService) async throws -> AssistantActivity {
    let entries = try await service.loadAssistantActivity(limit: 1).entries
    return try XCTUnwrap(entries.first)
  }

  func testNamesTheTaskAndWhatHappenedToIt() async throws {
    let service = try SwiftLorvexCoreService.inMemory()
    let task = try await assist("create_task") { try await service.createTask(title: "Book the room", notes: "") }
    var entry = try await newest(service)
    XCTAssertEqual(entry.subject, .task)
    XCTAssertEqual(entry.action, .created)
    XCTAssertEqual(entry.items, [.init(id: task.id, name: "Book the room")])
    XCTAssertEqual(entry.route(to: entry.items[0]), .task(task.id))
    XCTAssertNil(entry.items[0].changeID)

    _ = try await assist("update_task") {
      try await service.updateTask(.init(id: task.id, title: "Reserve the room"))
    }
    entry = try await newest(service)
    XCTAssertEqual(entry.action, .changed)
    XCTAssertNotNil(entry.items[0].changeID)
    XCTAssertEqual(entry.items.map(\.name), ["Reserve the room"])

    _ = try await assist("complete_task") { try await service.completeTask(id: task.id) }
    entry = try await newest(service)
    XCTAssertEqual(entry.action, .completed)
    XCTAssertNil(entry.items[0].changeID)

    let page = try await service.loadAssistantActivity(limit: 2)
    XCTAssertEqual(page.entries.map(\.action), [.completed, .changed])
    XCTAssertTrue(page.hasEarlier)
    // Every row shows the name the task has now.
    XCTAssertEqual(page.entries.flatMap(\.items).map(\.name), ["Reserve the room", "Reserve the room"])
  }

  func testLeavesOutWhatThePersonDid() async throws {
    let service = try SwiftLorvexCoreService.inMemory()
    _ = try await service.createTask(title: "Mine", notes: "")
    let page = try await service.loadAssistantActivity(limit: 10)
    XCTAssertEqual(page, AssistantActivityPage(entries: [], hasEarlier: false))
  }

  func testABatchHoldsEveryItem() async throws {
    let service = try SwiftLorvexCoreService.inMemory()
    let first = try await service.createTask(title: "Call Anna", notes: "")
    let second = try await service.createTask(title: "Buy milk", notes: "")
    _ = try await assist("batch_complete_tasks") {
      try await service.batchCompleteTasks(ids: [first.id, second.id])
    }
    let entry = try await newest(service)
    XCTAssertEqual(entry.action, .completed)
    XCTAssertEqual(Set(entry.items.compactMap(\.name)), ["Call Anna", "Buy milk"])
  }

  func testAFinishedTaskCanBeReopenedUntilItIs() async throws {
    let service = try SwiftLorvexCoreService.inMemory()
    let first = try await service.createTask(title: "Call Anna", notes: "")
    let second = try await service.createTask(title: "Buy milk", notes: "")
    _ = try await assist("batch_complete_tasks") {
      try await service.batchCompleteTasks(ids: [first.id, second.id])
    }
    var entry = try await newest(service)
    XCTAssertEqual(entry.items.map(entry.canReopen), [true, true])
    XCTAssertEqual(entry.items.map(entry.wasReopened), [false, false])

    _ = try await service.reopenTask(id: first.id)
    entry = try await newest(service)
    XCTAssertEqual(entry.items.filter(entry.canReopen).map(\.id), [second.id])
    XCTAssertEqual(entry.items.filter(entry.wasReopened).map(\.id), [first.id])

    // In the Trash it comes back first, and once it is deleted there is nothing to reopen.
    _ = try await service.archiveTask(id: second.id)
    entry = try await newest(service)
    XCTAssertFalse(entry.items.contains(where: entry.canReopen))
    XCTAssertEqual(entry.items.filter(entry.wasReopened).map(\.id), [first.id])
    _ = try await service.permanentlyDeleteTask(id: first.id)
    entry = try await newest(service)
    XCTAssertFalse(entry.items.contains(where: entry.wasReopened))
  }

  func testATaskFinishedAnewSinceIsNotReadFromTheEarlierWrite() async throws {
    let service = try SwiftLorvexCoreService.inMemory()
    let task = try await service.createTask(title: "Call Anna", notes: "")
    _ = try await assist("complete_task") { try await service.completeTask(id: task.id) }
    let entry = try await newest(service)
    let finishIDs = entry.items.compactMap(\.finishID)
    var before = try await service.tasksBeforeAssistantFinished(finishIDs)
    XCTAssertEqual(before.map(\.id), [task.id])
    XCTAssertEqual(before.map(\.status), [.open])

    _ = try await service.reopenTask(id: task.id)
    before = try await service.tasksBeforeAssistantFinished(finishIDs)
    XCTAssertTrue(before.isEmpty, "it is open")
    try await Task.sleep(for: .milliseconds(5))
    _ = try await service.completeTask(id: task.id)
    before = try await service.tasksBeforeAssistantFinished(finishIDs)
    XCTAssertTrue(before.isEmpty, "the person finished it this time")
  }

  func testOnlyAWriteThatFinishedATaskOffersToReopenIt() async throws {
    let service = try SwiftLorvexCoreService.inMemory()
    let task = try await assist("create_task") { try await service.createTask(title: "Book the room", notes: "") }
    _ = try await assist("cancel_task") { try await service.cancelTask(id: task.id) }
    let entries = try await service.loadAssistantActivity(limit: 2).entries
    XCTAssertEqual(entries.map(\.action), [.cancelled, .created])
    XCTAssertEqual(entries.map { $0.canReopen($0.items[0]) }, [true, false])
  }

  func testADeletedItemKeepsItsName() async throws {
    let service = try SwiftLorvexCoreService.inMemory()
    let list = try await service.createList(name: "Garden", description: nil)
    _ = try await assist("delete_list") { try await service.deleteList(id: list.id) }
    var entry = try await newest(service)
    XCTAssertEqual(entry.subject, .list)
    XCTAssertEqual(entry.action, .deleted)
    XCTAssertEqual(entry.items.map(\.name), ["Garden"])
    XCTAssertNil(entry.route(to: entry.items[0]))
    XCTAssertFalse(entry.isRecoverable(entry.items[0]), "a list is deleted only when it is empty")

    let habit = try await service.createHabit(name: "Stretch", cue: nil, targetCount: 1)
    _ = try await assist("delete_habit") { try await service.deleteHabit(id: habit.id) }
    entry = try await newest(service)
    XCTAssertEqual(entry.subject, .habit)
    XCTAssertEqual(entry.items.map(\.name), ["Stretch"])
    XCTAssertTrue(entry.isRecoverable(entry.items[0]))

    _ = try await service.upsertMemory(key: "routines", content: "Runs before breakfast.")
    _ = try await assist("delete_memory") { try await service.deleteMemory(key: "routines") }
    entry = try await newest(service)
    XCTAssertEqual(entry.subject, .memory)
    XCTAssertTrue(entry.isRecoverable(entry.items[0]))
    _ = try await service.upsertMemory(key: "routines", content: "Runs after work.")
    let deletion = try await service.loadAssistantActivity(limit: 1).entries.first
    XCTAssertEqual(deletion?.items.first?.isGone, false, "a memory with that title is there again")
  }

  func testAnArchivedTaskSaysSoUntilItIsRestored() async throws {
    let service = try SwiftLorvexCoreService.inMemory()
    let task = try await service.createTask(title: "Old idea", notes: "")
    _ = try await assist("update_task") {
      try await service.updateTask(.init(id: task.id, title: "Older idea"))
    }
    _ = try await assist("archive_task") { try await service.archiveTask(id: task.id) }
    let entries = try await service.loadAssistantActivity(limit: 2).entries
    XCTAssertEqual(entries.map(\.action), [.archived, .changed])
    for entry in entries {
      XCTAssertEqual(entry.items.map(\.name), ["Older idea"])
      XCTAssertEqual(entry.items.map(\.isArchived), [true])
      XCTAssertNil(entry.route(to: entry.items[0]), "no page shows it")
    }

    _ = try await service.unarchiveTask(id: task.id)
    let entry = try await newest(service)
    XCTAssertEqual(entry.action, .archived)
    XCTAssertEqual(entry.route(to: entry.items[0]), .task(task.id))
  }

  func testTheTimesOfADayOpenThatDay() async throws {
    let service = try SwiftLorvexCoreService.inMemory()
    let day = try await service.getSessionContext().date
    let task = try await service.createTask(title: "Write the report", notes: "")
    _ = try await assist("save_daily_schedule") {
      try await service.saveDayTimes(date: day, times: [LorvexTaskTime(taskID: task.id, time: 540..<600)])
    }
    let entries = try await service.loadAssistantActivity(limit: 5).entries
    let entry = try XCTUnwrap(entries.first { $0.subject == .schedule })
    XCTAssertEqual(entry.items, [.init(id: day, name: day)], "the day, not the tasks that got a time")
    XCTAssertEqual(entry.route(to: entry.items[0]), .calendarDay(day))
  }

  func testOnlyTheBriefingOfTodayOpens() async throws {
    let service = try SwiftLorvexCoreService.inMemory()
    let day = try await service.getSessionContext().date
    _ = try await assist("set_daily_briefing") {
      try await service.setDailyBriefingForMcp(date: day, briefing: "The report first.")
    }
    let entry = try await newest(service)
    XCTAssertEqual(entry.subject, .briefing)
    XCTAssertEqual(entry.route(to: entry.items[0], today: day), .destination(.today))
    XCTAssertNil(entry.route(to: entry.items[0], today: "2000-01-01"), "Today shows no other day's briefing")
  }

  func testAnItemDeletedLaterCannotBeOpened() async throws {
    let service = try SwiftLorvexCoreService.inMemory()
    let task = try await service.createTask(title: "Old idea", notes: "")
    _ = try await assist("update_task") {
      try await service.updateTask(.init(id: task.id, title: "Older idea"))
    }
    _ = try await service.archiveTask(id: task.id)
    try await service.deleteTask(id: task.id)
    let entry = try await newest(service)
    XCTAssertEqual(entry.action, .changed)
    XCTAssertEqual(entry.items, [.init(id: task.id, name: "Older idea", isGone: true)])
    XCTAssertNil(entry.route(to: entry.items[0]))
    XCTAssertNil(entry.items[0].changeID, "there is nothing left to compare or put back")
    XCTAssertFalse(entry.isRecoverable(entry.items[0]), "the person deleted it")
  }

  func testAHabitWithoutItsReminderIsStillThere() async throws {
    let service = try SwiftLorvexCoreService.inMemory()
    let habit = try await service.createHabit(name: "Stretch", cue: nil, targetCount: 1)
    let policy = try await assist("upsert_habit_reminder_policy") {
      try await service.upsertHabitReminderPolicy(
        id: habit.id,
        policy: HabitReminderPolicy(
          id: "", habitID: habit.id, habitName: habit.name, reminderTime: "07:30", enabled: true,
          createdAt: "", updatedAt: ""))
    }
    _ = try await assist("delete_habit_reminder_policy") {
      try await service.deleteHabitReminderPolicy(policyID: policy.id)
    }
    let entries = try await service.loadAssistantActivity(limit: 2).entries
    XCTAssertEqual(entries.map(\.action), [.changed, .changed])
    for entry in entries {
      XCTAssertEqual(entry.items, [.init(id: habit.id, name: "Stretch")])
      XCTAssertEqual(entry.route(to: entry.items[0]), .habit(habit.id))
    }
  }

  func testAChangedSeriesIsOneChange() async throws {
    let service = try SwiftLorvexCoreService.inMemory()
    let series = try await service.createCalendarEvent(
      title: "Standup", startDate: "2027-01-04", endDate: nil, startTime: "09:00", endTime: "09:15",
      allDay: false, location: nil, notes: nil, recurrence: TaskRecurrenceRule(freq: .weekly),
      timezone: nil, url: nil, color: nil, eventType: nil, personName: nil, attendees: nil)
    _ = try await service.editScopedCalendarEvent(
      eventID: series.eventID, occurrenceDate: "2027-01-11", scope: "this_only",
      updates: .init(startTime: "10:00", endTime: "10:15"))
    _ = try await assist("edit_scoped_calendar_event") {
      try await service.editScopedCalendarEvent(
        eventID: series.eventID, occurrenceDate: "2027-01-04", scope: "all_in_series",
        updates: .init(title: "Daily standup"))
    }
    let entries = try await service.loadAssistantActivity(limit: 10).entries
    XCTAssertEqual(entries.map(\.action), [.changed])
    XCTAssertEqual(entries.first?.items.map(\.name), ["Daily standup"])
  }

  func testLeavesOutWhatARestoredFileWrote() async throws {
    let service = try SwiftLorvexCoreService.inMemory()
    try await SwiftLorvexCoreService.$currentInitiator.withValue(
      SwiftLorvexCoreService.ChangelogInitiator.importAttribution
    ) { _ = try await service.createList(name: "Garden", description: nil) }
    let page = try await service.loadAssistantActivity(limit: 10)
    XCTAssertEqual(page.entries, [])
  }

  func testEveryEarlierEntryCanBeReached() async throws {
    let service = try SwiftLorvexCoreService.inMemory()
    let task = try await service.createTask(title: "Count", notes: "")
    try service.withWrite { db, _, deviceId in
      for _ in 0..<1_005 {
        try service.writeChangelogRow(
          db, .init(operation: "start", entityType: "task", entityId: task.id, summary: "", initiatedBy: "assistant"),
          deviceId: deviceId)
      }
    }
    let page = try await service.loadAssistantActivity(limit: 1_010)
    XCTAssertEqual(page.entries.count, 1_005)
    XCTAssertFalse(page.hasEarlier)
  }

  func testAMemoryGoesByItsKey() async throws {
    let service = try SwiftLorvexCoreService.inMemory()
    _ = try await assist("write_memory") {
      try await service.upsertMemory(key: "user_profile", content: "Works from home on Fridays.")
    }
    let entry = try await newest(service)
    XCTAssertEqual(entry.subject, .memory)
    XCTAssertEqual(entry.action, .changed)
    XCTAssertEqual(entry.items.map(\.name), ["user_profile"])
    XCTAssertEqual(entry.route(to: entry.items[0]), .destination(.memory))
  }

  func testOperationsReadAsWhatAPersonWouldCallThem() {
    typealias Action = AssistantActivity.Action
    XCTAssertEqual(Action(operation: "upsert", subject: .event, tool: "create_calendar_event"), .created)
    XCTAssertEqual(Action(operation: "upsert", subject: .task, tool: "link_task_to_event"), .changed)
    XCTAssertEqual(Action(operation: "delete", subject: .task, tool: "unlink_task_from_event"), .changed)
    XCTAssertEqual(Action(operation: "update", subject: .list, tool: "archive_list"), .archived)
    XCTAssertEqual(Action(operation: "complete", subject: .habit, tool: "complete_habit"), .checkedIn)
    XCTAssertEqual(Action(operation: "batch_defer", subject: .task, tool: "batch_defer_tasks"), .rescheduled)
    XCTAssertEqual(Action(operation: "a_later_operation", subject: .task, tool: nil), .changed)
  }
}
