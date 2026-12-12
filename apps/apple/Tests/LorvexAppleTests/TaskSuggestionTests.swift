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
    async let a = app.resolveTaskSuggestion(id: card.id, addToToday: true)
    async let b = another.resolveTaskSuggestion(id: card.id, addToToday: true)
    let results = try await [a, b]
    #expect(results.compactMap { $0 }.count == 1)
    let after = try await app.loadToday()
    #expect(after.tasks.filter { $0.title == "Return the projector" }.count == 1)
    #expect(after.suggestions.isEmpty)
    #expect(!ToolRegistry.listTools().contains { $0.name == "accept_task_suggestion" })
  }

  @Test func dismissalSurvivesRestartAndDailyLimitIncludesDismissals() async throws {
    let fixture = mcpOnDiskRegistry()
    defer { fixture.cleanup() }
    let app = SwiftLorvexCoreService(databasePath: fixture.dbPath, writeInitiatorDefault: "user")
    _ = try await mcpRegistryCall(fixture.registry, tool: "propose_task", arguments: args)
    let first = try await app.loadToday()
    let card = try #require(first.suggestions.first)
    let result = try await app.resolveTaskSuggestion(id: card.id, addToToday: false)
    #expect(result == nil)
    let reopened = SwiftLorvexCoreService(databasePath: fixture.dbPath, writeInitiatorDefault: "user")
    let stale = try await reopened.resolveTaskSuggestion(id: card.id, addToToday: true)
    #expect(stale == nil)
    let snapshot = try await reopened.loadToday()
    #expect(snapshot.suggestions.isEmpty && snapshot.tasks.isEmpty)
    for (index, pair) in [
      ("New phrasing", "loan-a"), ("return the projector", "loan-b"),
      ("Call the shop", "call"), ("Buy batteries", "buy"), ("Extra", "overflow"),
    ].enumerated() {
      let offered = try await reopened.proposeTaskForMcp(title: pair.0, reason: "Due soon", reference: pair.1)
      #expect(offered == (index == 2 || index == 3))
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
    let duplicate = try await app.resolveTaskSuggestion(id: card.id, addToToday: true)
    #expect(duplicate == nil)
    let final = try await app.loadToday()
    #expect(final.suggestions.isEmpty && final.tasks.isEmpty)
    let repeatOffer = try await app.proposeTaskForMcp(title: "Buy film", reason: "For the shoot", reference: "film")
    #expect(repeatOffer)
  }
}
