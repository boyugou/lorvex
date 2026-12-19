import LorvexCore
import MCP
import Testing

@testable import LorvexMCPHost

struct TaskSuggestionTests {
  private let args: [String: Value] = [
    "title": "Return   the projector", "reason": "The loan ends today.", "reference": "loan-a",
  ]

  @Test func userOwnsAcceptanceAcrossConnections() async throws {
    let fixture = mcpOnDiskRegistry()
    defer { fixture.cleanup() }
    let app = SwiftLorvexCoreService(databasePath: fixture.dbPath, writeInitiatorDefault: "user")
    let before = try await app.loadToday()
    var keyed = args
    keyed["idempotency_key"] = "projector-offer"
    let first = try await mcpRegistryCall(fixture.registry, tool: "propose_task", arguments: keyed)
    #expect(first.structuredContent?.objectValue?["offered"]?.boolValue == true)
    _ = try await mcpRegistryCall(fixture.registry, tool: "propose_task", arguments: keyed)
    let snapshot = try await app.loadToday()
    #expect(snapshot.tasks == before.tasks)
    #expect(snapshot.summary == before.summary)
    #expect(snapshot.localChangeSequence > before.localChangeSequence)
    #expect(snapshot.suggestions.count == 1)
    let card = try #require(snapshot.suggestions.first)
    #expect(card.reason == "The loan ends today.")
    let log = try await mcpRegistryCall(
      fixture.registry, tool: "get_ai_changelog", arguments: ["entity_id": .string(card.id)])
    #expect(log.structuredContent?.objectValue?["entries"]?.arrayValue?.count == 1)
    let another = SwiftLorvexCoreService(databasePath: fixture.dbPath, writeInitiatorDefault: "user")
    async let a = app.resolveTaskSuggestion(id: card.id, decision: .accept)
    async let b = another.resolveTaskSuggestion(id: card.id, decision: .accept)
    let results = try await [a, b]
    #expect(results.compactMap { $0 }.count == 1)
    let after = try await app.loadToday()
    #expect(after.tasks.isEmpty)
    let saved = try #require(results.compactMap { $0 }.first)
    #expect(saved.title == "Return the projector" && saved.plannedDate == nil && saved.dueDate == nil)
    #expect(after.suggestions.isEmpty)
    #expect(!ToolRegistry.listTools().contains { $0.name == "accept_task_suggestion" })
  }

  @Test func dismissalSurvivesRestartAndSuppressesRewording() async throws {
    let fixture = mcpOnDiskRegistry()
    defer { fixture.cleanup() }
    let app = SwiftLorvexCoreService(databasePath: fixture.dbPath, writeInitiatorDefault: "user")
    _ = try await mcpRegistryCall(fixture.registry, tool: "propose_task", arguments: args)
    let first = try await app.loadToday()
    let card = try #require(first.suggestions.first)
    let result = try await app.resolveTaskSuggestion(id: card.id, decision: .dismiss)
    #expect(result == nil)
    let reopened = SwiftLorvexCoreService(databasePath: fixture.dbPath, writeInitiatorDefault: "user")
    let stale = try await reopened.resolveTaskSuggestion(id: card.id, decision: .accept)
    #expect(stale == nil)
    let snapshot = try await reopened.loadToday()
    #expect(snapshot.suggestions.isEmpty && snapshot.tasks.isEmpty)
    for (index, pair) in [
      ("New phrasing", "loan-a"), ("return the projector", "loan-b"),
      ("Call the shop", "call"), ("Buy batteries", "buy"), ("Extra", "overflow"),
    ].enumerated() {
      let offered = try await reopened.proposeTaskForMcp(
        draft: TaskCreateDraft(title: pair.0), reason: "Due soon", reference: pair.1)
      #expect((offered != nil) == (index >= 2))
    }
  }

  @Test func manualCaptureWinsAndInvalidInputNeverMakesACard() async throws {
    let fixture = mcpOnDiskRegistry()
    defer { fixture.cleanup() }
    let app = SwiftLorvexCoreService(databasePath: fixture.dbPath, writeInitiatorDefault: "user")
    for invalid in ["  ", String(repeating: "a", count: 101), "test\u{202E}"] {
      var input = args
      input["title"] = .string(invalid)
      let result = try await mcpRegistryCall(fixture.registry, tool: "propose_task", arguments: input)
      #expect(result.isError == true)
    }
    _ = try await mcpRegistryCall(fixture.registry, tool: "propose_task", arguments: args)
    let pending = try await app.loadToday()
    let card = try #require(pending.suggestions.first)
    let manual = try await app.createTask(title: card.title, notes: "")
    let refreshed = try await app.loadToday()
    #expect(refreshed.suggestions.isEmpty)
    let finished = try await app.completeTask(id: manual.id)
    #expect(finished.suggestions.isEmpty)
    let duplicate = try await app.resolveTaskSuggestion(id: card.id, decision: .accept)
    #expect(duplicate == nil)
    let final = try await app.loadToday()
    #expect(final.suggestions.isEmpty && final.tasks.isEmpty)
    let repeatOffer = try await app.proposeTaskForMcp(
      draft: TaskCreateDraft(title: "Buy film"), reason: "For the shoot", reference: "film")
    #expect(repeatOffer != nil)
  }

