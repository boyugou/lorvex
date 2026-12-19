#if DEBUG
  import Foundation
  import LorvexCore
  import Testing
  @testable import LorvexCloudSync

  struct ProposalPublisherTests {
    private func propose(
      _ source: SwiftLorvexCoreService, _ title: String = "Print the guide",
      reference: String = "proof", replacing: String? = nil
    ) async throws -> String {
      let token = try await source.proposeTaskForMcp(
        draft: .init(title: title),
        checklist: ["Check colors"], reason: "The printer is ready", reference: reference, replacing: replacing)
      return try #require(token)
    }

    @Test func sourceHandoffSurvivesReopeningWithoutSweepingLocalSuggestions() async throws {
      let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
      try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
      defer { try? FileManager.default.removeItem(at: directory) }
      let path = directory.appendingPathComponent("source.sqlite").path
      let zone = MemoryProposalZone()
      let commit = ProposalCommit(zone: zone)
      let source = SwiftLorvexCoreService(databasePath: path, writeInitiatorDefault: "user")
      let old = try await propose(source, "Private suggestion", reference: "local")
      let grant = try source.enableProposalSource(scope: zone.scope)
      _ = try await propose(source, "Updated private suggestion", reference: "local", replacing: old)
      let helper = SwiftLorvexCoreService(databasePath: path, writeInitiatorDefault: "assistant")
      let token = try await propose(helper)
      helper.closeStoreForCutover()
      source.closeStoreForCutover()

      let mac = SwiftLorvexCoreService(databasePath: path, writeInitiatorDefault: "user")
      let publisher = ProposalPublisher(commit: commit, store: mac)
      #expect(try mac.proposalSource() == grant)
      #expect(try await mac.loadToday().suggestions.map(\.title) == ["Updated private suggestion"])
      let intent = try #require(publisher.publications().first)
      #expect(try publisher.publications().count == 1)
      #expect(try await mac.resolveTaskSuggestion(id: intent.revision, decision: .accept) == nil)
      #expect(try mac.pendingOutbound().isEmpty)
      #expect(await zone.count == 0)

      await zone.failNext(.disconnectAfterSave)
      await #expect(throws: MemoryProposalZone.Fault.self) { try await publisher.refresh(intent) }
      await zone.reconnect()
      let view = try await publisher.refresh(intent)
      #expect(await zone.attempts.count == 1)
      let phone = ProposalDecisionQueue(commit: commit, store: try .inMemory(), sharingID: UUID())
      try phone.enqueue(.add(), reviewing: view)
      guard case .resolved(.added(let id, _)) = try await phone.resume(view.record.id) else {
        Issue.record("A peer should receive the complete task")
        return
      }
      let acknowledged = try #require(publisher.publications().first)
      await zone.failNext(.invalidChild)
      await #expect(throws: ProposalCheckpointError.incomplete) { try await publisher.refresh(acknowledged) }
      #expect(try await mac.loadSearchIndexTasks().isEmpty)
      #expect(try publisher.publications() == [acknowledged])
      _ = try await publisher.refresh(acknowledged)
      #expect(try await mac.loadTask(id: id).checklistItems.count == 1)
      #expect(try await mac.loadSearchIndexTasks().count == 1)
      #expect(try publisher.publications().isEmpty)
      #expect(try await mac.withdrawTaskProposalForMcp(reference: "proof", token: token) == false)
      #expect(try mac.pendingOutbound().isEmpty)
      #expect(try await mac.loadToday().suggestions.map(\.title) == ["Updated private suggestion"])
    }

    @Test func unsentRevisionStopsMacApprovalAndRetiresOldNotification() async throws {
      let zone = MemoryProposalZone()
      let source = try SwiftLorvexCoreService.inMemory()
      let mac = ProposalPublisher(commit: .init(zone: zone), store: source)
      _ = try source.enableProposalSource(scope: zone.scope)
      let token = try await propose(source)
      let original = try #require(mac.publications().first)
      let first = try await mac.refresh(original)
      let queue = try mac.enqueue(.add(), reviewing: first)
      let next = try await propose(source, "Print the second draft", replacing: token)
      #expect(try await queue.resume(first.record.id) == .replaced)
      #expect(try await source.loadSearchIndexTasks().isEmpty)
      #expect(throws: ProposalCommitError.changed) { try mac.enqueue(.dismiss, reviewing: first) }
      let item = try #require(mac.publications().first)
      let updated = try await mac.refresh(item)
      #expect(first.record.id == updated.record.id && first.record.revision != updated.record.revision)
      #expect(first.record.expires == updated.record.expires)
      #expect(try await source.withdrawTaskProposalForMcp(reference: "proof", token: token) == false)
      let decision = try mac.enqueue(.add(), reviewing: updated)
      _ = try await decision.resume(updated.record.id)
      _ = try await mac.refresh(item)
      #expect(try await source.loadSearchIndexTasks().map(\.title) == ["Print the second draft"])
      #expect(try await source.withdrawTaskProposalForMcp(reference: "proof", token: next) == false)
      #expect(try mac.publications().isEmpty)
    }

    @Test func withdrawalBeforeFirstSendFencesDelayedPublisher() async throws {
      let zone = MemoryProposalZone()
      let source = try SwiftLorvexCoreService.inMemory()
      let mac = ProposalPublisher(commit: .init(zone: zone), store: source)
      _ = try source.enableProposalSource(scope: zone.scope)
      let token = try await propose(source)
      let initial = try #require(mac.publications().first)
      let delayed = try ProposalChange.publish(ProposalRecord(publication: initial))
      #expect(try await source.withdrawTaskProposalForMcp(reference: "proof", token: token))
      await #expect(throws: ProposalCommitError.changed) { try await mac.refresh(initial) }
      let marker = try #require(mac.publications().first)
      #expect(marker.card == nil)
      let saved = try await mac.refresh(marker)
      #expect(saved.record.state == .withdrawn)
      await #expect(throws: ProposalCommitError.changed) { try await zone.saveAtomically(delayed) }
      #expect(try mac.publications().isEmpty)
      #expect(await zone.count == 1)
    }

    @Test func remoteDismissalBeatsAnUnpublishedReplacement() async throws {
      let zone = MemoryProposalZone()
      let source = try SwiftLorvexCoreService.inMemory()
      let mac = ProposalPublisher(commit: .init(zone: zone), store: source)
      _ = try source.enableProposalSource(scope: zone.scope)
      let token = try await propose(source)
      let item = try #require(mac.publications().first)
      let view = try await mac.refresh(item)
      _ = try await propose(source, "New copy", replacing: token)
      _ = try await mac.commit.send(.decide(.dismiss, reviewing: view, in: .inMemory()))
      let revised = try #require(mac.publications().first)
      let result = try await mac.refresh(revised)
      #expect(result.record.state == .dismissed)
      #expect(try mac.publications().isEmpty)
      #expect(await zone.attempts.count == 2)
    }

    @Test func accountSwitchAndDisableDoNotPublishPrivateCards() async throws {
      let zone = MemoryProposalZone()
      let source = try SwiftLorvexCoreService.inMemory()
      let mac = ProposalPublisher(commit: .init(zone: zone), store: source)
      let other = ProposalPublisher(commit: .init(zone: MemoryProposalZone(scope: "account-b")), store: source)
      let first = try source.enableProposalSource(scope: zone.scope)
      _ = try await propose(source)
      let intent = try #require(mac.publications().first)
      let view = try await mac.refresh(intent)
      #expect(try other.publications().isEmpty)
      await #expect(throws: ProposalCommitError.accountChanged) { try await other.refresh(intent) }
      #expect(throws: (any Error).self) { try source.enableProposalSource(scope: "account-b") }
      try source.disableProposalSource(first)
      _ = try await propose(source, "Local again", reference: "local")
      let next = try source.enableProposalSource(scope: zone.scope)
      #expect(next != first)
      #expect(throws: (any Error).self) { try source.disableProposalSource(first) }
      let withdrawal = try #require(mac.publications().first)
      _ = try await mac.refresh(withdrawal)
      #expect(try await zone.fetch(view.record.id)?.record.state == .withdrawn)
      #expect(try mac.publications().isEmpty)
      #expect(try await source.loadToday().suggestions.map(\.title) == ["Local again"])
    }
  }
#endif
