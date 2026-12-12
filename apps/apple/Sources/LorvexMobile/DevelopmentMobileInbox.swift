#if DEBUG && (os(macOS) || (os(iOS) && LORVEX_PROPOSAL_QA))
  import Foundation
  import LorvexCloudSync
  import LorvexCore

  /// Isolated process fixture. No normal workspace, widgets, Watch,
  /// calendar, backup publisher, reminder scheduler or sync engine.
  @MainActor
  public final class DevelopmentMobileInbox {
    let receiver: DevelopmentProposalReceiver
    public let mobile: MobileStore

    public init(run: UUID) throws {
      let endpoint = try DevelopmentProposalReceiver(run: run)
      guard let defaults = UserDefaults(suiteName: "com.lorvex.proposal-qa." + run.uuidString)
      else { throw ProposalCommitError.unsupported }
      receiver = endpoint
      mobile = MobileStore(core: endpoint.store, badgeEnabled: false, defaults: defaults)
      mobile.reopenReview = { try endpoint.reopen() }
    }

    public func pair(alerts: ProposalReceiver.Alerts) async throws {
      try await receiver.pair(alerts: alerts)
      try await refresh()
    }

    public func refresh() async throws {
      mobile.restoreSuggestionReceiver()
      guard let session = mobile.sharedReview, await mobile.waitForReview(session),
        case .updated = await mobile.updateReview(session, operation: { try await session.refresh() })
      else { throw ProposalCommitError.incomplete }
    }

    #if os(macOS)
      /// Run the mobile implementation in a separately signed process.
      /// Neither process inherits the other's store or CloudKit objects.
      public static func runPeerIfRequested() {
        let arguments = CommandLine.arguments
        guard let index = arguments.firstIndex(of: "--proposal-peer") else { return }
        guard arguments.count == index + 3, let run = UUID(uuidString: arguments[index + 1])
        else { exit(2) }
        Task {
          do {
            let peer = try DevelopmentMobileInbox(run: run)
            try await peer.exercise(arguments[index + 2])
            exit(0)
          } catch {
            let ns = error as NSError
            print("Peer failed (\(ns.domain) \(ns.code)).")
            exit(1)
          }
        }
        RunLoop.main.run()
        exit(1)
      }

      private func exercise(_ command: String) async throws {
        switch command {
        case "pair":
          guard try receiver.reopen() == nil else { throw ProposalCommitError.changed }
          try await pair(alerts: .off)
          guard mobile.reviewCards.isEmpty else { throw ProposalCommitError.changed }
          print("Mobile receiver verified an empty baseline.")
        case "accept", "decline":
          try await refresh()
          guard mobile.reviewCards.count == 1, let card = mobile.reviewCards.first,
            card.title == "Collect the print samples" else { throw ProposalCommitError.incomplete }
          let accepting = command == "accept"
          guard case .resolved = await mobile.reviewSuggestion(card, action: .decide(accepting ? .accept : .dismiss))
          else { throw ProposalCommitError.incomplete }
          try await refresh()
          guard mobile.reviewCards.isEmpty,
            try await receiver.store.loadSearchIndexTasks().count == (accepting ? 1 : 0)
          else { throw ProposalCommitError.changed }
          print("Mobile receiver confirmed " + command + ".")
        case "revoke":
          mobile.disconnectSharedReview()
          guard try receiver.reopen() == nil else { throw ProposalCommitError.changed }
          print("Mobile receiver revoked.")
        default: throw ProposalCommitError.unsupported
        }
      }
    #endif
  }
#endif
