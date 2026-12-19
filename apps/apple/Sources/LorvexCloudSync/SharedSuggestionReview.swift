#if DEBUG
  import Foundation
  import LorvexCore

  /// One receiver per workspace. A revision selected in a view is never
  /// replaced with a newer revision when the person taps an action.
  public actor SharedSuggestionReview {
    public enum Phase: Sendable, Equatable {
      case ready, queued, confirming, savedEdits
    }

    public struct Item: Sendable, Equatable {
      public let card: TaskSuggestion
      public let phase: Phase
      public fileprivate(set) var dismissing = false
      public fileprivate(set) var created: Date?
      public fileprivate(set) var expires: Date?
    }

    public enum Result: Sendable, Equatable {
      case refreshed, resolved, changed, addedElsewhere, dismissedElsewhere, withdrawn, waiting
      case compare(TaskSuggestionMatch)
    }

    public struct Update: Sendable {
      public let items: [Item]
      public let result: Result
      public let addedTask: Bool
      public fileprivate(set) var recovered: [String: Result] = [:]
    }

    public enum Action: Sendable {
      case decide(TaskSuggestionDecision), retry, cancel, discardEdits
      case quickAdd, quickDismiss
    }

    /// Account, zone and local sharing generation, never a raw iCloud identifier.
    public nonisolated var alertScope: String { queue.scope }
    private let queue: ProposalDecisionQueue
    private let read: @Sendable () async throws -> [ProposalSnapshot]
    private var cards: [ProposalSnapshot] = []
    private var working = false

    init(queue: ProposalDecisionQueue, read: @escaping @Sendable () async throws -> [ProposalSnapshot]) {
      self.queue = queue
      self.read = read
    }

    init(zone: CloudKitProposalZone, store: SwiftLorvexCoreService, sharingID: UUID) {
      let inbox = ReviewInbox(zone: zone)
      queue = ProposalDecisionQueue(commit: .init(zone: zone), store: store, sharingID: sharingID)
      read = { try await inbox.pending() }
    }

    /// The transport supplies the authenticated account and zone. A cold
    /// launch must not synthesize an opt-in or redirect an earlier grant.
    static func reopen(
      zone: any ProposalZone, store: SwiftLorvexCoreService,
      read: @escaping @Sendable () async throws -> [ProposalSnapshot]
    ) throws -> SharedSuggestionReview? {
      guard let receiver = try store.proposalReceiver() else { return nil }
      guard receiver.scope == zone.scope else { throw ProposalCommitError.accountChanged }
      return SharedSuggestionReview(
        queue: .init(
          commit: .init(zone: zone), store: store,
          sharingID: receiver.generation, receiver: receiver), read: read)
    }

    static func reopen(zone: CloudKitProposalZone, store: SwiftLorvexCoreService) throws -> SharedSuggestionReview? {
      let inbox = ReviewInbox(zone: zone)
      return try reopen(zone: zone, store: store) { try await inbox.pending() }
    }

    public nonisolated var receiver: ProposalReceiver? { queue.receiver }

    public nonisolated func revokeReceiver() throws {
      if let receiver { try queue.store.disableProposalReceiver(receiver) }
    }

    private func checkReceiver() throws {
      if let receiver, try queue.store.proposalReceiver() != receiver {
        throw ProposalCommitError.accountChanged
      }
    }

    private func reload() async throws {
      try checkReceiver()
      let incoming = try await read()
      try Task.checkCancellation()
      try checkReceiver()
      var seen = Set<UUID>()
      for view in incoming {
        guard view.scope == queue.commit.zone.scope else { throw ProposalCommitError.accountChanged }
        try view.record.validate()
        guard case .pending = view.record.state, !view.tag.isEmpty, seen.insert(view.record.id).inserted else {
          throw ProposalCommitError.invalidRecord
        }
      }
      cards = incoming.filter { $0.record.expires > Date() }
    }

    private func page(_ result: Result, added: Bool = false) throws -> Update {
      try checkReceiver()
      var items: [Item] = []
      var handled = Set<UUID>()
      let now = Date()
      cards.removeAll { $0.record.expires <= now }
      for snapshot in cards {
        let record = snapshot.record
        guard case .pending(let reason, let original) = record.state else { continue }
        let local = try queue.staged(record.id)
        let status = try queue.status(record.id)
        if case .comparison = status { continue }
        let phase: Phase = status == .queued ? .queued : status == .sending ? .confirming : .ready
        if let local, local.target.revision != record.revision { continue }
        let card = try queue.store.sharedReviewCard(
          id: record.id, revision: record.revision, reason: reason,
          draft: local?.draft ?? original)
        items.append(
          Item(
            card: card, phase: phase, dismissing: local?.target.state == .dismissed,
            created: record.created, expires: record.expires))
        handled.insert(record.id)
      }
      // A successful server write can remove the card before the reply
      // arrives. A retry or an edited copy must remain reachable locally.
      for id in try queue.ids() where !handled.contains(id) {
        let card: TaskSuggestion
        let phase: Phase
        if case .comparison(let draft) = try queue.status(id) {
          card = try queue.store.sharedReviewCard(id: id, revision: id, reason: "", draft: draft, savedCopy: true)
          phase = .savedEdits
        } else if let local = try queue.staged(id), let draft = local.draft {
          card = try queue.store.sharedReviewCard(id: id, revision: local.target.revision, reason: "", draft: draft)
          phase = try queue.status(id) == .queued ? .queued : .confirming
        } else {
          continue
        }
        items.append(Item(card: card, phase: phase))
      }
      return Update(items: items, result: result, addedTask: added)
    }

    /// A silent push only reads. It cannot replay an interrupted decision.
    public func discover() async throws -> Update {
      guard !working else { throw ProposalCheckpointError.changed }
      working = true
      defer { working = false }
      try await reload()
      return try page(.refreshed)
    }

    /// Foreground recovery checks server results before retrying. A network
    /// error on one receipt should not hide the other actionable cards.
    public func refresh() async throws -> Update {
      guard !working else { throw ProposalCheckpointError.changed }
      working = true
      defer { working = false }
      try await reload()
      var added = false
      var recovered: [String: Result] = [:]
      for id in try queue.ids() {
        guard let request = try queue.staged(id) else { continue }
        do {
          // A duplicate detected on activation must not silently cancel
          // an edited choice. Keep it queued for an interactive retry.
          switch try await queue.resume(id) {
          case .resolved(let state):
            cards.removeAll { $0.record.id == id }
            if case .added = state { added = true }
            recovered[request.target.revision.uuidString.lowercased()] = try result(state, for: request.target)
          case .expired: cards.removeAll { $0.record.id == id }
          case .replaced: try await reload()
          }
        } catch ProposalCommitError.accountChanged {
          throw ProposalCommitError.accountChanged
        } catch { continue }
      }
      var update = try page(.refreshed, added: added)
      update.recovered = recovered
      return update
    }

    public func allowsQuickAction(_ item: Item) -> Bool {
      guard item.phase == .ready, let offered = item.created, let expiry = item.expires, expiry > Date(),
        let proposal = item.card.proposal
      else { return false }
      return (try? queue.store.canQuickAdd(proposal, offeredAt: offered)) == true
    }

    public func perform(_ action: Action, on card: TaskSuggestion) async throws -> Update {
      guard !working, let id = UUID(uuidString: card.reviewID) else { throw ProposalCheckpointError.changed }
      working = true
      defer { working = false }
      guard
        let item = try page(.refreshed).items.first(where: {
          $0.card.id == card.id && $0.card.reviewID == card.reviewID
        })
      else { return try page(.changed) }
      switch action {
      case .cancel:
        guard item.phase == .queued else { throw ProposalCheckpointError.changed }
        try queue.cancel(id)
        return try page(.refreshed)
      case .discardEdits:
        guard item.phase == .savedEdits else { throw ProposalCheckpointError.changed }
        try queue.discardComparison(id)
        return try page(.refreshed)
      case .retry:
        guard item.phase == .queued || item.phase == .confirming else { throw ProposalCheckpointError.changed }
      case .quickAdd, .quickDismiss, .decide:
        let decision: TaskSuggestionDecision
        if case .decide(let choice) = action {
          decision = choice
        } else {
          // Recheck the current item, never a title supplied in a notification.
          guard allowsQuickAction(item) else { return try page(.changed) }
          if case .quickAdd = action { decision = .accept } else { decision = .dismiss }
        }
        guard item.phase == .ready, let view = cards.first(where: { $0.record.id == id }),
          view.record.revision.uuidString.lowercased() == card.id
        else { return try page(.changed) }
        let choice: ProposalChange.Choice
        switch decision {
        case .accept: choice = .add()
        case .edited(let edits): choice = .add(edited: edits)
        case .addSeparately(let edits, let match): choice = .add(edited: edits, confirming: match)
        case .dismiss: choice = .dismiss
        case .applyDeadline: throw ProposalCommitError.unsupported
        }
        do { try queue.enqueue(choice, reviewing: view) } catch let match as TaskSuggestionMatch {
          return try page(.compare(match))
        }
      }
      return try await finish(id)
    }

    private func result(_ state: ProposalRecord.State, for target: ProposalRecord) throws -> Result {
      switch state {
      case .added: return state == target.state ? .resolved : .addedElsewhere
      case .dismissed: return state == target.state ? .resolved : .dismissedElsewhere
      case .withdrawn: return .withdrawn
      case .pending: throw ProposalCommitError.incomplete
      }
    }

    private func finish(_ id: UUID) async throws -> Update {
      guard let requested = try queue.staged(id) else { throw ProposalCheckpointError.changed }
      let outcome: ProposalDecisionQueue.Outcome
      do { outcome = try await queue.resume(id) } catch ProposalCommitError.accountChanged {
        throw ProposalCommitError.accountChanged
      } catch let match as TaskSuggestionMatch {
        if try queue.status(id) == .queued {
          guard cards.contains(where: { $0.record.id == id && $0.record.revision == requested.target.revision })
          else { return try page(.waiting) }
          try queue.cancel(id)
          return try page(.compare(match))
        }
        return try page(.waiting)
      } catch {
        guard try queue.staged(id) != nil else { throw error }
        return try page(.waiting)
      }
      cards.removeAll { $0.record.id == id }
      switch outcome {
      case .resolved(let state):
        let result = try result(state, for: requested.target)
        if case .added = state { return try page(result, added: true) }
        return try page(result)
      case .replaced:
        do { try await reload() } catch ProposalCommitError.accountChanged {
          throw ProposalCommitError.accountChanged
        } catch { /* Show saved edits even when the replacement download failed. */  }
        return try page(.changed)
      case .expired: return try page(.changed)
      }
    }
  }

  private actor ReviewInbox {
    let zone: CloudKitProposalZone
    var last: CloudKitProposalZone.Inbox?
    init(zone: CloudKitProposalZone) { self.zone = zone }
    func pending() async throws -> [ProposalSnapshot] {
      let next = try await zone.inbox(after: last)
      last = next
      return next.pending
    }
  }
#endif
