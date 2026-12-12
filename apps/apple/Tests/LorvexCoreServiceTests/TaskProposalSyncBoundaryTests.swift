import XCTest
@testable import LorvexCore

/// Ordinary task sync is enabled, sharing unconfirmed inferences is not.
/// Use two different stores. Two connections to one store share the local
/// decision transaction and cannot demonstrate the cross-device boundary.
final class TaskProposalSyncBoundaryTests: XCTestCase {
  func testOnlyApprovedWorkTravelsEvenAfterFullBackfill() async throws {
    let source = try SwiftLorvexCoreService.inMemory()
    let peer = try SwiftLorvexCoreService.inMemory()
    let title = "Book a rehearsal studio"
    let reason = "A sample conversation mentioned a rehearsal"
    let reference = "synthetic-rehearsal-reference"
    let receipt = try await source.proposeTaskForMcp(
      draft: TaskCreateDraft(title: title), checklist: ["Check capacity"],
      reason: reason, reference: reference)
    let token = try XCTUnwrap(receipt)
    let before = try await source.loadToday()
    let proposal = try XCTUnwrap(before.suggestions.first)
    XCTAssertTrue(try source.pendingOutbound().isEmpty)

    _ = try source.enqueueFullResyncBackfill()
    let seed = try source.pendingOutbound()
    XCTAssertFalse(seed.isEmpty)
    for item in seed {
      let envelope = item.envelope
      XCTAssertNotEqual(envelope.entityId, "task_suggestions_v1")
      for field in [title, reason, reference, token, proposal.id] {
        XCTAssertFalse(envelope.payload.contains(field))
      }
    }
    let report = try peer.applyInbound(seed.map(\.envelope), undecodable: 0)
    XCTAssertEqual(report.deferred, 0)
    try source.markOutboundSynced(outboxIds: seed.map(\.outboxId))
    let remoteBefore = try await peer.loadToday()
    XCTAssertTrue(remoteBefore.suggestions.isEmpty)

    let result = try await source.resolveTaskSuggestion(id: proposal.id, decision: .accept)
    let saved = try XCTUnwrap(result)
    let changes = try source.pendingOutbound()
    XCTAssertEqual(changes.map(\.envelope.entityType.asString).sorted(), ["task", "task_checklist_item"])
    for item in changes {
      for field in [reason, reference, token, proposal.id] {
        XCTAssertFalse(item.envelope.payload.contains(field))
      }
    }
    let applied = try peer.applyInbound(changes.map(\.envelope), undecodable: 0)
    XCTAssertEqual(applied.deferred, 0)
    let received = try await peer.loadTask(id: saved.id)
    XCTAssertEqual(received.title, title)
    XCTAssertTrue(received.notes.isEmpty)
    XCTAssertEqual(received.checklistItems, saved.checklistItems)
    XCTAssertEqual(received.checklistItems.count, 1)
  }

  func testRevisionWithdrawalAndDismissalStayLocalWithoutSharing() async throws {
    let source = try SwiftLorvexCoreService.inMemory()
    let original = try await source.proposeTaskForMcp(
      draft: TaskCreateDraft(title: "Reserve a room"), reason: "The workshop is in person", reference: "room")
    let revised = try await source.proposeTaskForMcp(
      draft: TaskCreateDraft(title: "Reserve the hall"), reason: "More people signed up", reference: "room",
      replacing: try XCTUnwrap(original))
    let withdrawn = try await source.withdrawTaskProposalForMcp(reference: "room", token: try XCTUnwrap(revised))
    XCTAssertTrue(withdrawn)
    _ = try await source.proposeTaskForMcp(
      draft: TaskCreateDraft(title: "Print the agenda"), reason: "There is a draft", reference: "agenda")
    let snapshot = try await source.loadToday()
    let card = try XCTUnwrap(snapshot.suggestions.first)
    _ = try await source.resolveTaskSuggestion(id: card.id, decision: .dismiss)
    let stale = try await source.resolveTaskSuggestion(id: card.id, decision: .accept)
    XCTAssertNil(stale)
    XCTAssertTrue(try source.pendingOutbound().isEmpty)
  }
}
