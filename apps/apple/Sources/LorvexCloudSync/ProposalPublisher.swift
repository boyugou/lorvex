#if DEBUG
  import Foundation
  import LorvexCore

  extension ProposalRecord {
    init(publication: SourcePublication) throws {
      guard let id = UUID(uuidString: publication.id), let revision = UUID(uuidString: publication.revision)
      else { throw ProposalCommitError.invalidRecord }
      version = 1
      self.id = id
      self.revision = revision
      created = publication.created
      expires = publication.expires
      if let card = publication.card, let draft = try SwiftLorvexCoreService.sharedDraft(publication) {
        state = .pending(reason: card.reason, draft: draft)
      } else {
        state = .withdrawn
      }
      try validate()
    }
  }

  /// Only the source main app drives this. The MCP helper writes local
  /// intent, never CloudKit credentials, records or server tokens.
  struct ProposalPublisher: Sendable {
    let commit: ProposalCommit
    let store: SwiftLorvexCoreService

    func publications() throws -> [SourcePublication] {
      try store.publications(scope: commit.zone.scope)
    }

    private func checkCurrent(_ item: SourcePublication) throws {
      guard item.sharing.scope == commit.zone.scope else { throw ProposalCommitError.accountChanged }
      guard try publications().contains(item) else { throw ProposalCommitError.changed }
      if item.card != nil {
        guard try store.proposalSource() == item.sharing else { throw ProposalCommitError.accountChanged }
      }
    }

    /// Read the server before deciding whether any send is necessary.
    /// A terminal result wins over *any* unsent revision of the same offer.
    /// Never repopulate a missing previously acknowledged server record.
    func refresh(_ original: SourcePublication) async throws -> ProposalSnapshot {
      guard original.sharing.scope == commit.zone.scope else { throw ProposalCommitError.accountChanged }
      let item =
        original.card != nil && original.expires <= Date()
        ? try store.retireExpiredPublication(original) : original
      try checkCurrent(item)
      let desired = try ProposalRecord(publication: item)
      let remote = try await commit.zone.fetch(desired.id)
      try checkCurrent(item)
      let result: ProposalSnapshot
      if let remote {
        try validate(remote, for: desired, allowExpiredPending: desired.state == .withdrawn)
        if case .pending = remote.record.state, remote.record != desired {
          let change: ProposalChange
          if case .withdrawn = desired.state {
            change = try .decide(.withdraw, reviewing: remote, in: store)
          } else {
            change = try .publish(desired, replacing: remote)
          }
          result = try await commit.send(change)
        } else {
          result = remote
        }
      } else {
        guard !item.published else { throw ProposalCommitError.incomplete }
        // Withdrawal before first acknowledgement is ambiguous. A bodyless
        // conditional insert fences any delayed initial publish of this ID.
        let change = ProposalChange(expected: nil, record: desired, entities: [])
        result = try await commit.send(change)
      }
      try validate(result, for: desired)
      if case .pending = result.record.state {
        guard result.record == desired else { throw ProposalCommitError.changed }
        try checkCurrent(item)
        if !item.published { try store.markPublished(item) }
      } else {
        let batch = try await commit.validatedBatch(for: result.record.state)
        try store.finishPublication(
          item, applying: batch,
          expired: item.card == nil && result.record.state == .withdrawn && item.expires <= Date())
      }
      return result
    }

    private func validate(
      _ snapshot: ProposalSnapshot, for desired: ProposalRecord, allowExpiredPending: Bool = false
    ) throws {
      try snapshot.record.validate()
      guard snapshot.scope == commit.zone.scope, snapshot.record.id == desired.id,
        snapshot.record.created == desired.created, snapshot.record.expires == desired.expires,
        !snapshot.tag.isEmpty
      else { throw ProposalCommitError.invalidRecord }
      if !allowExpiredPending, case .pending = snapshot.record.state, snapshot.record.expires <= Date() {
        throw ProposalCommitError.expired
      }
    }

    /// The Mac must use the same conditional decision path as every peer.
    /// A local resolve call cannot see this card, even during a network loss.
    func enqueue(_ choice: ProposalChange.Choice, reviewing view: ProposalSnapshot) throws -> ProposalDecisionQueue {
      guard let source = try publications().first(where: { $0.id == view.record.id.uuidString.lowercased() }),
        source.published, try ProposalRecord(publication: source) == view.record
      else {
        throw ProposalCommitError.changed
      }
      try checkCurrent(source)
      let queue = ProposalDecisionQueue(commit: commit, store: store, sharingID: source.sharing.generation)
      try queue.enqueue(choice, reviewing: view, sourceGeneration: source.sharing.generation)
      return queue
    }
  }
#endif
