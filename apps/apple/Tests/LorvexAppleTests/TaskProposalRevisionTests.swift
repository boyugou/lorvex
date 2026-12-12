import LorvexCore
import MCP
import Testing

@testable import LorvexMCPHost

struct TaskProposalRevisionTests {
  private let offer: [String: Value] = [
    "title": "Prepare handouts", "reference": "seminar", "reason": "Wednesday meeting",
    "due_date": "2038-01-06", "recurrence": .object(["freq": "WEEKLY", "byday": .array(["WE"])]),
    "reminders": .array(["2038-01-06T09:00:00Z"]), "checklist": .array(["Print copies"]),
    "idempotency_key": "first-seminar",
  ]

  @Test func replaceRotatesReceiptAndRejectsEveryOldDecision() async throws {
    let fixture = mcpOnDiskRegistry()
    defer { fixture.cleanup() }
    let app = SwiftLorvexCoreService(databasePath: fixture.dbPath, writeInitiatorDefault: "user")
    func propose(_ args: [String: Value]) async throws -> Value {
      let result = try await mcpRegistryCall(fixture.registry, tool: "propose_task", arguments: args)
      #expect(result.isError != true)
      return try #require(result.structuredContent)
    }
    let initial = try await propose(offer)
    let token = try #require(initial.objectValue?["revision_token"])
    #expect(try await propose(offer) == initial)
    let original = try await app.loadToday()
    let old = try #require(original.suggestions.first)
    #expect(token.stringValue != old.id)
    let replacement: [String: Value] = [
      "title": "Send slides", "reference": "seminar", "reason": "Online meeting",
      "planned_date": "2038-01-08", "replaces_token": token, "idempotency_key": "second-seminar",
    ]
    let next = try await propose(replacement)
    let latest = try #require(next.objectValue?["revision_token"])
    #expect(token != latest)
    #expect(try await propose(replacement) == next)
    var late = replacement
    late.removeValue(forKey: "idempotency_key")
    let skipped = try await propose(late)
    #expect(skipped.objectValue?["offered"] == .bool(false))
    #expect(skipped.objectValue?["revision_token"] == nil)
    let originalDraft = try #require(old.proposal)
    for decision in [TaskSuggestionDecision.accept, .edited(originalDraft), .dismiss] {
      let outcome = try await app.resolveTaskSuggestion(id: old.id, decision: decision)
      #expect(outcome == nil)
    }
    let refreshed = try await app.loadToday()
    #expect(refreshed.suggestions.count == 1 && refreshed.tasks.isEmpty)
    let card = try #require(refreshed.suggestions.first)
    #expect(card.id != old.id && card.revisedOn != nil)
    #expect(card.title == "Send slides" && card.reason == "Online meeting")
    let revised = try #require(card.proposal)
    #expect(revised.draft.recurrence == nil && revised.draft.dueDate == nil)
    #expect(revised.checklist.isEmpty && revised.reminders.isEmpty)
    #expect(refreshed.localChangeSequence > original.localChangeSequence)
    let saved = try await app.resolveTaskSuggestion(id: card.id, decision: .accept)
    #expect(saved?.title == "Send slides")
    #expect(saved?.plannedDate == LorvexDateFormatters.utcMidnight(ofDayKey: "2038-01-08"))
    #expect(saved?.reminders.isEmpty == true && saved?.recurrence == nil)
    let withdrawal = try await mcpRegistryCall(
      fixture.registry, tool: "withdraw_task_proposal", arguments: ["reference": "seminar", "revision_token": latest])
    #expect(withdrawal.structuredContent?.objectValue?["withdrawn"] == .bool(false))
    let taskID = try #require(saved?.id)
    let intact = try await app.loadTask(id: taskID)
    #expect(intact.title == "Send slides")
  }

