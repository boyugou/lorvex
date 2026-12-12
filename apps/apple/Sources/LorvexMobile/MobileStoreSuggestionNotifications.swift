#if DEBUG
  import Foundation
  import LorvexCloudSync
  import LorvexCore
  import UserNotifications

  extension MobileStore {
    #if targetEnvironment(simulator)
      func prepareSharedSuggestionPreview() async {
        if CommandLine.arguments.contains("-lorvexPreviewProposalAlert"),
          let service = core as? SwiftLorvexCoreService,
          let (session, publish) = try? await SharedSuggestionReview.alertPreview(store: service)
        {
          // SpringBoard doesn't inherit the test's -setupCompleted launch
          // override. The synthetic, seeded workspace has completed setup.
          MobileSetupPreferences(defaults: defaults).complete()
          sharedReview = session
          suggestionAlertMode = .titles
          await refreshSharedSuggestions()
          if (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert])) == true {
            previewArrival = publish
          }
        } else if CommandLine.arguments.contains("-lorvexPreviewSharedSuggestions"), let service = core as? SwiftLorvexCoreService {
          sharedReview = try? await SharedSuggestionReview.preview(store: service,
            interrupt: CommandLine.arguments.contains("-lorvexPreviewOffline"))
          await refreshSharedSuggestions()
          if CommandLine.arguments.contains("-lorvexPreviewQueued"), let first = reviewCards.first {
            _ = await reviewSuggestion(first, action: .decide(.accept))
          }
        }
      }

      public func deliverPreviewSuggestion() async {
        guard let publish = previewArrival else { return }
        previewArrival = nil
        do {
          try await publish()
          await refreshSharedSuggestions(background: true)
        } catch { await presentUserFacingError(error) }
      }
    #endif

    /// The platform can launch the app to answer a notification without
    /// ever constructing a scene. Reopen before consulting the ticket.
    func restoreSuggestionReceiver() {
      guard sharedReview == nil, !isDataImportRunning, !DatabaseSuspension.isSuspended else { return }
      #if targetEnvironment(simulator)
        guard let service = core as? SwiftLorvexCoreService,
          let session = try? SharedSuggestionReview.reopenPreview(store: service),
          let receiver = session.receiver,
          defaults.string(forKey: Self.revokedReceiverKey) != session.alertScope else { return }
        sharedReview = session
        suggestionAlertMode = receiver.alerts
      #endif
    }

    private static let revokedReceiverKey = "proposal-revoked-receiver-v1"

    func disconnectSharedReview() {
      if let service = core as? SwiftLorvexCoreService,
        let receiver = sharedReview?.receiver ?? (try? service.proposalReceiver()) {
        // Also cover opt-out while detached during an account recheck.
        defaults.set(receiver.decisionScope, forKey: Self.revokedReceiverKey)
        try? service.disableProposalReceiver(receiver)
      }
      detachSharedReview()
    }

    /// An iCloud identity notification can also mean a transient sign-out
    /// or reauthentication. Hide all cards immediately but retain the
    /// original workspace's journal until explicitly disabled.
    func detachSharedReview() {
      suggestionAlerts.revoke()
      suggestionAlertMode = .off
      notificationReviewID = nil
      sharedReviewItems = []
      recoveredSuggestions = [:]
      sharedReview = nil
    }

    /// A request identifier is only a lookup key. Recover the exact authorized
    /// revision from this installation before touching the decision journal.
    @discardableResult
    public func handleSuggestionNotification(id: String, category: String, action: String) async -> Bool {
      restoreSuggestionReceiver()
      guard let session = sharedReview else { return false }
      // The app may already be fetching this card on activation. Never
      // consume its one-shot ticket only to lose the tap to that fetch.
      while sharedReviewBusy {
        await withCheckedContinuation { reviewWaiters.append($0) }
      }
      guard !Task.isCancelled, sharedReview === session, !isDataImportRunning, !DatabaseSuspension.isSuspended,
        let (ticket, intent) = suggestionAlerts.consume(id: id, category: category, action: action,
          scope: session.alertScope, mode: suggestionAlertMode) else { return false }
      // A cold session needs to discover the card first. A warm session
      // can enqueue offline. The journal checks the server tag before saving.
      if sharedReviewItems.isEmpty { await refreshSharedSuggestions(background: intent != .review) }
      guard sharedReview === session, suggestionAlertMode != .off else { return false }
      let item = sharedReviewItems.first { $0.card.reviewID == ticket.proposal }
      if intent == .review {
        openWorkspaceDestination(.tasks)
        notificationReviewID = item?.card.reviewID
        return true
      }
      guard await suggestionAlerts.allowsTitles() else { return false }
      while sharedReviewBusy {
        await withCheckedContinuation { reviewWaiters.append($0) }
      }
      guard !Task.isCancelled, sharedReview === session, suggestionAlertMode == .titles, ticket.expires > Date(),
        let item = sharedReviewItems.first(where: { $0.card.reviewID == ticket.proposal }),
        item.phase == .ready, item.card.id == ticket.revision
      else { return false }
      let result = await updateReview(session, background: true) {
        try await session.perform(intent == .add ? .quickAdd : .quickDismiss, on: item.card)
      }
      switch result {
      case .resolved, .waiting: return true
      default: return false
      }
    }
  }
#endif
