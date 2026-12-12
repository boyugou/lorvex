#if DEBUG
  import Foundation
  import LorvexStore
  import LorvexSync
  import LorvexWorkflow

  public typealias ProposalSharing = TaskSuggestionRepo.Sharing
  public typealias SourcePublication = TaskSuggestionRepo.Publication

  extension SwiftLorvexCoreService {
    public func enableProposalSource(scope: String) throws -> ProposalSharing {
      try withStoreCutoverImmediateTransaction { db in try TaskSuggestionRepo.startSharing(db, scope: scope) }
    }

    public func proposalSource() throws -> ProposalSharing? {
      try read { db in try TaskSuggestionRepo.sharing(db) }
    }

    public func disableProposalSource(_ sharing: ProposalSharing) throws {
      try withStoreCutoverImmediateTransaction { db in try TaskSuggestionRepo.stopSharing(db, sharing: sharing) }
    }

    public func publications(scope: String) throws -> [SourcePublication] {
      try read { db in try TaskSuggestionRepo.publications(db, scope: scope) }
    }

    public static func sharedDraft(_ publication: SourcePublication) throws -> SharedTaskDraft? {
      guard let card = publication.card else { return nil }
      guard card.reviewID == publication.id, card.id == publication.revision, card.targetID == nil,
        card.payload != nil else { throw SharedTaskError.invalidDraft }
      return try SharedTaskDraft(proposal(from: card))
    }

    public func markPublished(_ publication: SourcePublication) throws {
      try withStoreCutoverImmediateTransaction { db in
        try TaskSuggestionRepo.acknowledge(db, publication: publication, terminalDay: nil)
      }
    }

    /// Never remove the source receipt before the whole result has arrived.
    /// If the store was replaced while fetching, a missing receipt throws
    /// inside the transaction and prevents the old response from applying.
    public func finishPublication(_ publication: SourcePublication, applying batch: [SyncEnvelope]) throws {
      if batch.isEmpty {
        try withStoreCutoverImmediateTransaction { db in
          try TaskSuggestionRepo.acknowledge(db, publication: publication,
            terminalDay: WorkflowTimezone.todayYmdForConn(db))
        }
      } else {
        _ = try applyInboundAttempt(batch, undecodable: 0) { db, complete in
          guard complete else { throw ProposalCheckpointError.incomplete }
          try TaskSuggestionRepo.acknowledge(db, publication: publication,
            terminalDay: WorkflowTimezone.todayYmdForConn(db))
        }
      }
    }
  }
#endif
