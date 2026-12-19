#if DEBUG && (os(macOS) || (os(iOS) && LORVEX_PROPOSAL_QA))
  @preconcurrency import CloudKit
  import Foundation
  import LorvexCore
  import LorvexSync
  #if os(macOS)
    import Security
  #endif

  /// Both signed clients independently check the persisted result, including
  /// the child records, after receiving the terminal decision.
  public enum EditedProposalSample {
    public static func verify(_ task: LorvexTask) throws {
      let day = LorvexDateFormatters.utcMidnight(ofDayKey: "2038-01-06")
      guard task.title == "Send studio notes", task.plannedDate == day, task.dueDate == day,
        task.plannedTime == 900..<925,
        task.recurrence == TaskRecurrenceRule(freq: .weekly, interval: 1, byDay: ["WE"]),
        task.checklistItems.map(\.text) == ["Check dates"],
        task.reminders.map(\.reminderAt) == ["2038-01-06T14:45:00.000Z"]
      else { throw ProposalCommitError.incomplete }
      print("Verified the weekly series, new time, retained step and replacement reminder.")
    }
  }

  /// A second installation knows only a pairing UUID, never the source
  /// database or a CKRecord. Its data lives outside the App Group.
  public struct DevelopmentProposalReceiver: Sendable {
    public let run: UUID
    public let store: SwiftLorvexCoreService

    public init(run: UUID) throws {
      self.run = run
      let root = try FileManager.default.url(
        for: .cachesDirectory, in: .userDomainMask,
        appropriateFor: nil, create: true)
      let directory = root.appendingPathComponent("ProposalQA").appendingPathComponent(run.uuidString)
      try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
      store = SwiftLorvexCoreService(
        databasePath: directory.appendingPathComponent("inbox.sqlite").path,
        writeInitiatorDefault: SwiftLorvexCoreService.ChangelogInitiator.user)
    }

    /// Explicit initial pairing only. Restoring a session never calls this.
    public func pair(alerts: ProposalReceiver.Alerts) async throws {
      guard try store.proposalReceiver() == nil else { throw ProposalCheckpointError.changed }
      let zone = try await Self.resolve(run: run, expected: nil)
      try Task.checkCancellation()
      _ = try store.enableProposalReceiver(scope: zone.scope, alerts: alerts)
    }

    /// Remain synchronous for a background launch: the first actual request
    /// authenticates inside the existing wake budget, after ticket validation.
    public func reopen() throws -> SharedSuggestionReview? {
      guard let receiver = try store.proposalReceiver() else { return nil }
      let connection = Connection(run: run, scope: receiver.scope)
      return try SharedSuggestionReview.reopen(zone: connection, store: store) {
        try await connection.pending()
      }
    }

    /// Reject a different account before even asking its database about
    /// the previous person's zone. Only the Mac creates the zone.
    static func destination(run: UUID, account: String, expected: String?) throws -> CKRecordZone.ID {
      let id = CKRecordZone.ID(zoneName: "LorvexProposalQA-" + run.uuidString, ownerName: CKCurrentUserDefaultName)
      guard !account.isEmpty, expected == nil || expected == CloudKitProposalZone.scope(accountID: account, zoneID: id)
      else { throw ProposalCommitError.accountChanged }
      return id
    }

    private static func resolve(run: UUID, expected: String?) async throws -> CloudKitProposalZone {
      #if os(macOS)
        guard let task = SecTaskCreateFromSelf(nil),
          SecTaskCopyValueForEntitlement(
            task, "com.apple.developer.icloud-container-environment" as CFString,
            nil) as? String == "Development"
        else { throw ProposalCommitError.unsupported }
      #endif
      let identity = CloudKitUserRecordAccountIdentifier()
      guard let account = await identity.currentAccountIdentifier() else { throw ProposalCommitError.accountChanged }
      let id = try destination(run: run, account: account, expected: expected)
      let database = CKContainer(identifier: LorvexProductMetadata.cloudKitContainerIdentifier).privateCloudDatabase
      let existing: CKRecordZone
      do {
        existing = try await database.recordZone(for: id)
      } catch let error as CKError {
        guard expected == nil else { throw error }
        throw NSError(domain: "ProposalZoneLookup", code: error.code.rawValue)
      }
      guard existing.zoneID == id else { throw ProposalCommitError.invalidRecord }
      let zone = try CloudKitProposalZone(database: database, zone: existing, account: identity, accountID: account)
      do {
        try await zone.verifyWakeSubscription()
      } catch let error as CKError {
        guard expected == nil else { throw error }
        throw NSError(domain: "ProposalSubscription", code: error.code.rawValue)
      }
      return zone
    }

    private actor Connection: ProposalZone {
      let run: UUID
      nonisolated let scope: String
      private var verified: CloudKitProposalZone?
      private var inbox: CloudKitProposalZone.Inbox?

      init(run: UUID, scope: String) {
        self.run = run
        self.scope = scope
      }

      private func transport() async throws -> CloudKitProposalZone {
        if let verified { return verified }
        let zone = try await DevelopmentProposalReceiver.resolve(run: run, expected: scope)
        try Task.checkCancellation()
        verified = zone
        return zone
      }

      func pending() async throws -> [ProposalSnapshot] {
        let page = try await transport().inbox(after: inbox)
        try Task.checkCancellation()
        inbox = page
        return page.pending
      }

      func fetch(_ id: UUID) async throws -> ProposalSnapshot? {
        try await transport().fetch(id)
      }

      func saveAtomically(_ change: ProposalChange) async throws {
        try await transport().saveAtomically(change)
      }

      func fetchEntities(_ keys: [String]) async throws -> [SyncEnvelope] {
        try await transport().fetchEntities(keys)
      }
    }
  }
#endif
