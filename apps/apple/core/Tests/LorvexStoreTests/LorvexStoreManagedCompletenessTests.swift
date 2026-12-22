import Foundation
import GRDB
import LorvexDomain
import XCTest

@testable import LorvexStore

/// The managed-only post-open guarantees: the structural completeness probe
/// (C1) and the idempotent inbox-row ensure (H2). Both fire only when `open` is
/// called with `managed: true`; in-memory / test / dev-injected stores keep the
/// lenient behavior.
final class LorvexStoreManagedCompletenessTests: XCTestCase {

  // MARK: - C1: completeness probe → quarantine

  /// The reproduced defect: a managed database that stamped a matching schema
  /// checksum but whose load-bearing tables are absent (a text-checksum match
  /// does not prove the tables were realized). It must be quarantined and
  /// replaced with a fresh, fully-seeded database rather than reaching normal
  /// operation and failing every write with `no such table`.
  func testStampedButTablelessManagedDatabaseIsQuarantinedAndRecreated() throws {
    let dir = Self.makeTempDir("lorvex-stamped-tableless")
    defer { try? FileManager.default.removeItem(at: dir) }
    let dbURL = dir.appendingPathComponent("db.sqlite")
    let sql = try Self.loadSchemaSQL()
    let checksum = "stamped-but-tableless-checksum"

    // A database carrying ONLY the version-1 bookkeeping row (matching the
    // checksum the open will verify) and none of the baseline tables.
    let seed = try DatabaseQueue(path: dbURL.path)
    try seed.writeWithoutTransaction { db in
      try LorvexStore.ensureSchemaMigrationsTable(db)
      try LorvexStore.stampSchemaMigration(db, checksum: checksum)
    }
    try seed.close()

    // The open runs with the real ladder: the load-bearing tables are checked
    // before any migration, so the missing tables surface as the recoverable
    // completeness failure instead of a migration failure, which would
    // deliberately re-throw rather than quarantine.
    let store = try LorvexStore.open(
      at: dbURL, schemaSQL: sql, schemaChecksum: checksum,
      migrations: try TestSupport.loadSchemaMigrations(), managed: true)

    // It recovered: the stamped-but-incomplete file was set aside (preserved) and
    // a fresh database now lives at the original path.
    let recovery = try XCTUnwrap(
      store.recovery, "a stamped-but-tableless managed database must be quarantined")
    XCTAssertTrue(FileManager.default.fileExists(atPath: recovery.backupURL.path))
    XCTAssertTrue(recovery.backupURL.lastPathComponent.contains("incompatible-"))
    XCTAssertTrue(
      recovery.reason.contains("missing load-bearing tables"),
      "recovery reason should name the completeness failure: \(recovery.reason)")

    // The replacement is fully realized and seeded.
    let tables = try SchemaIntrospection.dump(store).filter { $0.type == "table" }.map(\.name)
    for expected in [
      "lists", "tasks", "error_logs", "sync_checkpoints", "sync_outbox", "preferences",
    ] {
      XCTAssertTrue(tables.contains(expected), "fresh database missing table: \(expected)")
    }
    let inboxCount = try store.writer.read { db in
      try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM lists WHERE id = 'inbox'") ?? -1
    }
    XCTAssertEqual(inboxCount, 1, "the recreated database must seed the inbox list")
  }

  /// The healthy fresh-create path applies the full baseline and seeds BEFORE
  /// the probe runs, so the probe can never fire on it — a clean open must not be
  /// quarantined.
  func testHealthyFreshManagedOpenIsNotQuarantined() throws {
    let dir = Self.makeTempDir("lorvex-fresh-managed")
    defer { try? FileManager.default.removeItem(at: dir) }
    let dbURL = dir.appendingPathComponent("db.sqlite")
    let sql = try Self.loadSchemaSQL()

    let store = try LorvexStore.open(
      at: dbURL, schemaSQL: sql, schemaChecksum: "fresh-managed-checksum",
      migrations: try TestSupport.loadSchemaMigrations(), managed: true)

    XCTAssertNil(store.recovery, "a healthy fresh managed open must not be quarantined")
    let siblings = try FileManager.default.contentsOfDirectory(atPath: dir.path)
    XCTAssertFalse(
      siblings.contains { $0.contains("incompatible-") },
      "a healthy fresh open must not write a quarantine sidecar")
    let inboxCount = try store.writer.read { db in
      try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM lists WHERE id = 'inbox'") ?? -1
    }
    XCTAssertEqual(inboxCount, 1)
  }