  @Test func wednesdaySeriesIsRealOnlyAfterReview() async throws {
    let fixture = mcpOnDiskRegistry()
    defer { fixture.cleanup() }
    let app = SwiftLorvexCoreService(databasePath: fixture.dbPath, writeInitiatorDefault: "user")
    let list = try await app.createList(name: "Workshop", description: nil)
    let input: [String: Value] = [
      "reference": "weekly", "reason": "The team reviews changes every Wednesday.",
      "title": "Prepare demo", "list_id": .string(list.id), "priority": 1,
      "planned_date": "2038-01-06", "planned_start_time": "10:00", "planned_end_time": "10:30",
      "estimated_minutes": 30, "available_from": "2038-01-05", "notes": "Use sample data.",
      "recurrence": .object(["freq": "WEEKLY", "byday": .array(["WE"])]),
      "checklist": .array(["Gather examples", "Rehearse"]), "tags": .array(["demo"]),
      "reminders": .array(["2038-01-06T09:50:00Z"]),
    ]
    let result = try await mcpRegistryCall(fixture.registry, tool: "propose_task", arguments: input)
    #expect(result.structuredContent?.objectValue?["offered"]?.boolValue == true)
    let snapshot = try await app.loadToday()
    let card = try #require(snapshot.suggestions.first)
    #expect(card.proposal?.draft.listID == list.id)
    #expect(card.proposal?.draft.recurrence?.byDay == ["WE"])
    let before = try await app.loadOverviewTaskList()
    #expect(before.tasks.isEmpty && before.todayTasks.isEmpty)
    let created = try await app.resolveTaskSuggestion(id: card.id, decision: .accept)
    let task = try #require(created)
    #expect(task.plannedTime == 600..<630 && task.estimatedMinutes == 30)
    #expect(task.priority == .p1 && task.listID == list.id && task.tags == ["demo"])
    #expect(task.notes == "Use sample data." && task.rawInput == nil)
    #expect(task.reminders.count == 1)
    #expect(task.checklistItems.map(\.text) == ["Gather examples", "Rehearse"])
    #expect(task.dueDate == LorvexDateFormatters.utcMidnight(ofDayKey: "2038-01-06"))
    #expect(task.availableFrom == LorvexDateFormatters.utcMidnight(ofDayKey: "2038-01-05"))
    _ = try await app.completeTask(id: task.id)
    let all = try await app.loadTasksForDataExport()
    let next = try #require(all.first { $0.id != task.id })
    let saved = try await app.loadTask(id: next.id)
    #expect(saved.dueDate == LorvexDateFormatters.utcMidnight(ofDayKey: "2038-01-13"))
    #expect(saved.checklistItems.count == 2)
  }

  @Test func rejectAmbiguityAndKeepDraftAfterFailedAcceptance() async throws {
    let fixture = mcpOnDiskRegistry()
    defer { fixture.cleanup() }
    let app = SwiftLorvexCoreService(databasePath: fixture.dbPath, writeInitiatorDefault: "user")
    var input = args
    input["recurrence"] = .object(["freq": "WEEKLY", "byday": .array(["WE"])])
    for day in [nil, "2038-01-07"] {
      input["due_date"] = day.map(Value.string)
      let rejected = try await mcpRegistryCall(fixture.registry, tool: "propose_task", arguments: input)
      #expect(rejected.isError == true)
    }
    let other = try await app.createTask(title: "Collect key", notes: "")
    input["due_date"] = "2038-01-06"
    input["depends_on"] = .array([.string(other.id)])
    _ = try await mcpRegistryCall(fixture.registry, tool: "propose_task", arguments: input)
    let snapshot = try await app.loadToday()
    let card = try #require(snapshot.suggestions.first)
    #expect(card.dependencyTitles == [other.title])
    _ = try await app.archiveTask(id: other.id)
    try await app.deleteTask(id: other.id)
    await #expect(throws: (any Error).self) {
      _ = try await app.resolveTaskSuggestion(id: card.id, decision: .accept)
    }
    let remaining = try await app.loadToday()
    #expect(remaining.suggestions.first?.id == card.id)
    var edit = try #require(card.proposal)
    edit.draft.dependsOn = []
    edit.draft.recurrence = nil
    edit.draft.title = "Check the loan"
    let created = try await app.resolveTaskSuggestion(id: card.id, decision: .edited(edit))
    #expect(created?.title == "Check the loan" && created?.recurrence == nil)
  }
}
