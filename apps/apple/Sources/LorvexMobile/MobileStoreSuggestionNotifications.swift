#if DEBUG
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

    func disconnectSharedReview() {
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
      guard let session = sharedReview, !isDataImportRunning, !DatabaseSuspension.isSuspended,
        let (ticket, intent) = suggestionAlerts.consume(id: id, category: category, action: action,
          scope: session.alertScope, mode: suggestionAlertMode) else { return false }
      // A cold session needs to discover the card first. A warm session
      // can enqueue offline. The journal checks the server tag before saving.
      if sharedReviewItems.isEmpty { await refreshSharedSuggestions() }
      guard sharedReview === session, suggestionAlertMode != .off else { return false }
      let item = sharedReviewItems.first { $0.card.reviewID == ticket.proposal }
      if intent == .review {
        openWorkspaceDestination(.tasks)
        notificationReviewID = item?.card.reviewID
        return true
      }
      guard await suggestionAlerts.allowsTitles(), sharedReview === session, suggestionAlertMode == .titles,
        let item, item.phase == .ready, item.card.id == ticket.revision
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
