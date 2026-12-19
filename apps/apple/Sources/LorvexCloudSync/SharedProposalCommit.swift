#if DEBUG
  import Foundation
  import LorvexCore
  import LorvexSync

  public enum ProposalCommitError: Error, Equatable {
    case invalidRecord, unsupportedVersion, expired, changed, unsupported, incomplete, accountChanged
  }

  /// A separate encrypted record, never part of the local helper ledger.
  /// A terminal record carries only what an interrupted reader needs to
  /// recover the result. No title, reasoning, notes or assistant receipt.
  struct ProposalRecord: Codable, Equatable, Sendable {
    enum State: Codable, Equatable, Sendable {
      case pending(reason: String, draft: SharedTaskDraft)
      case added(task: String, records: [String])
      case dismissed
      case withdrawn
    }

    let version: Int
    let id: UUID
    let revision: UUID
    let created: Date
    let expires: Date
    let state: State

    init(card: TaskSuggestion, created: Date, expires: Date) throws {
      guard let proposal = card.proposal,
        let id = UUID(uuidString: card.reviewID), let revision = UUID(uuidString: card.id)
      else { throw ProposalCommitError.unsupported }
      self.version = 1
      self.id = id
      self.revision = revision
      self.created = created
      self.expires = expires
      self.state = .pending(reason: card.reason, draft: try SharedTaskDraft(proposal))
      try validate()
    }

    fileprivate init(finishing record: Self, with state: State) {
      version = record.version
      id = record.id
      revision = record.revision
      created = record.created
      expires = record.expires
      self.state = state
    }

    func validate() throws {
      guard version == 1 else { throw ProposalCommitError.unsupportedVersion }
      guard created < expires, expires.timeIntervalSince(created) <= 30 * 86400
      else { throw ProposalCommitError.invalidRecord }
      switch state {
      case .pending(let reason, let draft):
        guard !reason.isEmpty, !reason.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        else { throw ProposalCommitError.invalidRecord }
        _ = try draft.proposal()
      case .added(let task, let keys):
        guard UUID(uuidString: task) != nil, keys.count <= ProposalChange.maxEntities,
          Set(keys).count == keys.count, keys.first == Self.taskKey(task),
          keys.allSatisfy({
            $0.utf8.count == 64 && $0.utf8.allSatisfy { (48...57).contains($0) || (97...102).contains($0) }
          })
        else { throw ProposalCommitError.invalidRecord }
      case .dismissed, .withdrawn: break
      }
    }

    static func taskKey(_ id: String) -> String {
      CloudSyncEnvelopeRecord.recordName(entityType: "task", entityId: id)
    }

    var key: String { CloudKitProposalZone.key(id) }
  }

  /// The snapshot token belongs to the exact review on screen. Refetching
  /// the latest tag must never authorize an earlier Add against a replacement.
  struct ProposalSnapshot: Codable, Sendable {
    let record: ProposalRecord
    let tag: String
    let scope: String
  }

  struct ProposalChange: Sendable {
    // Bound the proof to small batches. Never split a single decision.
    static let maxEntities = 64
    let expected: ProposalSnapshot?
    let record: ProposalRecord
    let entities: [SyncEnvelope]

    static func publish(_ record: ProposalRecord, replacing prior: ProposalSnapshot? = nil) throws -> Self {
      try record.validate()
      guard case .pending = record.state else { throw ProposalCommitError.invalidRecord }
      if let prior {
        guard case .pending = prior.record.state, prior.record.id == record.id,
          prior.record.revision != record.revision, prior.record.created == record.created,
          prior.record.expires == record.expires
        else { throw ProposalCommitError.changed }
      }
      return Self(expected: prior, record: record, entities: [])
    }

    enum Choice: Sendable {
      case add(edited: TaskProposal? = nil, confirming: TaskSuggestionMatch? = nil)
      case dismiss
      case withdraw
    }

    static func decide(
      _ choice: Choice, reviewing snapshot: ProposalSnapshot, in store: SwiftLorvexCoreService
    ) throws -> Self {
      let prior = snapshot.record
      try prior.validate()
      guard case .pending(_, let draft) = prior.state else { throw ProposalCommitError.changed }
      if prior.expires <= Date() {
        guard case .withdraw = choice else { throw ProposalCommitError.expired }
      }
      let state: ProposalRecord.State
      var entities: [SyncEnvelope] = []
      switch choice {
      case .dismiss: state = .dismissed
      case .withdraw: state = .withdrawn
      case .add(let edits, let match):
        entities = try store.prepareSharedTask(
          edits.map(SharedTaskDraft.init) ?? draft, offeredAt: prior.created, confirming: match)
        guard let task = entities.first(where: { $0.entityType == .task }),
          entities.count <= maxEntities,
          entities.reduce(0, { $0 + $1.payload.utf8.count }) <= 512 * 1024
        else { throw ProposalCommitError.unsupported }
        let keys = entities.filter { $0.entityType != .task }.map {
          CloudSyncEnvelopeRecord.recordName(entityType: $0.entityType.asString, entityId: $0.entityId)
        }
        state = .added(task: task.entityId, records: [ProposalRecord.taskKey(task.entityId)] + keys)
      }
      let terminal = ProposalRecord(finishing: prior, with: state)
      try terminal.validate()
      return Self(expected: snapshot, record: terminal, entities: entities)
    }

    init(expected: ProposalSnapshot?, record: ProposalRecord, entities: [SyncEnvelope]) {
      self.expected = expected
      self.record = record
      self.entities = entities
    }

    /// Only a bodyless fence can be sent after expiry. It must not carry
    /// any task writes or replace a terminal decision, even with a fresh tag.
    func checkLifetime(now: Date) throws {
      if case .withdrawn = record.state {
        guard entities.isEmpty else { throw ProposalCommitError.invalidRecord }
        if let prior = expected {
          guard case .pending = prior.record.state,
            record == ProposalRecord(finishing: prior.record, with: .withdrawn)
          else { throw ProposalCommitError.changed }
        }
      } else if record.expires <= now {
        throw ProposalCommitError.expired
      }
    }

    func check(current: ProposalSnapshot?, now: Date) throws {
      try checkLifetime(now: now)
      switch (expected, current) {
      case (nil, nil): return
      case (.some(let prior), .some(let latest)):
        guard !prior.tag.isEmpty, prior.tag == latest.tag, prior.scope == latest.scope, prior.record == latest.record
        else { throw ProposalCommitError.changed }
      default: throw ProposalCommitError.changed
      }
    }
  }

  protocol ProposalZone: Sendable {
    /// Bound to the account and private zone. No raw account ID in local keys.
    var scope: String { get }
    func fetch(_ id: UUID) async throws -> ProposalSnapshot?
    func saveAtomically(_ change: ProposalChange) async throws
    func fetchEntities(_ keys: [String]) async throws -> [SyncEnvelope]
  }

  struct ProposalCommit: Sendable {
    let zone: any ProposalZone

    /// Read after an ambiguous save, including a partial failure at the
    /// client. If the original is still pending, surface the failure. Never
    /// turn a timeout into a second local task or silently approve a revision.
    func send(_ change: ProposalChange) async throws -> ProposalSnapshot {
      do {
        try await zone.saveAtomically(change)
      } catch {
        guard let current = try await zone.fetch(change.record.id) else { throw error }
        if current.record == change.record { return current }
        if case .pending = current.record.state {
          if current.tag == change.expected?.tag { throw error }
          throw ProposalCommitError.changed
        }
        guard current.record.revision == change.record.revision else { throw ProposalCommitError.changed }
        return current
      }
      guard let saved = try await zone.fetch(change.record.id),
        saved.record.revision == change.record.revision
      else { throw ProposalCommitError.changed }
      if case .pending = saved.record.state, saved.record != change.record { throw ProposalCommitError.changed }
      return saved
    }

    func validatedBatch(for state: ProposalRecord.State) async throws -> [SyncEnvelope] {
      guard case .added(_, let keys) = state else { return [] }
      let entities = try await zone.fetchEntities(keys)
      guard
        entities.map({
          CloudSyncEnvelopeRecord.recordName(entityType: $0.entityType.asString, entityId: $0.entityId)
        }) == keys
      else { throw ProposalCommitError.incomplete }
      return entities
    }

    /// Also the restart path. Fetch current server envelopes, even if this
    /// device prepared a losing candidate with different child identities.
    @discardableResult
    func reconcile(_ id: UUID, in store: SwiftLorvexCoreService) async throws -> ProposalRecord.State {
      guard let snapshot = try await zone.fetch(id) else { throw ProposalCommitError.incomplete }
      try snapshot.record.validate()
      let state = snapshot.record.state
      if case .added = state {
        let entities = try await validatedBatch(for: state)
        let report = try store.applyInbound(entities, undecodable: 0)
        guard report.deferred == 0, report.undecodable == 0, report.deferredUnknownType == 0
        else { throw ProposalCommitError.incomplete }
      }
      return state
    }
  }
#endif
