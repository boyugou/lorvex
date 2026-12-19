#if DEBUG && (targetEnvironment(simulator) || (os(iOS) && LORVEX_PROPOSAL_QA))
  import Foundation
  import LorvexCore
  import LorvexSync

  extension SharedSuggestionReview {
    /// Synthetic fixture parsed by CKNotification. Real pushes
    /// never supply a task, decision, zone or account to the receiver.
    public static var previewWake: [String: Any] {
      [
        "aps": ["content-available": 1],
        "ck": [
          "ce": 2, "cid": LorvexProductMetadata.cloudKitContainerIdentifier,
          "nid": UUID().uuidString, "ckuserid": "_0123456789abcdef0123456789abcdef",
          "fet": [
            "dbs": 1, "sid": ProposalZoneWake.identifier(scope: PreviewZone.alertScope),
            "zid": "LorvexProposalQA-Sample", "zoid": "_defaultOwner",
          ],
        ] as [String: Any],
      ]
    }

    public static func isLocalSample(_ receiver: ProposalReceiver?) -> Bool {
      receiver?.scope == PreviewZone.alertScope
    }

    /// Hold the first publication until the receiver goes to the background.
    public static func alertPreview(store: SwiftLorvexCoreService) async throws
      -> (SharedSuggestionReview, @Sendable () async throws -> Void)
    {
      let source = try SwiftLorvexCoreService.inMemory()
      let receiver = try store.enableProposalReceiver(scope: PreviewZone.alertScope, alerts: .titles)
      let zone = try PreviewZone(generation: receiver.generation, create: true)
      _ = try source.enableProposalSource(scope: zone.scope)
      _ = try await source.proposeTaskForMcp(
        draft: .init(title: "Collect the print samples"),
        reason: "The studio confirmed the proofs are ready.", reference: "sample-prints")
      let publisher = ProposalPublisher(commit: .init(zone: zone), store: source)
      guard let session = try reopen(zone: zone, store: store, read: { await zone.pending() }) else {
        throw ProposalCheckpointError.changed
      }
      return (
        session,
        {
          for item in try publisher.publications() { _ = try await publisher.refresh(item) }
        }
      )
    }

    /// A launch by SpringBoard has none of Xcode's arguments. Require
    /// both the existing receiver and its separate synthetic server.
    public static func reopenPreview(store: SwiftLorvexCoreService) throws -> SharedSuggestionReview? {
      guard let receiver = try store.proposalReceiver(), receiver.scope == PreviewZone.alertScope else { return nil }
      let zone = try PreviewZone(generation: receiver.generation, create: false)
      return try reopen(zone: zone, store: store, read: { await zone.pending() })
    }

    /// A disposable single-offer server. Use the real publisher, decision
    /// journal and inbound apply without any simulator iCloud account.
    public static func preview(store: SwiftLorvexCoreService, interrupt: Bool) async throws -> SharedSuggestionReview {
      let source = try SwiftLorvexCoreService.inMemory()
      let zone = PreviewZone()
      _ = try source.enableProposalSource(scope: zone.scope)
      _ = try await source.proposeTaskForMcp(
        draft: .init(
          title: "Prepare the weekly studio brief", estimatedMinutes: 25,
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
    static let alertScope = SyncRecordName.opaque(entityType: "proposal-simulator", entityId: "notification")
    nonisolated let scope: String
    private struct Server: Codable {
      var view: ProposalSnapshot?
      var entities: [SyncEnvelope] = []
    }
    private let file: URL?
    private var server: Server
    private var view: ProposalSnapshot? { server.view }
    private var entities: [SyncEnvelope] { server.entities }

    init() {
      scope = "simulator"
      file = nil
      server = Server()
    }

    /// Only synthetic sample data lives in this test-only file.
    /// Keep it separate from the receiver and atomically replace the whole
    /// server image so an app kill cannot split a task from its decision.
    init(generation: UUID, create: Bool) throws {
      scope = Self.alertScope
      let directory = try FileManager.default.url(
        for: .cachesDirectory, in: .userDomainMask,
        appropriateFor: nil, create: true)
      let url = directory.appendingPathComponent("offer-simulator-" + generation.uuidString)
      file = url
      if create {
        server = Server()
        try JSONEncoder().encode(server).write(to: url, options: .withoutOverwriting)
      } else {
        let loaded = try JSONDecoder().decode(Server.self, from: Data(contentsOf: url))
        guard loaded.view == nil || loaded.view?.scope == Self.alertScope else { throw ProposalCheckpointError.invalid }
        try loaded.view?.record.validate()
        server = loaded
      }
    }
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
      let next = Server(
        view: ProposalSnapshot(record: change.record, tag: UUID().uuidString, scope: scope),
        entities: change.entities)
      if let file { try JSONEncoder().encode(next).write(to: file, options: .atomic) }
      server = next
    }

    func fetchEntities(_ keys: [String]) throws -> [SyncEnvelope] {
      try keys.map { key in
        guard
          let entity = entities.first(where: {
            CloudSyncEnvelopeRecord.recordName(entityType: $0.entityType.asString, entityId: $0.entityId) == key
          })
        else { throw ProposalCommitError.incomplete }
        return entity
      }
    }
  }
#endif
