#if DEBUG
  import Foundation
  import LorvexCore
  import Testing
  @testable import LorvexCloudSync
  @testable import LorvexMobile

  @MainActor
  struct MobileSharedSuggestionTests {
    private struct Sample {
      let zone: MemoryProposalZone
      let publisher: ProposalPublisher
      let original: ProposalSnapshot
      let token: String
      let receiver: SwiftLorvexCoreService
      let mobile: MobileStore
      let card: TaskSuggestion
      let generation: UUID

      func session() -> SharedSuggestionReview {
        MobileSharedSuggestionTests.session(zone, original.record.id, receiver, generation)
      }
    }

    nonisolated private static func session(
      _ zone: MemoryProposalZone, _ id: UUID,
      _ core: SwiftLorvexCoreService, _ generation: UUID
    ) -> SharedSuggestionReview {
      SharedSuggestionReview(queue: .init(commit: .init(zone: zone), store: core, sharingID: generation)) {
        guard let view = try await zone.fetch(id), case .pending = view.record.state else { return [] }
        return [view]
      }
    }

    private func sample() async throws -> Sample {
      let zone = MemoryProposalZone()
      let source = try SwiftLorvexCoreService.inMemory()
      _ = try source.enableProposalSource(scope: zone.scope)
      let token = try await source.proposeTaskForMcp(
        draft: .init(title: "Prepare the brief"),
        checklist: ["Choose highlights"], reason: "Studio meeting", reference: "private-source")
      let publisher = ProposalPublisher(commit: .init(zone: zone), store: source)
      let original = try await publisher.refresh(#require(try publisher.publications().first))
      let receiver = try SwiftLorvexCoreService.inMemory()
      let mobile = MobileStore(core: receiver)
      let generation = UUID()
      mobile.sharedReview = Self.session(zone, original.record.id, receiver, generation)
      await mobile.refreshSharedSuggestions()
      let card = try #require(mobile.reviewCards.first)
      #expect(card.title == "Prepare the brief" && card.reason == "Studio meeting")
      #expect(mobile.snapshot.today.suggestions.isEmpty)
      return Sample(
        zone: zone, publisher: publisher, original: original, token: try #require(token),
        receiver: receiver, mobile: mobile, card: card, generation: generation)
    }

    @Test func cancelBeforeSendThenRetryEditedTask() async throws {
      let s = try await sample()
      let store = s.mobile
      await s.zone.disconnect()
      #expect(await store.reviewSuggestion(s.card, action: .decide(.dismiss)) == .waiting)
      #expect(store.sharedReviewItems.first?.phase == .queued)
      #expect(await store.reviewSuggestion(s.card, action: .cancel) == .updated)
      var edit = try #require(s.card.proposal)
      edit.draft.title = "Edited brief"
      #expect(await store.reviewSuggestion(s.card, action: .decide(.edited(edit))) == .waiting)
      #expect(store.reviewCards.first?.title == "Edited brief")
      #expect(try await s.receiver.loadSearchIndexTasks().isEmpty)
      await s.zone.reconnect()
      #expect(await store.reviewSuggestion(s.card, action: .retry) == .resolved)
      #expect(store.reviewCards.isEmpty)
      #expect(await store.reviewSuggestion(s.card, action: .decide(.accept)) == .stale)
      let waiting = try #require(s.publisher.publications().first)
      guard case .added(let id, _) = try await s.publisher.refresh(waiting).record.state else {
        Issue.record("Expected an added task")
        return
      }
      #expect(try await s.receiver.loadTask(id: id).title == "Edited brief")
      #expect(try await s.publisher.store.loadTask(id: id).checklistItems.count == 1)
      #expect(try s.receiver.pendingOutbound().isEmpty)
    }

    @Test func uncertainReplyBlocksCancellationAndRecoversOnActivation() async throws {
      let s = try await sample()
      await s.zone.failNext(.disconnectAfterSave)
      #expect(await s.mobile.reviewSuggestion(s.card, action: .decide(.accept)) == .waiting)
      #expect(s.mobile.sharedReviewItems.first?.phase == .confirming)
      let cancelled = await s.mobile.reviewSuggestion(s.card, action: .cancel)
      if case .failed(let message) = cancelled {
        #expect(message != nil && message == s.mobile.errorMessage)
      } else {
        Issue.record("Expected the cancel to fail, got \(cancelled)")
      }
      await s.zone.reconnect()
      let other = MobileStore(core: s.receiver)
      other.sharedReview = s.session()
      await other.refreshOnActivation()
      #expect(other.recoveredSuggestions[s.card.id] == .resolved)
      await other.refreshSharedSuggestions()
      #expect(other.reviewCards.isEmpty)
      #expect(try await s.receiver.loadSearchIndexTasks().count == 1)
      #expect(await s.zone.attempts.count == 2)
    }

    @Test func peerDismissalKeepsPersonalEditsWithoutCreatingTask() async throws {
      let s = try await sample()
      let peer = Self.session(s.zone, s.original.record.id, try .inMemory(), UUID())
      _ = try await peer.refresh()
      _ = try await peer.perform(.decide(.dismiss), on: s.card)
      var edit = try #require(s.card.proposal)
      edit.draft.title = "My edits"
      #expect(await s.mobile.reviewSuggestion(s.card, action: .decide(.edited(edit))) == .dismissedElsewhere)
      s.mobile.sharedReview = s.session()
      await s.mobile.refreshSharedSuggestions()
      let copy = try #require(s.mobile.reviewCards.first)
      #expect(copy.id != s.card.id && copy.title == "My edits")
      #expect(s.mobile.sharedReviewItems.first?.phase == .savedEdits)
      #expect(await s.mobile.reviewSuggestion(copy, action: .decide(.accept)) == .stale)
      #expect(await s.mobile.reviewSuggestion(copy, action: .discardEdits) == .updated)
      #expect(s.mobile.reviewCards.isEmpty)
      #expect(try await s.receiver.loadSearchIndexTasks().isEmpty)
    }

    @Test func revisedOfferAndWithdrawalNeverInheritAcceptance() async throws {
      let s = try await sample()
      let token = try await s.publisher.store.proposeTaskForMcp(
        draft: .init(title: "New title"),
        reason: "Before the meeting", reference: "private-source", replacing: s.token)
      _ = try await s.publisher.refresh(#require(try s.publisher.publications().first))
      #expect(await s.mobile.reviewSuggestion(s.card, action: .decide(.accept)) == .stale)
      let replacement = try #require(s.mobile.reviewCards.first)
      #expect(replacement.title == "New title" && replacement.id != s.card.id)
      _ = try await s.publisher.store.withdrawTaskProposalForMcp(reference: "private-source", token: #require(token))
      _ = try await s.publisher.refresh(#require(try s.publisher.publications().first))
      #expect(await s.mobile.reviewSuggestion(replacement, action: .decide(.accept)) == .withdrawn)
      #expect(s.mobile.reviewCards.isEmpty)
      #expect(try await s.receiver.loadSearchIndexTasks().isEmpty)
    }

    @Test func peerAcceptanceWinsOverStaleDismissal() async throws {
      let s = try await sample()
      let peer = Self.session(s.zone, s.original.record.id, try .inMemory(), UUID())
      _ = try await peer.refresh()
      _ = try await peer.perform(.decide(.accept), on: s.card)
      #expect(await s.mobile.reviewSuggestion(s.card, action: .decide(.dismiss)) == .addedElsewhere)
      #expect(s.mobile.reviewCards.isEmpty)
      #expect(try await s.receiver.loadSearchIndexTasks().count == 1)
      #expect(await s.zone.attempts.count == 2)
    }

    @Test func matchAppearingWhileOfflineKeepsEditedChoiceForReview() async throws {
      let s = try await sample()
      var edit = try #require(s.card.proposal)
      edit.draft.title = "Revised brief"
      await s.zone.disconnect()
      #expect(await s.mobile.reviewSuggestion(s.card, action: .decide(.edited(edit))) == .waiting)
      _ = try await s.receiver.createTask(title: edit.draft.title, notes: "")
      await s.zone.reconnect()
      s.mobile.sharedReview = s.session()
      await s.mobile.refreshSharedSuggestions()
      let queued = try #require(s.mobile.reviewCards.first)
      #expect(queued.title == edit.draft.title)
      guard case .compare = await s.mobile.reviewSuggestion(queued, action: .retry) else {
        Issue.record("A new matching task needs review")
        return
      }
      #expect(try await s.receiver.loadSearchIndexTasks().count == 1)
      #expect(s.mobile.sharedReviewItems.first?.phase == .ready)
    }

    @Test func manualMatchRequiresExplicitConfirmation() async throws {
      let s = try await sample()
      _ = try await s.receiver.createTask(title: s.card.title, notes: "")
      guard case .compare(let match) = await s.mobile.reviewSuggestion(s.card, action: .decide(.accept)) else {
        Issue.record("Expected comparison")
        return
      }
      #expect(try await s.receiver.loadSearchIndexTasks().count == 1)
      let choice = TaskSuggestionDecision.addSeparately(nil, confirming: match)
      #expect(await s.mobile.reviewSuggestion(s.card, action: .decide(choice)) == .resolved)
      #expect(try await s.receiver.loadSearchIndexTasks().count == 2)
    }
  }
#endif
