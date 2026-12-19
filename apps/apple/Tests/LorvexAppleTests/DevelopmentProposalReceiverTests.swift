#if DEBUG && os(macOS)
  import CloudKit
  import Foundation
  import LorvexCore
  import Testing
  @testable import LorvexCloudSync
  @testable import LorvexMobile

  @MainActor
  struct DevelopmentProposalReceiverTests {
    @Test func reconnectWillNotLookUpAnOldZoneInAnotherAccount() throws {
      let run = UUID()
      let first = try DevelopmentProposalReceiver.destination(run: run, account: "one", expected: nil)
      #expect(first.zoneName == "LorvexProposalQA-" + run.uuidString)
      #expect(first.ownerName == CKCurrentUserDefaultName)
      let scope = CloudKitProposalZone.scope(accountID: "one", zoneID: first)
      #expect(try DevelopmentProposalReceiver.destination(run: run, account: "one", expected: scope) == first)
      for (candidate, account) in [(run, "two"), (UUID(), "one"), (run, "")] {
        #expect(throws: ProposalCommitError.accountChanged) {
          _ = try DevelopmentProposalReceiver.destination(run: candidate, account: account, expected: scope)
        }
      }
    }

    @Test func offlineProbeRequiresAnExistingResultAfterRestart() async throws {
      let run = UUID()
      let directory = URL.cachesDirectory.appendingPathComponent("ProposalQA").appendingPathComponent(run.uuidString)
      defer { try? FileManager.default.removeItem(at: directory) }
      do {
        let first = try DevelopmentMobileInbox(run: run)
        defer { first.receiver.store.closeStoreForCutover() }
        await #expect(throws: ProposalCommitError.incomplete) { try await first.exercise("reopen-local") }
        try await first.exercise("local")
      }
      let second = try DevelopmentMobileInbox(run: run)
      defer { second.receiver.store.closeStoreForCutover() }
      try await second.exercise("reopen-local")
      #expect(try second.receiver.store.proposalReceiver() == nil)
      await #expect(throws: ProposalCommitError.changed) { try await second.exercise("local") }
      await #expect(throws: ProposalCommitError.unsupported) { try await second.exercise("unexpected") }
    }

    @Test func onlyThePairedMobileStoreCanResumeAndRevocationSurvivesRestart() throws {
      let run = UUID()
      let other = UUID()
      let directory = try FileManager.default.url(
        for: .cachesDirectory, in: .userDomainMask,
        appropriateFor: nil, create: true
      ).appendingPathComponent("ProposalQA")
      defer {
        for id in [run, other] {
          try? FileManager.default.removeItem(at: directory.appendingPathComponent(id.uuidString))
        }
      }
      let scope = String(repeating: "b", count: 64)
      let grant: ProposalReceiver
      do {
        let first = try DevelopmentMobileInbox(run: run)
        defer { first.receiver.store.closeStoreForCutover() }
        first.mobile.restoreSuggestionReceiver()
        #expect(first.mobile.sharedReview == nil)
        grant = try first.receiver.store.enableProposalReceiver(scope: scope, alerts: .off)
        #expect(first.mobile.cloudSyncMode == .off)
      }
      let unrelated = try DevelopmentMobileInbox(run: other)
      defer { unrelated.receiver.store.closeStoreForCutover() }
      unrelated.mobile.restoreSuggestionReceiver()
      #expect(unrelated.mobile.sharedReview == nil)
      do {
        let second = try DevelopmentMobileInbox(run: run)
        defer { second.receiver.store.closeStoreForCutover() }
        second.mobile.restoreSuggestionReceiver()
        #expect(second.mobile.sharedReview?.receiver == grant)
        second.mobile.disconnectSharedReview()
      }
      let again = try DevelopmentMobileInbox(run: run)
      defer { again.receiver.store.closeStoreForCutover() }
      again.mobile.restoreSuggestionReceiver()
      #expect(again.mobile.sharedReview == nil)
      #expect(try again.receiver.store.proposalReceiver() == nil)
    }
  }
#endif
