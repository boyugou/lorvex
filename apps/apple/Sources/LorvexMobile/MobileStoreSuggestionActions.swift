import LorvexCore
#if DEBUG
  import LorvexCloudSync
#endif

enum MobileSuggestionAction {
  case decide(TaskSuggestionDecision)
  #if DEBUG
    case retry, cancel, discardEdits
  #endif
}

enum MobileSuggestionOutcome: Equatable {
  #if DEBUG
    case updated, waiting, addedElsewhere, dismissedElsewhere, withdrawn
  #endif
  /// Only a successful creation can identify a new task to open.
  case added(LorvexTask)
  case resolved, stale, compare(TaskSuggestionMatch)
  /// The decision did not go through. `message` is the text for its own
  /// error, which the review shows; nil when there is none to show.
  case failed(message: String?)
}

extension MobileStore {
  var reviewCards: [TaskSuggestion] {
    #if DEBUG
      if sharedReview != nil { return sharedReviewItems.map(\.card) }
    #endif
    return snapshot.today.suggestions
  }

  func reviewSuggestion(_ card: TaskSuggestion, action: MobileSuggestionAction) async -> MobileSuggestionOutcome {
    #if DEBUG
      if let sharedReview {
        // Keep the sheet busy while an activation or silent wake owns the
        // session. Revalidate after waiting so an old tap cannot cross accounts.
        guard await waitForReview(sharedReview) else { return .stale }
        let command: SharedSuggestionReview.Action
        switch action {
        case .decide(let decision): command = .decide(decision)
        case .retry: command = .retry
        case .cancel: command = .cancel
        case .discardEdits: command = .discardEdits
        }
        return await updateReview(sharedReview) { try await sharedReview.perform(command, on: card) }
      }
    #endif
    switch action {
    case .decide(let decision): return await resolveLocalSuggestion(card.id, decision: decision)
    #if DEBUG
      default: return .stale
    #endif
    }
  }

  #if DEBUG
    func deliveryLabel(_ card: TaskSuggestion) -> String? {
      switch sharedReviewItems.first(where: { $0.card.id == card.id })?.phase {
      case .queued: return MobileSuggestionCopy.queued
      case .confirming: return MobileSuggestionCopy.confirming
      case .savedEdits: return MobileSuggestionCopy.savedEdits
      case .ready, nil: return nil
      }
    }

    func waitForReview(_ session: SharedSuggestionReview) async -> Bool {
      while sharedReviewBusy && !Task.isCancelled && sharedReview === session {
        await withCheckedContinuation { reviewWaiters.append($0) }
      }
      return !Task.isCancelled && sharedReview === session && !isDataImportRunning && !DatabaseSuspension.isSuspended
    }

    func refreshSharedSuggestions(background: Bool = false) async {
      guard let sharedReview, await waitForReview(sharedReview) else { return }
      _ = await updateReview(sharedReview, background: background) { try await sharedReview.refresh() }
    }

    func updateReview(
      _ session: SharedSuggestionReview, background: Bool = false,
      wake: (@MainActor () -> Bool)? = nil,
      operation: () async throws -> SharedSuggestionReview.Update
    ) async -> MobileSuggestionOutcome {
      guard !sharedReviewBusy, !DatabaseSuspension.isSuspended, !isDataImportRunning else {
        return .failed(message: nil)
      }
      sharedReviewBusy = true
      defer {
        sharedReviewBusy = false
        let waiters = reviewWaiters
        reviewWaiters.removeAll()
        for waiter in waiters { waiter.resume() }
      }
      do {
        let update = try await operation()
        guard sharedReview === session else { return .stale }
        if wake != nil && (Task.isCancelled || DatabaseSuspension.isSuspended || isDataImportRunning) { return .stale }
        sharedReviewItems = update.items
        if wake == nil { recoveredSuggestions = update.recovered }
        if suggestionAlertMode != .off {
          await suggestionAlerts.reconcile(
            update.items, session: session,
            mode: suggestionAlertMode
          ) {
            !self.isDataImportRunning && !DatabaseSuspension.isSuspended && (wake?() ?? background)
          }
          guard self.sharedReview === session else { return .stale }
        }
        if update.addedTask {
          if background {
            // Stay within the delegate's database lease. Invalidating view
            // tasks here would start reads after iOS suspends the store.
            // Activation reloads the workspace from the committed rows.
            await publishWidgetSnapshotInBackgroundWake()
            await replenishReminderWindow()
          } else {
            if update.result == .resolved { feedbackProvider.playFeedback(.captureSubmitted) }
            await refreshAfterTaskCreation()
          }
        }
        switch update.result {
        case .resolved: return .resolved
        case .refreshed: return .updated
        case .waiting: return .waiting
        case .changed: return .stale
        case .compare(let match): return .compare(match)
        case .addedElsewhere: return .addedElsewhere
        case .dismissedElsewhere: return .dismissedElsewhere
        case .withdrawn: return .withdrawn
        }
      } catch {
        guard sharedReview === session else { return .stale }
        if error as? ProposalCommitError == .accountChanged {
          detachSharedReview()
        }
        if wake == nil { await presentUserFacingError(error) }
        return .failed(message: userFacingMessage(for: error))
      }
    }
  #endif

  /// Local ledger only. A shared offer must go through the cloud decision
  /// transaction, never a copy of this device's pending queue.
  func resolveLocalSuggestion(_ id: String, decision: TaskSuggestionDecision) async -> MobileSuggestionOutcome {
    guard snapshot.today.suggestions.contains(where: { $0.id == id }) else { return .stale }
    do {
      let task = try await core.resolveTaskSuggestion(id: id, decision: decision)
      snapshot.today.suggestions.removeAll { $0.id == id }
      if let task {
        replaceKnownTask(task)
        feedbackProvider.playFeedback(.captureSubmitted)
        await refreshAfterTaskCreation()
        return decision == .applyDeadline ? .resolved : .added(task)
      }
      await reconcileAfterCommittedMutation(source: "ios.suggestion.resolve") {
        await self.adoptToday(try await self.core.loadToday())
      }
      return decision == .dismiss ? .resolved : .stale
    } catch let match as TaskSuggestionMatch {
      return .compare(match)
    } catch {
      await presentUserFacingError(error)
      return .failed(message: userFacingMessage(for: error))
    }
  }
}

#if DEBUG
  extension MobileStore {
    static func seedSuggestions(in service: SwiftLorvexCoreService) async {
      let day = LorvexDateFormatters.utcMidnight(ofDayKey: "2038-01-06")
      _ = try? await service.proposeTaskForMcp(
        draft: .init(
          title: "Prepare the weekly studio brief", estimatedMinutes: 25,
          dueDate: day, plannedDate: day, plannedTime: 840..<865, recurrence: .init(freq: .weekly, byDay: ["WE"])),
        checklist: ["Choose three highlights", "Include a link to the prototype"],
        reminders: ["2038-01-06T13:45:00-08:00"],
        reason: "The studio meets every Thursday. A short brief on Wednesday gives everyone time to read it.",
        reference: "sample-brief")
      _ = try? await service.proposeTaskForMcp(
        draft: .init(title: "Collect the print samples"),
        reason: "The printer confirmed the new proofs are ready for pickup.", reference: "sample-proofs")
      if let task = try? await service.createTask(title: "Reserve the gallery", notes: "") {
        _ = try? await service.proposeDeadlineForMcp(
          taskID: task.id, expected: nil, proposed: "2038-01-08",
          reason: "Reservations close on Friday.", reference: "sample-gallery")
      }
    }
  }
#endif