  /// The probe is MANAGED-ONLY: the same stamped-but-tableless file opened
  /// WITHOUT `managed: true` (the in-memory / test / dev-injected shape) is not
  /// probed and not quarantined, so the gating cannot leak into non-managed
  /// stores.
  func testProbeDoesNotFireOnNonManagedOpen() throws {
    let dir = Self.makeTempDir("lorvex-nonmanaged-probe")
    defer { try? FileManager.default.removeItem(at: dir) }
    let dbURL = dir.appendingPathComponent("db.sqlite")
    let sql = try Self.loadSchemaSQL()
    let checksum = "nonmanaged-stamped-checksum"

    let seed = try DatabaseQueue(path: dbURL.path)
    try seed.writeWithoutTransaction { db in
      try LorvexStore.ensureSchemaMigrationsTable(db)
      try LorvexStore.stampSchemaMigration(db, checksum: checksum)
    }
    try seed.close()

    let store = try LorvexStore.open(at: dbURL, schemaSQL: sql, schemaChecksum: checksum)

    XCTAssertNil(store.recovery, "a non-managed open must not run the completeness probe")
    let tables = try SchemaIntrospection.dump(store).filter { $0.type == "table" }.map(\.name)
    XCTAssertFalse(
      tables.contains("lists"),
      "the probe must not fire (or heal) on a non-managed open: the file stays as-is")
  }

  /// A damaged search index is rebuilt from its rows: the tasks stay, search
  /// works again, and nothing is set aside.
  func testDamagedSearchIndexIsRebuiltWithoutSettingTheDatabaseAside() throws {
    let dir = Self.makeTempDir("lorvex-damaged-index")
    defer { try? FileManager.default.removeItem(at: dir) }
    let dbURL = dir.appendingPathComponent("db.sqlite")
    let sql = try Self.loadSchemaSQL()
    let checksum = "damaged-index-checksum"
    let migrations = try TestSupport.loadSchemaMigrations()
    let first = try LorvexStore.open(
      at: dbURL, schemaSQL: sql, schemaChecksum: checksum, migrations: migrations, managed: true)
    try first.writer.write { db in
      try db.execute(
        sql: """
          INSERT INTO tasks (id, title, status, list_id, version, created_at, updated_at)
          VALUES ('t1', 'Renew passport 续签护照', 'open', 'inbox', '1711234567890_0000_a1b2c3d4a1b2c3d4',
                  '2026-01-01T00:00:00Z', '2026-01-01T00:00:00Z')
          """)
    }
    try (first.writer as? DatabaseQueue)?.close()

    // Change the word in the index alone, which keeps its terms with a "0" prefix.
    var file = try Data(contentsOf: dbURL)
    let term = try XCTUnwrap(file.range(of: Data("0passport".utf8)))
    file.replaceSubrange(term, with: Data("0pastport".utf8))
    try file.write(to: dbURL)
    let damaged = try DatabaseQueue(path: dbURL.path)
    let failure = try damaged.read { try String.fetchOne($0, sql: "PRAGMA quick_check(1)") }
    XCTAssertEqual(failure?.contains("tasks_fts"), true, "\(failure ?? "nil")")
    try damaged.close()

    let reopened = try LorvexStore.open(
      at: dbURL, schemaSQL: sql, schemaChecksum: checksum, migrations: migrations, managed: true)
    XCTAssertNil(reopened.recovery)
    try reopened.writer.read { db in
      XCTAssertEqual(try String.fetchOne(db, sql: "PRAGMA quick_check(1)"), "ok")
      for query in ["passport", "续签护照"] {
        let found = try TaskRepo.Search.searchTasksWithFallback(
          db, predicate: SearchPredicate(query: query), page: .default)
        XCTAssertEqual(found.rows.map(\.core.id), ["t1"], query)
      }
    }
  }