  @Test func withdrawalNeedsTheMatchingPairAndSurvivesRestart() async throws {
    let fixture = mcpOnDiskRegistry()
    defer { fixture.cleanup() }
    let app = SwiftLorvexCoreService(databasePath: fixture.dbPath, writeInitiatorDefault: "user")
    let response = try await mcpRegistryCall(fixture.registry, tool: "propose_task", arguments: offer)
    let receipt = try #require(response.structuredContent?.objectValue?["revision_token"])
    let first = try await app.loadToday()
    let card = try #require(first.suggestions.first)
    func withdraw(_ reference: Value, _ token: Value) async throws -> Bool? {
      let result = try await mcpRegistryCall(
        fixture.registry, tool: "withdraw_task_proposal",
        arguments: ["reference": reference, "revision_token": token])
      return result.structuredContent?.objectValue?["withdrawn"]?.boolValue
    }
    #expect(try await withdraw("seminar", .string(card.id)) == false)
    #expect(try await withdraw("other", receipt) == false)
    #expect(try await withdraw("seminar", receipt) == true)
    #expect(try await withdraw("seminar", receipt) == false)
    let reopened = SwiftLorvexCoreService(databasePath: fixture.dbPath, writeInitiatorDefault: "user")
    let pending = try await reopened.loadToday()
    #expect(pending.suggestions.isEmpty && pending.localChangeSequence > first.localChangeSequence)
    let draft = try #require(card.proposal)
    let stale = try await reopened.resolveTaskSuggestion(id: card.id, decision: .edited(draft))
    #expect(stale == nil)
    for key in [nil, receipt.stringValue] {
      let retry = try await reopened.proposeTaskForMcp(
        draft: .init(title: "Different words"), reason: "Online meeting", reference: "seminar", replacing: key)
      #expect(retry == nil)
    }
  }

  @Test func dismissalAndManualCaptureBeatBackgroundRevision() async throws {
    let app = try SwiftLorvexCoreService.inMemory()
    for dismissed in [false, true] {
      let reference = dismissed ? "a" : "b"
      let title = "Book room " + reference
      let initial = try await app.proposeTaskForMcp(draft: .init(title: title), reason: "Meeting", reference: reference)
      let token = try #require(initial)
      let snapshot = try await app.loadToday()
      let card = try #require(snapshot.suggestions.first)
      if dismissed {
        _ = try await app.resolveTaskSuggestion(id: card.id, decision: .dismiss)
      } else {
        _ = try await app.createTask(title: title, notes: "")
      }
      let updated = try await app.proposeTaskForMcp(
        draft: .init(title: "Move meeting"), reason: "New venue", reference: reference, replacing: token)
      #expect(updated == nil)
      let after = try await app.loadToday()
      #expect(after.suggestions.isEmpty)
      let late = try await app.resolveTaskSuggestion(id: card.id, decision: .accept)
      #expect(late == nil)
    }
  }

  @Test func invalidRevisionsDoNotCreateOrRetireADraft() async throws {
    let fixture = mcpOnDiskRegistry()
    defer { fixture.cleanup() }
    let app = SwiftLorvexCoreService(databasePath: fixture.dbPath, writeInitiatorDefault: "user")
    for value in [Value.null, .int(2), .string("")] {
      var input = offer
      input.removeValue(forKey: "idempotency_key")
      input["replaces_token"] = value
      let bad = try await mcpRegistryCall(fixture.registry, tool: "propose_task", arguments: input)
      #expect(bad.isError == true)
    }
    let response = try await mcpRegistryCall(fixture.registry, tool: "propose_task", arguments: offer)
    let receipt = try #require(response.structuredContent?.objectValue?["revision_token"])
    var broken = offer
    broken.removeValue(forKey: "idempotency_key")
    broken["replaces_token"] = receipt
    broken["due_date"] = "2038-01-07"
    let invalid = try await mcpRegistryCall(fixture.registry, tool: "propose_task", arguments: broken)
    #expect(invalid.isError == true)
    let after = try await app.loadToday()
    #expect(after.suggestions.count == 1 && after.suggestions.first?.revisedOn == nil)
  }
}
