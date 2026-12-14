import LorvexCore
import Testing

@testable import LorvexMobile

@MainActor
struct MobileSuggestionTests {
  @Test func revisedWhileOpenCannotBeAcceptedThroughOldButton() async throws {
    let core = try SwiftLorvexCoreService.inMemory()
    let store = MobileStore(core: core)
    let token = try await core.proposeTaskForMcp(draft: .init(title: "Order prints"),
      reason: "Gallery", reference: "prints")
    store.snapshot.today = try await core.loadToday()
    let first = try #require(store.snapshot.today.suggestions.first)
    let receipt: String = try #require(token)
    _ = try await core.proposeTaskForMcp(draft: .init(title: "Order proofs"),
      reason: "Gallery", reference: "prints", replacing: receipt)
    #expect(await store.resolveLocalSuggestion(first.id, decision: .accept) == .stale)
    let current = try #require(store.snapshot.today.suggestions.first)
    #expect(current.reviewID == first.reviewID && current.id != first.id)
    #expect(await store.resolveLocalSuggestion(current.id, decision: .dismiss) == .resolved)
    #expect(store.snapshot.today.suggestions.isEmpty)
    #expect(try await core.loadSearchIndexTasks().isEmpty)
  }

  @Test func aFailedDecisionCarriesItsOwnMessageNotAnotherActionsAlert() async throws {
    let core = try SwiftLorvexCoreService.inMemory()
    let store = MobileStore(core: core)
    _ = try await core.proposeTaskForMcp(draft: .init(title: "Order prints"),
      reason: "Gallery", reference: "prints")
    store.snapshot.today = try await core.loadToday()
    let card = try #require(store.snapshot.today.suggestions.first)
    var blank = try #require(card.proposal)
    blank.draft.title = "  "
    store.errorMessage = "Another action failed."

    let outcome = await store.resolveLocalSuggestion(card.id, decision: .edited(blank))

    guard case .failed(let message) = outcome else {
      Issue.record("Expected the decision to fail, got \(outcome)")
      return
    }
    #expect(message != nil && message != "Another action failed.")
  }

  @Test func editedRecurringDraftPreservesAnchorAndChecklist() async throws {
    let core = try SwiftLorvexCoreService.inMemory()
    let store = MobileStore(core: core)
    let day = LorvexDateFormatters.utcMidnight(ofDayKey: "2038-01-06")
    _ = try await core.proposeTaskForMcp(draft: .init(title: "Plan", dueDate: day,
      recurrence: .init(freq: .weekly, byDay: ["WE"])), checklist: ["Sketch", "Share"],
      reason: "Workshop", reference: "workshop")
    store.snapshot.today = try await core.loadToday()
    let card = try #require(store.snapshot.today.suggestions.first)
    var proposal = try #require(card.proposal)
    proposal.draft.title = "Plan workshop"
    proposal.checklist.removeLast()
    #expect(await store.resolveLocalSuggestion(card.id, decision: .edited(proposal)) == .resolved)
    #expect(await store.resolveLocalSuggestion(card.id, decision: .accept) == .stale)
    let tasks = try await core.loadAgendaTasks(from: "2038-01-06", to: "2038-01-06")
    let saved = try #require(tasks.first)
    #expect(tasks.count == 1 && saved.title == "Plan workshop")
    #expect(saved.dueDate == day && saved.recurrence != nil)
    #expect(try await core.loadTask(id: saved.id).checklistItems.map(\.text) == ["Sketch"])
  }

  @Test func changingDeadlinePreservesThePlan() async throws {
    let core = try SwiftLorvexCoreService.inMemory()
    let store = MobileStore(core: core)
    let day = LorvexDateFormatters.utcMidnight(ofDayKey: "2038-01-06")
    let task = try await core.createTask(.init(title: "Print", plannedDate: day, plannedTime: 480..<500))
    _ = try await core.proposeDeadlineForMcp(taskID: task.id, expected: nil, proposed: "2038-01-08",
      reason: "Workshop", reference: "dates")
    store.snapshot.today = try await core.loadToday()
    let card = try #require(store.snapshot.today.suggestions.first)
    #expect(await store.resolveLocalSuggestion(card.id, decision: .applyDeadline) == .resolved)
    let saved = try await core.loadTask(id: task.id)
    #expect(saved.plannedDate == day && saved.plannedTime == task.plannedTime)
    #expect(saved.dueDate == LorvexDateFormatters.utcMidnight(ofDayKey: "2038-01-08"))
    #expect(try await core.loadSearchIndexTasks().count == 1)
  }

  @Test func lateCollisionRequiresComparison() async throws {
    let core = try SwiftLorvexCoreService.inMemory()
    let store = MobileStore(core: core)
    _ = try await core.proposeTaskForMcp(draft: .init(title: "Get paper", dueDate: LorvexDateFormatters.utcMidnight(ofDayKey: "2038-01-08")),
      reason: "Workshop", reference: "paper")
    store.snapshot.today = try await core.loadToday()
    let card = try #require(store.snapshot.today.suggestions.first)
    _ = try await core.createTask(title: "Get paper", notes: "")
    guard case .compare(let match) = await store.resolveLocalSuggestion(card.id, decision: .accept) else {
      Issue.record("Expected a fresh comparison")
      return
    }
    #expect(store.snapshot.today.suggestions.count == 1)
    #expect(await store.resolveLocalSuggestion(card.id, decision: .addSeparately(nil, confirming: match)) == .resolved)
    #expect(try await core.loadSearchIndexTasks().count == 2)
  }
}
