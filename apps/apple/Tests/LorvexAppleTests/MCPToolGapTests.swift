import Foundation
import GRDB
import MCP
import Testing

@testable import LorvexCore

@testable import LorvexMCPHost

/// Calls that used to report success without doing what they said, or to do
/// more than they said.
@Suite("MCP calls say what happened")
struct MCPToolGapTests {
  @Test("A refused create gives its idempotency key back")
  func refusedCreateKeepsTheKeyUsable() async throws {
    let registry = try mcpInMemoryRegistry()
    let listID = "019c0000-0000-7000-8000-000000000001"
    let create: [String: Value] = [
      "title": .string("Pack"), "list_id": .string(listID), "idempotency_key": .string("pack-1"),
    ]
    let refused = try await planningCall(registry, tool: "create_task", arguments: create)
    #expect(refused.isError == true)
    _ = try await planningCall(
      registry, tool: "create_list", arguments: ["name": .string("Trip"), "original_id": .string(listID)])
    let retried = try await planningCall(registry, tool: "create_task", arguments: create)
    #expect(retried.isError != true)
    #expect(retried.structuredContent?.objectValue?["list_id"]?.stringValue == listID)

    let event: [String: Value] = [
      "title": .string("Trip"), "start_date": .string("2026-06-02"), "end_date": .string("2026-06-01"),
      "all_day": .bool(true), "idempotency_key": .string("trip-1"),
    ]
    let first = try await planningCall(registry, tool: "create_calendar_event", arguments: event)
    let second = try await planningCall(registry, tool: "create_calendar_event", arguments: event)
    #expect(first.isError == true)
    #expect(mcpTextContent(first) == mcpTextContent(second))
  }

  @Test("A scoped event edit without a field is refused and keeps the changed occurrences")
  func scopedEditNeedsAField() async throws {
    let (registry, service) = try mcpInMemoryRegistryWithService()
    let created = try await planningCall(
      registry, tool: "create_calendar_event",
      arguments: [
        "title": .string("Standup"), "start_date": .string("2026-06-01"), "all_day": .bool(true),
        "recurrence": .object(["freq": .string("DAILY")]),
      ])
    let id = try #require(created.structuredContent?.objectValue?["id"]?.stringValue)
    func edit(_ day: String, _ scope: String, _ title: String?) async throws -> CallTool.Result {
      var arguments: [String: Value] = [
        "event_id": .string(id), "occurrence_date": .string(day), "scope": .string(scope),
      ]
      arguments["title"] = title.map(Value.string)
      return try await planningCall(registry, tool: "edit_scoped_calendar_event", arguments: arguments)
    }
    #expect(try await edit("2026-06-03", "this_only", "Retro").isError != true)
    #expect(try await edit("2026-06-01", "all_in_series", nil).isError == true)
    let day = try await service.loadCalendarTimeline(from: "2026-06-03", to: "2026-06-03")
    #expect(day.events.map(\.title) == ["Retro"])
  }

  @Test("A finished task is not reported as deferred")
  func deferringAFinishedTask() async throws {
    let (registry, service) = try mcpInMemoryRegistryWithService()
    let task = try await service.createTask(title: "Done", notes: "")
    _ = try await service.completeTask(id: task.id)
    let result = try await planningCall(
      registry, tool: "defer_task", arguments: ["id": .string(task.id), "until_date": .string("2099-01-01")])
    #expect(result.isError == true)
    #expect(try await service.loadTask(id: task.id).plannedDate == nil)
  }

  @Test("Timestamps with an offset are compared as instants, and unreadable ones are refused")
  func timestampOffsets() async throws {
    let registry = try mcpInMemoryRegistry()
    _ = try await planningCall(registry, tool: "create_task", arguments: ["title": .string("Logged")])
    let formatter = ISO8601DateFormatter()
    formatter.timeZone = try #require(TimeZone(secondsFromGMT: 14 * 3_600))
    let hourAgo = formatter.string(from: Date().addingTimeInterval(-3_600))
    for (since, expected) in [(hourAgo, 1), ("2099-01-01", 0)] {
      let result = try await planningCall(
        registry, tool: "get_ai_changelog", arguments: ["since": .string(since), "entity_type": .string("task")])
      #expect(result.structuredContent?.objectValue?["entries"]?.arrayValue?.count == expected, "\(since)")
    }
    let refused = try await planningCall(
      registry, tool: "get_due_task_reminders", arguments: ["as_of": .string("yesterday")])
    #expect(refused.isError == true)
  }

  @Test("A day bounds the log at its start where the person is")
  func aDayBoundsTheLogWhereThePersonIs() async throws {
    let (registry, service) = try mcpInMemoryRegistryWithService()
    _ = try await service.setPreference(key: "timezone", value: "Asia/Shanghai")
    _ = try await planningCall(registry, tool: "create_task", arguments: ["title": .string("Early bird")])
    // 7 am on Wednesday in Shanghai is Tuesday evening in UTC.
    try service.write { db in
      try db.execute(sql: "UPDATE ai_changelog SET timestamp = '2026-12-22T23:00:00.000Z'")
    }
    for (since, expected) in [("2026-12-23", 1), ("2026-12-24", 0)] {
      let result = try await planningCall(
        registry, tool: "get_ai_changelog", arguments: ["since": .string(since), "entity_type": .string("task")])
      #expect(result.structuredContent?.objectValue?["entries"]?.arrayValue?.count == expected, "\(since)")
    }
  }

