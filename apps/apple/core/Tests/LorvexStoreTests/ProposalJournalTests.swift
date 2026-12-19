#if DEBUG
  import GRDB
  import XCTest
  @testable import LorvexStore

  final class ProposalJournalTests: XCTestCase {
    private typealias Repo = TaskSuggestionRepo
    private let day = "2026-12-12"

    private func text(_ db: Database, _ key: String) throws -> String? {
      try String.fetchOne(db, sql: "SELECT value FROM device_state WHERE key = ?", arguments: [key])
    }

    private func put(_ db: Database, _ key: String, _ value: String) throws {
      try db.execute(sql: "INSERT OR REPLACE INTO device_state (key, value) VALUES (?, ?)", arguments: [key, value])
    }

    private func offer(_ db: Database, reference: String = "proof", replacing: String? = nil) throws -> Repo.Card {
      try XCTUnwrap(
        Repo.offer(
          db, day: day, dayStartUTC: day + "T00:00:00Z", cutoff: day,
          title: replacing == nil ? "Collect the samples" : "Collect new prints",
          reason: "Ready to pick up", reference: reference, payload: Data("sample draft".utf8),
          revisionToken: replacing == nil ? "first" : "second", replacing: replacing
        ).card)
    }

    /// The first development format stored the grant under its own key
    /// and the publication inside the otherwise local-only history.
    private func installInlineFormat(_ db: Database) throws -> Repo.Card {
      let card = try offer(db)
      let grant = #"{"scope":"private-test","generation":"5F62F987-5AFD-47EF-BD8C-EB7182DBA188"}"#
      let old = try XCTUnwrap(text(db, "task_suggestions_v1"))
      var rows = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(old.utf8)) as? [[String: Any]])
      let pending = try XCTUnwrap(rows[0].removeValue(forKey: "pending"))
      let now = Date().timeIntervalSinceReferenceDate
      rows[0]["publication"] =
        [
          "id": card.id, "revision": card.id, "created": now, "expires": now + 3600, "published": true,
          "card": pending, "sharing": try JSONSerialization.jsonObject(with: Data(grant.utf8)),
        ] as [String: Any]
      try put(db, "task_suggestions_v1", String(decoding: JSONSerialization.data(withJSONObject: rows), as: UTF8.self))
      try put(db, "proposal_source_v1", grant)
      return card
    }

    func testUpgradeThenLegacyRewriteAndPrunePreservePublishedRevision() throws {
      let store = try TestSupport.freshStore()
      try store.writer.write { db in
        let original = try installInlineFormat(db)
        let previous = try XCTUnwrap(Repo.sharing(db))
        let grant = try Repo.startSharing(db, scope: "private-test")
        XCTAssertEqual(grant, previous)
        XCTAssertNil(try text(db, "proposal_source_v1"))
        let local = try XCTUnwrap(text(db, "task_suggestions_v1"))
        for field in ["publication", "pending", "revisionHash", original.title, original.reason, original.id] {
          XCTAssertFalse(local.contains(field))
        }
        XCTAssertNil(try Repo.resolve(db, id: original.id, day: day, cutoff: day, accept: true))
        XCTAssertTrue(try Repo.pending(db, cutoff: day).isEmpty)
        // Old helpers may delete the entire cache without knowing about the journal.
        try put(db, "task_suggestions_v1", "[]")
        XCTAssertEqual(try Repo.startSharing(db, scope: grant.scope), grant)
        let saved = try XCTUnwrap(Repo.publications(db, scope: grant.scope).first)
        XCTAssertTrue(saved.published)
        XCTAssertEqual(saved.card, original)
        let revised = try offer(db, replacing: "first")
        XCTAssertEqual(revised.reviewID, original.id)
        XCTAssertNil(try Repo.withdraw(db, cutoff: day, reference: "proof", token: "first"))
        XCTAssertEqual(try Repo.withdraw(db, cutoff: day, reference: "proof", token: "second"), revised.id)
        try put(db, "task_suggestions_v1", "[]")
        let marker = try XCTUnwrap(Repo.publications(db, scope: grant.scope).first)
        XCTAssertNil(marker.card)
        XCTAssertEqual(marker.revision, revised.id)
        try Repo.acknowledge(db, publication: marker, terminalDay: day)
        XCTAssertTrue(try Repo.publications(db, scope: grant.scope).isEmpty)
      }
    }

    func testFailedMigrationRollsBackEvenWhenCallerHandlesTheError() throws {
      let store = try TestSupport.freshStore()
      try store.writer.write { db in
        let card = try installInlineFormat(db)
        let prior = try text(db, "task_suggestions_v1")
        let grant = try text(db, "proposal_source_v1")
        try db.execute(
          sql: """
            CREATE TEMP TRIGGER fail_cache BEFORE UPDATE ON device_state
            WHEN NEW.key = 'task_suggestions_v1'
            BEGIN SELECT RAISE(ABORT, 'synthetic cache failure'); END
            """)
        XCTAssertThrowsError(try Repo.startSharing(db, scope: "private-test"))
        XCTAssertEqual(try text(db, "task_suggestions_v1"), prior)
        XCTAssertEqual(try text(db, "proposal_source_v1"), grant)
        XCTAssertNil(try text(db, "proposal_source_v2"))
        try db.execute(sql: "DROP TRIGGER fail_cache")
        _ = try Repo.startSharing(db, scope: "private-test")
        XCTAssertEqual(try Repo.publications(db, scope: "private-test").first?.card, card)
      }
    }

    func testNewerJournalOrConflictingGrantsCannotBeOverwritten() throws {
      let store = try TestSupport.freshStore()
      try store.writer.write { db in
        _ = try installInlineFormat(db)
        let legacy = try XCTUnwrap(text(db, "proposal_source_v1"))
        _ = try Repo.startSharing(db, scope: "private-test")
        let valid = try XCTUnwrap(text(db, "proposal_source_v2"))
        try put(db, "proposal_source_v1", legacy)
        XCTAssertThrowsError(try Repo.startSharing(db, scope: "private-test"))
        XCTAssertEqual(try text(db, "proposal_source_v2"), valid)
        try db.execute(sql: "DELETE FROM device_state WHERE key = 'proposal_source_v1'")
        let newer = #"{"version":3,"entries":[]}"#
        try put(db, "proposal_source_v2", newer)
        XCTAssertThrowsError(try Repo.startSharing(db, scope: "private-test"))
        XCTAssertThrowsError(try Repo.prune(db, cutoff: "2027-12-31"))
        XCTAssertEqual(try text(db, "proposal_source_v2"), newer)
      }
    }
  }
#endif