  // MARK: - H2: inbox-row ensure

  /// A managed database whose `inbox` row is absent (e.g. deleted through sync)
  /// gets it re-ensured on the next managed open — independent of baseline
  /// replay, which happens only once at first create — so implicit
  /// `create_task(list_id = 'inbox')` can never hit the `lists` foreign key.
  func testMissingInboxRowIsReEnsuredOnManagedOpen() throws {
    let dir = Self.makeTempDir("lorvex-inbox-ensure")
    defer { try? FileManager.default.removeItem(at: dir) }
    let dbURL = dir.appendingPathComponent("db.sqlite")
    let sql = try Self.loadSchemaSQL()
    let checksum = "inbox-ensure-checksum"

    let migrations = try TestSupport.loadSchemaMigrations()
    _ = try LorvexStore.open(
      at: dbURL, schemaSQL: sql, schemaChecksum: checksum, migrations: migrations, managed: true)

    // Remove the inbox row out-of-band (foreign keys off so the ON DELETE
    // RESTRICT guard does not block the deletion in the test fixture).
    var config = Configuration()
    config.foreignKeysEnabled = false
    let maintenance = try DatabaseQueue(path: dbURL.path, configuration: config)
    try maintenance.write { db in
      try db.execute(sql: "DELETE FROM lists WHERE id = 'inbox'")
    }
    let removed = try maintenance.read { db in
      try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM lists WHERE id = 'inbox'") ?? -1
    }
    XCTAssertEqual(removed, 0, "fixture must have removed the inbox row")
    try maintenance.close()

    // Reopening the managed store re-ensures the canonical inbox row.
    let reopened = try LorvexStore.open(
      at: dbURL, schemaSQL: sql, schemaChecksum: checksum, migrations: migrations, managed: true)
    XCTAssertNil(reopened.recovery, "an inbox-only gap is not a quarantine condition")
    let inbox = try reopened.writer.read { db in
      try Row.fetchOne(db, sql: "SELECT id, name FROM lists WHERE id = 'inbox'")
    }
    XCTAssertEqual(inbox?["name"], "Inbox", "the inbox row must be re-ensured on managed open")

    // And a task can now be inserted into the default inbox list without hitting
    // the ON DELETE RESTRICT foreign key.
    try reopened.writer.write { db in
      try db.execute(
        sql: """
          INSERT INTO tasks (id, title, status, list_id, version, created_at, updated_at)
          VALUES ('t-inbox', 'x', 'open', 'inbox', '1711234567890_0000_a1b2c3d4a1b2c3d4',
                  '2026-01-01T00:00:00Z', '2026-01-01T00:00:00Z')
          """)
    }
    let taskCount = try reopened.writer.read { db in
      try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM tasks WHERE list_id = 'inbox'") ?? -1
    }
    XCTAssertEqual(taskCount, 1)
  }

  // MARK: - Helpers

  private static func makeTempDir(_ prefix: String) -> URL {
    let dir = FileManager.default.temporaryDirectory
      .appendingPathComponent("\(prefix)-\(UUID().uuidString)", isDirectory: true)
    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    return dir
  }

  private static func loadSchemaSQL() throws -> String {
    var path = (#filePath as NSString).deletingLastPathComponent
    for _ in 0..<5 { path = (path as NSString).deletingLastPathComponent }
    let schemaPath = (path as NSString).appendingPathComponent("schema/schema.sql")
    return try String(contentsOfFile: schemaPath, encoding: .utf8)
  }
}