  /// Each of these read a word as a day and answered that there was nothing.
  @Test(
    "A read refuses what is no day and what does not exist",
    arguments: [
      ("get_calendar_timeline", ["from": "2026-12-30", "to": "2026-12-24"], "to"),
      ("get_calendar_timeline", ["from": "tomorrow", "to": "2026-12-24"], "from"),
      ("search_calendar_events", ["query": "team", "from": "tomorrow"], "from"),
      ("get_review_history", ["from": "last week"], "from"),
      ("get_daily_review", ["date": "yesterday"], "date"),
      ("get_daily_schedule", ["date": "tomorrow"], "date"),
      ("get_habits", ["date": "2026-02-30"], "date"),
      ("get_habit_completions", ["habit_id": "h", "to": "today"], "to"),
      ("list_tasks", ["list_id": "Work"], "list"),
      ("get_deferred_tasks", ["list_id": "Work"], "list"),
      ("get_dependency_graph", ["list_id": "Work"], "list"),
      ("get_dependency_graph", ["task_id": "Report"], "task"),
      ("get_linked_events_for_task", ["task_id": "Report"], "task"),
      ("get_linked_tasks_for_event", ["event_id": "Standup"], "event"),
      ("get_habit_completions", ["habit_id": "Walk"], "habit"),
      ("get_habit_reminder_policies", ["habit_id": "Walk"], "habit"),
      ("create_task", ["title": "Report", "due_date": "tomorrow"], "due_date"),
    ] as [(String, [String: Value], String)])
  func readsRefuseWhatIsNotThere(tool: String, arguments: [String: Value], field: String) async throws {
    let result = try await planningCall(try mcpInMemoryRegistry(), tool: tool, arguments: arguments)
    #expect(result.isError == true)
    let error = try #require(result.structuredContent?.objectValue)
    let message = ToolArgumentNormalization.stripFenceTokens(try #require(error["message"]?.stringValue))
    switch error["code"]?.stringValue {
    case "validation":
      #expect(message.hasPrefix(field + " "), "\(message)")
      #expect(!message.contains("\"\""), "\(message)")
    case "not_found": #expect(message.localizedCaseInsensitiveContains(field), "\(message)")
    default: Issue.record("\(error)")
    }
  }

  @Test("A schedule detail without its frequency is refused")
  func habitScheduleDetailNeedsFrequency() async throws {
    let (registry, service) = try mcpInMemoryRegistryWithService()
    let habit = try await service.createHabit(
      name: "Read", cue: nil, icon: nil, color: nil, targetCount: 1,
      cadence: HabitCadenceInput(frequencyType: "daily"), milestoneTarget: nil)
    let result = try await planningCall(
      registry, tool: "update_habit",
      arguments: ["id": .string(habit.id), "weekdays": .array([.int(0), .int(2)])])
    #expect(result.isError == true)
    #expect(mcpTextContent(result).contains("frequency_type"))
  }

  @Test("Null clears a task's tags and prerequisites")
  func nullClearsLists() async throws {
    let (registry, service) = try mcpInMemoryRegistryWithService()
    let first = try await service.createTask(title: "First", notes: "")
    let task = try await service.createTask(title: "Second", notes: "")
    _ = try await service.updateTask(TaskUpdateDraft(id: task.id, tags: ["home"], dependsOn: [first.id]))
    _ = try await planningCall(
      registry, tool: "update_task",
      arguments: ["id": .string(task.id), "tags": .null, "depends_on": .null])
    let updated = try await service.loadTask(id: task.id)
    #expect(updated.tags.isEmpty)
    #expect(updated.dependsOn.isEmpty)
  }

  @Test("A batch reports how many tasks it changed, not how many it was given")
  func batchCounts() async throws {
    let (registry, service) = try mcpInMemoryRegistryWithService()
    let task = try await service.createTask(title: "One", notes: "")
    let completed = try await planningCall(
      registry, tool: "batch_complete_tasks",
      arguments: ["task_ids": .array([.string(task.id), .string("019c0000-0000-7000-8000-000000000009")])])
    #expect(mcpTextContent(completed).contains("Completed 1 task"))
    let created = try await planningCall(
      registry, tool: "batch_create_tasks",
      arguments: ["tasks": .array([.object(["title": .string("Two")]), .object(["title": .string(" ")])])])
    #expect(mcpTextContent(created).contains("Created 1 task"))
  }
}

@Suite("Shortcuts keep what they were not asked to change")
struct ShortcutActionGapTests {
  @Test("Saving a review with only a summary keeps the rest of the day's review")
  func reviewKeepsOtherFields() async throws {
    let core = try SwiftLorvexCoreService.inMemory()
    let today = try await core.getSessionContext().date
    _ = try await core.upsertDailyReviewPreservingLinks(
      date: today, summary: "Morning", mood: 4, energyLevel: 3, wins: "Shipped", blockers: nil,
      learnings: nil)
    let review = try await LorvexSystemIntentRunner.saveDailyReview(
      summary: "Evening", date: today, mood: nil, energyLevel: 5, wins: " ", blockers: "Rain",
      learnings: nil, core: core)
    #expect(review.summary == "Evening")
    #expect(review.mood == 4)
    #expect(review.energyLevel == 5)
    #expect(review.wins == "Shipped")
    #expect(review.blockers == "Rain")
  }

  @Test("Planning a Someday task for today takes it out of Someday")
  func somedayTaskMovesToToday() async throws {
    let core = try SwiftLorvexCoreService.inMemory()
    let task = try await core.createTask(title: "Learn to sail", notes: "")
    _ = try await core.markTaskSomeday(id: task.id)
    let planned = try await LorvexSystemIntentRunner.planTaskForToday(id: task.id, core: core)
    #expect(planned.status == .open)
    #expect(try await core.loadToday().tasks.contains { $0.id == task.id })
  }
}
