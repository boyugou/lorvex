#if DEBUG
  import CryptoKit
  import Foundation
  import LorvexCore
  import LorvexSync

  /// Local state only. An attempt survives termination without copying the
  /// source Mac's ledger, assistant reference, capture text or rationale.
  struct ProposalDecisionQueue: Sendable {
    let commit: ProposalCommit
    let store: SwiftLorvexCoreService
    /// The caller retains this across launches, rotating on each new opt-in.
    let sharingID: UUID
    var receiver: ProposalReceiver? = nil

    var scope: String {
      CloudSyncEnvelopeRecord.recordName(
        entityType: "proposal-queue",
        entityId: commit.zone.scope + ":" + sharingID.uuidString)
    }

    enum Status: Equatable {
      case queued, sending, comparison(SharedTaskDraft)
    }

    enum Outcome: Equatable {
      case resolved(ProposalRecord.State)
      case replaced
      case expired
    }

    private struct Attempt: Codable {
      let operation: UUID
      let sourceGeneration: UUID?
      let tag: String
      let terminal: ProposalRecord
      let batch: [SyncEnvelope]
      let draft: SharedTaskDraft?
      let confirmed: TaskSuggestionMatch?
      let edited: Bool

      func validate(_ id: UUID) throws {
        try terminal.validate()
        guard terminal.id == id, !tag.isEmpty else { throw ProposalCheckpointError.invalid }
        switch terminal.state {
        case .pending: throw ProposalCheckpointError.invalid
        case .dismissed, .withdrawn:
          guard batch.isEmpty, draft == nil, confirmed == nil, !edited else { throw ProposalCheckpointError.invalid }
        case .added(let task, let keys):
          guard let draft else { throw ProposalCheckpointError.invalid }
          let proposal = try draft.proposal()
          guard batch.filter({ $0.entityType == .task }).map(\.entityId) == [task],
            batch.count == keys.count,
            batch.filter({ $0.entityType == .taskChecklistItem }).count == proposal.checklist.count,
            batch.filter({ $0.entityType == .taskReminder }).count == proposal.reminders.count,
            batch.allSatisfy({ $0.operation == .upsert }),
            Set(
              batch.map({
                CloudSyncEnvelopeRecord.recordName(
                  entityType: $0.entityType.asString, entityId: $0.entityId)
              })) == Set(keys)
          else { throw ProposalCheckpointError.invalid }
          for item in batch { try item.validate().get() }
        }
      }
    }

    private enum Entry: Codable {
      case queued(Attempt)
      case sending(Attempt)
      case comparison(SharedTaskDraft)
    }

    // Bind the receipt to its key so a damaged or misplaced row is never
    // treated as consent. This digest detects corruption, not hostile writers.
    private struct Stored: Codable {
      let bytes: Data
      let digest: Data
    }

    private func digest(_ data: Data, id: UUID) -> Data {
      Data(SHA256.hash(data: Data((scope + id.uuidString).utf8) + data))
    }

    private func receipt(_ entry: Entry, id: UUID) throws -> ProposalCheckpoint {
      let data = try JSONEncoder().encode(entry)
      let item = Stored(bytes: data, digest: digest(data, id: id))
      return try ProposalCheckpoint(
        scope: scope, id: id, value: String(decoding: JSONEncoder().encode(item), as: UTF8.self))
    }

    private func decode(_ row: ProposalCheckpoint) throws -> Entry {
      let stored = try JSONDecoder().decode(Stored.self, from: Data(row.value.utf8))
      guard stored.digest == digest(stored.bytes, id: row.id) else { throw ProposalCheckpointError.invalid }
      let entry = try JSONDecoder().decode(Entry.self, from: stored.bytes)
      switch entry {
      case .queued(let attempt), .sending(let attempt): try attempt.validate(row.id)
      case .comparison(let draft): _ = try draft.proposal()
      }
      return entry
    }

    func ids() throws -> [UUID] { try store.checkpointIDs(scope: scope) }

    /// The UI may retry the stored operation, never rebuild it from an
    /// updated remote card. Include enough local state to show edited work.
    func staged(_ id: UUID) throws -> (target: ProposalRecord, draft: SharedTaskDraft?)? {
      guard let row = try store.checkpoint(scope: scope, id: id) else { return nil }
      switch try decode(row) {
      case .queued(let item), .sending(let item): return (item.terminal, item.draft)
      case .comparison: return nil
      }
    }

    func status(_ id: UUID) throws -> Status? {
      guard let row = try store.checkpoint(scope: scope, id: id) else { return nil }
      switch try decode(row) {
      case .queued: return .queued
      case .sending: return .sending
      case .comparison(let draft): return .comparison(draft)
      }
    }

    /// No network needed. The UI may acknowledge "queued" only on return.
    func enqueue(
      _ choice: ProposalChange.Choice, reviewing view: ProposalSnapshot, sourceGeneration: UUID? = nil
    ) throws {
      guard view.scope == commit.zone.scope else { throw ProposalCommitError.accountChanged }
      let change = try ProposalChange.decide(choice, reviewing: view, in: store)
      guard case .pending(_, let original) = view.record.state else { throw ProposalCommitError.changed }
      var draft: SharedTaskDraft?
      var confirmed: TaskSuggestionMatch?
      if case .add(let edits, let match) = choice {
        draft = try edits.map(SharedTaskDraft.init) ?? original
        confirmed = match
      }
      let attempt = Attempt(
        operation: UUID(), sourceGeneration: sourceGeneration,
        tag: view.tag, terminal: change.record, batch: change.entities, draft: draft, confirmed: confirmed,
        edited: draft != nil && draft != original)
      let id = view.record.id
      try attempt.validate(id)
      try store.stageDecision(receipt(.queued(attempt), id: id), receiver: receiver)
    }

    /// Cancellation is safe only until a sender claims this exact row.
    func cancel(_ id: UUID) throws {
      guard let row = try store.checkpoint(scope: scope, id: id), case .queued = try decode(row)
      else { throw ProposalCheckpointError.changed }
      try store.advanceDecision(row, to: nil)
    }

    func discardComparison(_ id: UUID) throws {
      guard let row = try store.checkpoint(scope: scope, id: id), case .comparison = try decode(row)
      else { throw ProposalCheckpointError.changed }
      try store.advanceDecision(row, to: nil)
    }

    func revoke() throws { try store.forgetDecisions(scope: scope) }

    /// Retry one ID at a time. Always read first. If the server already
    /// committed, neither a new task ID nor a fresh local validation can
    /// invalidate that result, even if the reminder has since elapsed.
    func resume(_ id: UUID) async throws -> Outcome {
      guard var row = try store.checkpoint(scope: scope, id: id) else { throw ProposalCheckpointError.changed }
      let entry = try decode(row)
      let attempt: Attempt
      switch entry {
      case .queued(let request), .sending(let request): attempt = request
      case .comparison: throw ProposalCheckpointError.changed
      }
      guard var current = try await commit.zone.fetch(id) else { throw ProposalCommitError.incomplete }
      guard current.scope == commit.zone.scope, current.record.id == id else {
        throw ProposalCommitError.accountChanged
      }
      try current.record.validate()
      let target = attempt.terminal
      let comparison = try attempt.edited ? attempt.draft.map { try receipt(.comparison($0), id: id) } : nil
      if case .pending = current.record.state {
        guard current.tag == attempt.tag, current.record.revision == target.revision,
          current.record.created == target.created, current.record.expires == target.expires
        else {
          try store.advanceDecision(row, to: comparison)
          return .replaced
        }
        guard target.expires > Date() else {
          try store.advanceDecision(row, to: comparison)
          return .expired
        }
        // Recheck a changed list, new matching task, dependencies and
        // elapsed reminders. Submit only the originally reserved batch.
        if let draft = attempt.draft {
          _ = try store.prepareSharedTask(draft, offeredAt: target.created, confirming: attempt.confirmed)
        }
        if case .queued = entry {
          let claimed = try receipt(.sending(attempt), id: id)
          try store.advanceDecision(row, to: claimed)
          row = claimed
        } else {
          guard try store.checkpoint(scope: scope, id: id)?.value == row.value else {
            throw ProposalCheckpointError.changed
          }
        }
        // The helper may have revised or withdrawn the source card while
        // this Mac was offline. Never act on an older pending cloud copy.
        if let generation = attempt.sourceGeneration {
          guard generation == sharingID, let sharing = try store.proposalSource(),
            sharing.generation == generation, sharing.scope == commit.zone.scope,
            let local = try store.publications(scope: sharing.scope).first(where: {
              $0.sharing == sharing && $0.id == id.uuidString.lowercased()
            }), try ProposalRecord(publication: local) == current.record
          else {
            try store.advanceDecision(row, to: comparison)
            return .replaced
          }
        }
        let change = ProposalChange(expected: current, record: target, entities: attempt.batch)
        current = try await commit.send(change)
      }
      guard current.record.id == id, current.scope == commit.zone.scope else {
        throw ProposalCommitError.accountChanged
      }
      try current.record.validate()
      guard case .pending = current.record.state else {
        let batch = try await commit.validatedBatch(for: current.record.state)
        try store.advanceDecision(row, to: current.record == target ? nil : comparison, applying: batch)
        return .resolved(current.record.state)
      }
      throw ProposalCommitError.incomplete
    }
  }
#endif
