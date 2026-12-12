#if DEBUG && targetEnvironment(simulator)
  import Foundation
  import LorvexCore
  import LorvexSync

  extension SharedSuggestionReview {
    /// Hold the first publication until the simulator goes to the background.
    public static func alertPreview(store: SwiftLorvexCoreService) async throws
      -> (SharedSuggestionReview, @Sendable () async throws -> Void)
    {
      let source = try SwiftLorvexCoreService.inMemory()
      let zone = PreviewZone()
      _ = try source.enableProposalSource(scope: zone.scope)
      _ = try await source.proposeTaskForMcp(draft: .init(title: "Collect the print samples"),
        reason: "The studio confirmed the proofs are ready.", reference: "sample-prints")
      let publisher = ProposalPublisher(commit: .init(zone: zone), store: source)
      let session = SharedSuggestionReview(
        queue: .init(commit: .init(zone: zone), store: store, sharingID: UUID()),
        read: { await zone.pending() })
      return (session, {
        for item in try publisher.publications() { _ = try await publisher.refresh(item) }
      })
    }

    /// A disposable single-offer server. Use the real publisher, decision
    /// journal and inbound apply without any simulator iCloud account.
    public static func preview(store: SwiftLorvexCoreService, interrupt: Bool) async throws -> SharedSuggestionReview {
      let source = try SwiftLorvexCoreService.inMemory()
      let zone = PreviewZone()
      _ = try source.enableProposalSource(scope: zone.scope)
      _ = try await source.proposeTaskForMcp(
        draft: .init(title: "Prepare the weekly studio brief", estimatedMinutes: 25,
          dueDate: LorvexDateFormatters.utcMidnight(ofDayKey: "2038-01-06"),
          recurrence: .init(freq: .weekly, byDay: ["WE"])),
        checklist: ["Choose three highlights", "Include a link to the prototype"],
        reason: "The studio meets every Thursday. A short brief on Wednesday gives everyone time to read it.",
        reference: "sample-brief")
      let publisher = ProposalPublisher(commit: .init(zone: zone), store: source)
      for publication in try publisher.publications() { _ = try await publisher.refresh(publication) }
      if interrupt { await zone.interruptNextFetch() }
      return SharedSuggestionReview(
        queue: .init(commit: .init(zone: zone), store: store, sharingID: UUID()),
        read: { await zone.pending() })
    }
  }

  private actor PreviewZone: ProposalZone {
    let scope = "simulator"
    private var view: ProposalSnapshot?
    private var entities: [SyncEnvelope] = []
    private var interrupt = false

    func pending() -> [ProposalSnapshot] {
      guard let view, case .pending = view.record.state else { return [] }
      return [view]
    }

    func interruptNextFetch() { interrupt = true }

    func fetch(_ id: UUID) throws -> ProposalSnapshot? {
      if interrupt {
        interrupt = false
        throw URLError(.notConnectedToInternet)
      }
      return view?.record.id == id ? view : nil
    }

    func saveAtomically(_ change: ProposalChange) throws {
      try change.check(current: view, now: Date())
      view = ProposalSnapshot(record: change.record, tag: UUID().uuidString, scope: scope)
      entities = change.entities
    }

    func fetchEntities(_ keys: [String]) throws -> [SyncEnvelope] {
      try keys.map { key in
        guard let entity = entities.first(where: {
          CloudSyncEnvelopeRecord.recordName(entityType: $0.entityType.asString, entityId: $0.entityId) == key
        }) else { throw ProposalCommitError.incomplete }
        return entity
      }
    }
  }
#endif
