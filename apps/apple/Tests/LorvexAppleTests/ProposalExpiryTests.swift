#if DEBUG
  import Foundation
  @testable import LorvexCore
  import LorvexStore
  import Testing
  @testable import LorvexCloudSync

  struct ProposalExpiryTests {
    // Route a real helper draft with an elapsed lifetime. Simulate the
    // original server write at creation without sleeping or changing the OS clock.
    private func elapsed(_ zone: MemoryProposalZone) async throws -> (ProposalPublisher, SourcePublication) {
      let source = try SwiftLorvexCoreService.inMemory()
      _ = try await source.proposeTaskForMcp(
        draft: .init(title: "Collect the prints"),
        reason: "The printer confirmed", reference: "prints")
      let sharing = try source.enableProposalSource(scope: zone.scope)
      let now = Date()
      try source.withStoreCutoverImmediateTransaction { db in
        let card = try #require(TaskSuggestionRepo.pending(db, cutoff: "2000-01-01").first)
        try TaskSuggestionRepo.routeNewOffer(
          db, card: card, sharing: sharing,
          created: now.addingTimeInterval(-600), expires: now.addingTimeInterval(-60))
      }
      let publisher = ProposalPublisher(commit: .init(zone: zone), store: source)
      return (publisher, try #require(publisher.publications().first))
    }

    @Test func offlineExpirySurvivesMaintenanceAndAmbiguousCleanup() async throws {
      let zone = MemoryProposalZone()
      let (mac, item) = try await elapsed(zone)
      let original = try ProposalRecord(publication: item)
      try await zone.saveAtomically(.publish(original), at: original.created)
      try mac.store.markPublished(item)
      let acknowledged = try #require(mac.publications().first)
      await zone.disconnect()
      await #expect(throws: MemoryProposalZone.Fault.self) { try await mac.refresh(acknowledged) }
      let marker = try #require(mac.publications().first)
      #expect(marker.card == nil && marker.published)
      try mac.store.withStoreCutoverImmediateTransaction { db in
        try TaskSuggestionRepo.prune(db, cutoff: "9999-01-01")
      }
      #expect(try mac.publications() == [marker])
      await zone.reconnect()
      await zone.failNext(.disconnectAfterSave)
      await #expect(throws: MemoryProposalZone.Fault.self) { try await mac.refresh(marker) }
      #expect(try mac.publications() == [marker])
      await zone.reconnect()
      let result = try await mac.refresh(marker)
      #expect(result.record.state == .withdrawn)
      #expect(result.record.revision == original.revision)
      #expect(try mac.publications().isEmpty)
      #expect(await zone.attempts.count == 2)
      #expect(await zone.count == 1)
      #expect(try await mac.store.loadSearchIndexTasks().isEmpty)
      let fresh = try await mac.store.proposeTaskForMcp(
        draft: .init(title: "Collect the prints"),
        reason: "A new order is ready", reference: "prints")
      #expect(fresh != nil)
      let replacement = try #require(mac.publications().first)
      #expect(replacement.id != item.id)
    }

    @Test func expiredBeforeFirstPublishFencesDelayedSendWithoutUploadingDraft() async throws {
      let zone = MemoryProposalZone()
      let (mac, item) = try await elapsed(zone)
      let original = try ProposalRecord(publication: item)
      let delayed = try ProposalChange.publish(original)
      let result = try await mac.refresh(item)
      #expect(result.record.state == .withdrawn)
      #expect(try mac.publications().isEmpty)
      await #expect(throws: ProposalCommitError.changed) {
        try await zone.saveAtomically(delayed, at: original.created)
      }
      #expect(try await zone.fetch(original.id)?.record.state == .withdrawn)
    }

    @Test func cleanupImportsAnAlreadyAcceptedTaskInsteadOfOverwritingIt() async throws {
      let zone = MemoryProposalZone()
      let source = try SwiftLorvexCoreService.inMemory()
      _ = try source.enableProposalSource(scope: zone.scope)
      _ = try await source.proposeTaskForMcp(
        draft: .init(title: "Send proof"),
        checklist: ["Check the colors"], reason: "Ready", reference: "proof")
      let mac = ProposalPublisher(commit: .init(zone: zone), store: source)
      let first = try #require(mac.publications().first)
      let offer = try await mac.refresh(first)
      let add = try ProposalChange.decide(.add(), reviewing: offer, in: .inMemory())
      let cleanup = try ProposalChange.decide(.withdraw, reviewing: offer, in: source)
      let accepted = try await mac.commit.send(add)
      try source.withStoreCutoverImmediateTransaction { db in
        try TaskSuggestionRepo.prune(db, cutoff: "9999-01-01", now: first.expires)
      }
      let marker = try #require(mac.publications().first)
      #expect(marker.card == nil)
      #expect(throws: ProposalCommitError.changed) {
        try cleanup.check(current: accepted, now: first.expires)
      }
      #expect(throws: ProposalCommitError.invalidRecord) {
        try ProposalChange(expected: offer, record: cleanup.record, entities: add.entities)
          .check(current: offer, now: first.expires)
      }
      let result = try await mac.refresh(marker)
      #expect(result.record == accepted.record)
      #expect(try mac.publications().isEmpty)
      #expect(try await source.loadSearchIndexTasks().count == 1)
      guard case .added(let id, _) = result.record.state else {
        Issue.record("The peer's approval must survive expiry")
        return
      }
      #expect(try await source.loadTask(id: id).checklistItems.count == 1)
      #expect(try source.pendingOutbound().isEmpty)
    }
  }
#endif
