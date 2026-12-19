#if DEBUG
  @preconcurrency import CloudKit
  import Foundation
  import LorvexSync

  /// The proof uses an isolated private custom zone only. This type is not
  /// registered with the shipping sync engine or any helper process.
  struct CloudKitProposalZone: ProposalZone {
    static let recordType = "LorvexTaskOffer"
    static let field = "payload"
    // The live development probe borrows an existing encrypted string
    // field inside a disposable zone to avoid modifying container schema.
    // A normal zone must never receive this carrier. Legacy clients would
    // classify it as a malformed task envelope.
    private static let probeType = CloudSyncEnvelopeRecord.recordType
    let database: CKDatabase
    let zoneID: CKRecordZone.ID
    let account: any CloudKitAccountIdentifying
    let accountID: String

    init(
      database: CKDatabase, zone: CKRecordZone, account: any CloudKitAccountIdentifying,
      accountID: String
    ) throws {
      guard database.databaseScope == .private, zone.capabilities.contains(.atomic),
        zone.zoneID.zoneName.hasPrefix("LorvexProposalQA-"), !accountID.isEmpty
      else { throw ProposalCommitError.unsupported }
      self.database = database
      self.zoneID = zone.zoneID
      self.account = account
      self.accountID = accountID
    }

    static func scope(accountID: String, zoneID: CKRecordZone.ID) -> String {
      CloudSyncEnvelopeRecord.recordName(entityType: "proposal-zone", entityId: "\(accountID):\(zoneID.zoneName)")
    }

    var scope: String { Self.scope(accountID: accountID, zoneID: zoneID) }

    func checkAccount() async throws {
      guard await account.currentAccountIdentifier() == accountID else { throw ProposalCommitError.accountChanged }
    }

    static func key(_ id: UUID) -> String {
      CloudSyncEnvelopeRecord.recordName(entityType: "proposal", entityId: id.uuidString.lowercased())
    }

    /// A fresh receiver knows the private zone but no proposal IDs. In this
    /// short-lived QA zone the cursor lives exactly as long as its cache.
    /// Never apply these test carriers to the normal synchronization engine.
    struct Inbox {
      fileprivate let scope: String
      fileprivate let token: CKServerChangeToken
      fileprivate let entries: [String: ProposalSnapshot]

      var pending: [ProposalSnapshot] {
        let now = Date()
        return entries.values.filter { $0.record.expires > now }.sorted {
          if $0.record.created != $1.record.created { return $0.record.created < $1.record.created }
          return $0.record.key < $1.record.key
        }
      }
    }

    func inbox(after previous: Inbox? = nil) async throws -> Inbox {
      guard previous == nil || previous?.scope == scope else { throw ProposalCommitError.accountChanged }
      do {
        return try await readPages(after: previous)
      } catch let error as CKError where error.code == .changeTokenExpired && previous != nil {
        return try await readPages(after: nil)
      }
    }

    private func readPages(after previous: Inbox?) async throws -> Inbox {
      var token = previous?.token
      var entries = previous?.entries ?? [:]
      while true {
        try Task.checkCancellation()
        try await checkAccount()
        let page = try await database.recordZoneChanges(inZoneWith: zoneID, since: token, resultsLimit: 3)
        try await checkAccount()
        for (id, change) in page.modificationResultsByID {
          let record = try change.get().record
          guard id.zoneID == zoneID, record.recordID == id else { throw ProposalCommitError.invalidRecord }
          guard record.recordType == Self.probeType,
            record.encryptedValues[CloudSyncEnvelopeRecord.Field.entityType] == nil
          else { continue }
          let value = try snapshot(record)
          if case .pending = value.record.state {
            entries[id.recordName] = value
          } else {
            entries[id.recordName] = nil
          }
        }
        for removal in page.deletions where removal.recordID.zoneID == zoneID {
          entries[removal.recordID.recordName] = nil
        }
        guard page.moreComing else {
          let now = Date()
          return Inbox(scope: scope, token: page.changeToken, entries: entries.filter { $0.value.record.expires > now })
        }
        token = page.changeToken
      }
    }

    private func lookup(_ id: UUID) async throws -> CKRecord? {
      try await checkAccount()
      let key = CKRecord.ID(recordName: Self.key(id), zoneID: zoneID)
      do {
        let record = try await database.record(for: key)
        try await checkAccount()
        return record
      } catch let error as CKError where error.code == .unknownItem {
        return nil
      }
    }

    static func decode(
      _ record: CKRecord, in zone: CKRecordZone.ID, using type: String = recordType
    ) throws -> ProposalRecord {
      guard record.recordType == type, record.recordID.zoneID == zone,
        let text = record.encryptedValues[field] as? String, text.utf8.count <= 256 * 1024
      else { throw ProposalCommitError.invalidRecord }
      let decoded = try JSONDecoder().decode(ProposalRecord.self, from: Data(text.utf8))
      try decoded.validate()
      guard record.recordID.recordName == decoded.key else { throw ProposalCommitError.invalidRecord }
      return decoded
    }

    private func snapshot(_ record: CKRecord) throws -> ProposalSnapshot {
      guard let tag = record.recordChangeTag, !tag.isEmpty else { throw ProposalCommitError.invalidRecord }
      return try ProposalSnapshot(
        record: Self.decode(record, in: zoneID, using: Self.probeType), tag: tag, scope: scope)
    }

    func fetch(_ id: UUID) async throws -> ProposalSnapshot? {
      try await lookup(id).map(snapshot)
    }

    /// Write only the allowlisted payload. Updating the fetched CKRecord
    /// carries its server change tag into the conditional save.
    static func records(
      for change: ProposalChange, updating prior: CKRecord?, in zone: CKRecordZone.ID, using type: String = recordType
    ) throws -> [CKRecord] {
      let key = CKRecord.ID(recordName: change.record.key, zoneID: zone)
      let record = prior ?? CKRecord(recordType: type, recordID: key)
      guard record.recordType == type, record.recordID == key else { throw ProposalCommitError.invalidRecord }
      let payload = try JSONEncoder().encode(change.record)
      guard payload.count <= 256 * 1024 else { throw ProposalCommitError.unsupported }
      record.encryptedValues[field] = String(decoding: payload, as: UTF8.self)
      return [record] + change.entities.map { CloudSyncEnvelopeRecord.makeRecord($0, zoneID: zone) }
    }

    func saveAtomically(_ change: ProposalChange) async throws {
      try await saveAtomically(change, afterRead: {})
    }

    /// The development probe can place a competing write precisely between
    /// fetching the server record and submitting its original change tag.
    func saveAtomically(
      _ change: ProposalChange, afterRead: @Sendable () async throws -> Void
    ) async throws {
      let existing = try await lookup(change.record.id)
      try change.check(current: existing.map(snapshot), now: Date())
      let records = try Self.records(for: change, updating: existing, in: zoneID, using: Self.probeType)
      try await afterRead()
      try await checkAccount()
      try change.checkLifetime(now: Date())
      let result = try await database.modifyRecords(
        saving: records, deleting: [], savePolicy: .ifServerRecordUnchanged, atomically: true)
      try await checkAccount()
      for record in records {
        guard let saved = result.saveResults[record.recordID] else { throw ProposalCommitError.incomplete }
        _ = try saved.get()
      }
    }

    func fetchEntities(_ keys: [String]) async throws -> [SyncEnvelope] {
      try await checkAccount()
      let ids = keys.map { CKRecord.ID(recordName: $0, zoneID: zoneID) }
      let results = try await database.records(for: ids)
      try await checkAccount()
      return try ids.map { id in
        guard let result = results[id], let entity = try CloudSyncEnvelopeRecord.envelope(from: result.get())
        else { throw ProposalCommitError.incomplete }
        return entity
      }
    }
  }
#endif
