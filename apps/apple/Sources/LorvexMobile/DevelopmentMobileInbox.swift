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
      mobile.reopenReview = {
        #if os(iOS) && LORVEX_PROPOSAL_QA
          if let preview = try SharedSuggestionReview.reopenPreview(store: endpoint.store) { return preview }
        #endif
        return try endpoint.reopen()
      }
    }

    #if os(iOS) && LORVEX_PROPOSAL_QA
      private var sample: (@Sendable () async throws -> Void)?

      func prepareLocalAlert() async throws {
        guard try receiver.store.proposalReceiver() == nil else { throw ProposalCommitError.changed }
        let (session, publish) = try await SharedSuggestionReview.alertPreview(store: receiver.store)
        mobile.sharedReview = session
        mobile.suggestionAlertMode = .titles
        try await refresh()
        sample = publish
      }

      public func deliverLocalAlertIfArmed() async {
        guard let publish = sample else { return }
        sample = nil
        do {
          try await publish()
          guard let hint = ProposalZoneWake(SharedSuggestionReview.previewWake) else { return }
          _ = await mobile.handleSuggestionWake(hint) { true }
        } catch { return }
      }

      func disconnect() {
        sample = nil
        mobile.disconnectSharedReview()
      }
    #endif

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
    #endif

    public func exercise(_ command: String) async throws {
      switch command {
      case "local", "reopen-local":
        try await exerciseLocal(seed: command == "local")
      case "pair":
        guard try receiver.reopen() == nil else { throw ProposalCommitError.changed }
        try await pair(alerts: .off)
        guard mobile.reviewCards.isEmpty else { throw ProposalCommitError.changed }
        print("Mobile receiver verified an empty baseline.")
      case "edit", "reopen-edited":
        try await refresh()
        if command == "edit" {
          guard mobile.reviewCards.count == 1, let card = mobile.reviewCards.first,
            var offer = card.proposal, offer.draft.title == "Prepare studio notes",
            offer.draft.plannedTime == 840..<865, offer.checklist == ["Choose photographs", "Check dates"],
            let before = TaskReminderDateTime.instant(from: "2038-01-06T13:45:00Z"),
            offer.reminders == [before],
            let after = TaskReminderDateTime.instant(from: "2038-01-06T14:45:00Z")
          else { throw ProposalCommitError.incomplete }
          offer.draft.title = "Send studio notes"
          offer.draft.plannedTime = 900..<925
          offer.checklist.removeFirst()
          offer.reminders = [after]
          guard case .resolved = await mobile.reviewSuggestion(card, action: .decide(.edited(offer)))
          else { throw ProposalCommitError.incomplete }
          try await refresh()
        }
        let tasks = try await receiver.store.loadSearchIndexTasks()
        guard mobile.reviewCards.isEmpty, tasks.count == 1, let only = tasks.first,
          try receiver.store.pendingOutbound().isEmpty
        else { throw ProposalCommitError.incomplete }
        try EditedProposalSample.verify(await receiver.store.loadTask(id: only.id))
      case "accept", "decline":
        try await refresh()
        guard mobile.reviewCards.count == 1, let card = mobile.reviewCards.first,
          card.title == "Collect the print samples"
        else { throw ProposalCommitError.incomplete }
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

    /// Offline device smoke test. No CloudKit lookup, notification or app refresh.
    private func exerciseLocal(seed: Bool) async throws {
      let core = receiver.store
      guard try receiver.reopen() == nil else { throw ProposalCommitError.changed }
      let day = LorvexDateFormatters.utcMidnight(ofDayKey: "2038-01-06")
      if seed {
        guard try await core.loadSearchIndexTasks().isEmpty else { throw ProposalCommitError.changed }
        _ = try await core.proposeTaskForMcp(
          draft: .init(
            title: "Weekly brief", dueDate: day,
            recurrence: .init(freq: .weekly, byDay: ["WE"])), checklist: ["Proofread"],
          reason: "Studio meeting", reference: "weekly")
        _ = try await core.proposeTaskForMcp(
          draft: .init(title: "Order prints"),
          reason: "Gallery", reference: "prints")
        let cards = try await core.loadToday().suggestions
        guard cards.count == 2, let add = cards.first(where: { $0.title == "Weekly brief" }),
          let skip = cards.first(where: { $0.title == "Order prints" }),
          try await core.resolveTaskSuggestion(id: skip.id, decision: .dismiss) == nil,
          try await core.resolveTaskSuggestion(id: add.id, decision: .accept) != nil
        else { throw ProposalCommitError.incomplete }
      }
      let tasks = try await core.loadSearchIndexTasks()
      guard tasks.count == 1, let task = tasks.first, task.title == "Weekly brief",
        task.dueDate == day
      else { throw ProposalCommitError.incomplete }
      let saved = try await core.loadTask(id: task.id)
      guard saved.recurrence != nil, saved.checklistItems.map(\.text) == ["Proofread"],
        try await core.loadToday().suggestions.isEmpty
      else { throw ProposalCommitError.incomplete }
    }
  }
#endif
