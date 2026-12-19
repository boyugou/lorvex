import Foundation
import GRDB

#if DEBUG
  extension TaskSuggestionRepo {
    /// The source app owns the opt-in. The helper only reads this opaque
    /// binding inside the write transaction that created a *new* suggestion.
    public struct Sharing: Codable, Sendable, Equatable {
      public let scope: String
      public let generation: UUID
    }

    public struct Publication: Codable, Sendable, Equatable {
      public let sharing: Sharing
      public let id: String
      public internal(set) var revision: String
      public let created: Date
      public let expires: Date
      public internal(set) var card: Card?
      public internal(set) var published: Bool
    }

    /// A downgraded client may rewrite or prune the local cache at any
    /// time. It must not be able to erase a publication or its cleanup
    /// receipt. Keep source ownership and the complete rows together.
    private struct Journal: Codable {
      let version: Int
      let grant: Sharing?
      let entries: [Seen]

      func validate() throws {
        guard version == 2, grant?.scope.isEmpty != true, entries.count <= 90 else {
          throw StoreError.validation("Unsupported proposal journal.")
        }
        var identities = Set<UUID>()
        for row in entries {
          guard let intent = row.publication, row.pending == nil,
            let id = UUID(uuidString: intent.id), identities.insert(id).inserted,
            UUID(uuidString: intent.revision) != nil, intent.created < intent.expires,
            !intent.sharing.scope.isEmpty
          else {
            throw StoreError.validation("Invalid proposal receipt.")
          }
          // Disabled generations can still own outstanding withdrawals.
          if let card = intent.card {
            guard intent.sharing == grant, card.reviewID == intent.id, card.id == intent.revision,
              card.payload != nil, card.targetID == nil
            else {
              throw StoreError.validation("Proposal ownership changed.")
            }
          }
        }
      }
    }

    private static let legacySourceKey = "proposal_source_v1"
    private static let journalKey = "proposal_source_v2"

    private static func value(_ db: Database, key: String) throws -> String? {
      try String.fetchOne(db, sql: "SELECT value FROM device_state WHERE key = ?", arguments: [key])
    }

    private static func journal(_ db: Database) throws -> Journal? {
      guard let raw = try value(db, key: journalKey) else { return nil }
      guard try value(db, key: legacySourceKey) == nil else {
        throw StoreError.validation("Conflicting proposal journals.")
      }
      let saved = try JSONDecoder().decode(Journal.self, from: Data(raw.utf8))
      try saved.validate()
      return saved
    }

    public static func sharing(_ db: Database) throws -> Sharing? {
      if let saved = try journal(db) { return saved.grant }
      guard let raw = try value(db, key: legacySourceKey) else { return nil }
      return try JSONDecoder().decode(Sharing.self, from: Data(raw.utf8))
    }

    /// A reservation has no title, reason, payload, authority or card ID.
    /// Match only that exact shape. A newer local card with a reused
    /// reference must never become a shared offer on upgrade.
    private struct Reservation: Hashable {
      let day: String
      let start: String
      let title: String
      let reference: String

      init(_ row: Seen) {
        day = row.day
        start = row.dayStartUTC
        title = row.titleHash
        reference = row.referenceHash
      }
    }

    static func restoringPublications(_ db: Database, local: [Seen]) throws -> [Seen] {
      guard let saved = try journal(db) else { return local }
      guard !local.contains(where: { $0.publication != nil }) else {
        throw StoreError.validation("Conflicting inline proposal.")
      }
      guard !saved.entries.isEmpty else { return local }
      let reservations = Set(saved.entries.map(Reservation.init))
      return local.filter { row in
        row.pending != nil || row.revisionHash != nil || !reservations.contains(Reservation(row))
      } + saved.entries
    }

    /// Called inside the same immediate transaction as the helper write
    /// or acknowledgement. A failed cache write must roll back both keys.
    static func saveJournal(_ db: Database, rows: [Seen], grant: Sharing?) throws {
      try db.inSavepoint {
        try writeJournal(db, rows: rows, grant: grant)
        return .commit
      }
    }

    private static func writeJournal(_ db: Database, rows: [Seen], grant: Sharing?) throws {
      let entries = rows.filter { $0.publication != nil }
      if grant != nil || !entries.isEmpty {
        let saved = Journal(version: 2, grant: grant, entries: entries)
        try saved.validate()
        let json = String(decoding: try JSONEncoder().encode(saved), as: UTF8.self)
        try db.execute(
          sql:
            "INSERT INTO device_state (key, value) VALUES (?, ?) ON CONFLICT(key) DO UPDATE SET value = excluded.value",
          arguments: [journalKey, json])
      } else {
        try db.execute(sql: "DELETE FROM device_state WHERE key = ?", arguments: [journalKey])
      }
      try db.execute(sql: "DELETE FROM device_state WHERE key = ?", arguments: [legacySourceKey])
      var local = rows
      for i in local.indices where local[i].publication != nil {
        local[i].publication = nil
        local[i].revisionHash = nil
      }
      try saveLocal(db, local)
    }

    public static func startSharing(_ db: Database, scope: String) throws -> Sharing {
      guard !scope.isEmpty else { throw StoreError.validation("Missing proposal scope.") }
      let binding = try sharing(db) ?? Sharing(scope: scope, generation: UUID())
      guard binding.scope == scope else { throw StoreError.validation("Proposal scope changed.") }
      // Upgrade the inline format on explicit reopen, even when unchanged.
      try saveJournal(db, rows: load(db), grant: binding)
      return binding
    }

    public static func routeNewOffer(
      _ db: Database, card: Card, sharing: Sharing, created: Date, expires: Date
    ) throws {
      var rows = try load(db)
      guard card.targetID == nil, card.payload != nil, card.id == card.reviewID,
        created < expires, let index = rows.firstIndex(where: { $0.pending == card }),
        rows[index].publication == nil, try self.sharing(db) == sharing
      else { throw StoreError.validation("Cannot route this suggestion.") }
      rows[index].publication = Publication(
        sharing: sharing, id: card.reviewID, revision: card.id,
        created: created, expires: expires, card: card, published: false)
      rows[index].pending = nil
      try save(db, rows)
    }

    public static func publications(_ db: Database, scope: String) throws -> [Publication] {
      let entries = try journal(db)?.entries ?? load(db)
      return entries.compactMap(\.publication).filter { $0.sharing.scope == scope }
    }

    public static func stopSharing(_ db: Database, sharing: Sharing) throws {
      guard try self.sharing(db) == sharing else { throw StoreError.validation("Proposal scope changed.") }
      var rows = try load(db)
      for i in rows.indices where rows[i].publication?.sharing == sharing {
        rows[i].offered = nil
        rows[i].revisionHash = nil
      }
      try saveJournal(db, rows: rows, grant: nil)
    }

    /// A server decision wins even if the helper revised the card while
    /// the answer travelled back. A pending acknowledgement must instead
    /// refer to the precise revision and cannot undo a withdrawal.
    public static func acknowledge(
      _ db: Database, publication: Publication, terminalDay: String?, expired: Bool = false
    ) throws {
      var rows = try load(db)
      guard
        let index = rows.firstIndex(where: {
          $0.publication?.id == publication.id && $0.publication?.sharing == publication.sharing
        })
      else { throw StoreError.validation("The publication is no longer active.") }
      if expired {
        // Expiry is not a user decision. Do not suppress a new suggestion
        // with the same reference for another month after cleanup.
        guard terminalDay != nil, publication.card == nil, publication.expires <= Date(),
          rows[index].publication == publication
        else { throw StoreError.validation("Invalid expiry receipt.") }
        rows.remove(at: index)
      } else if let terminalDay {
        rows[index].publication = nil
        rows[index].revisionHash = nil
        rows[index].day = terminalDay
      } else {
        guard rows[index].publication?.revision == publication.revision,
          rows[index].publication?.card != nil
        else {
          throw StoreError.validation("The suggestion changed during publication.")
        }
        rows[index].publication?.published = true
      }
      try save(db, rows)
    }
  }
#endif
