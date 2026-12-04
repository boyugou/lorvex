import Foundation
import GRDB
import LorvexStore

/// The notice that an unreadable database was set aside at open: this
/// process's own, and the one the fresh database remembers for whichever
/// process reads it next.
extension SwiftLorvexCoreService {
  /// The open-time quarantine mapped to the host-facing `DatabaseRecoveryNotice`,
  /// or `nil` on a clean open. `nil` until the store has been opened (the first
  /// read/write), since the quarantine is decided at open time.
  public var databaseRecoveryNotice: DatabaseRecoveryNotice? {
    guard let recovery = lastDatabaseRecovery else { return nil }
    return DatabaseRecoveryNotice(backupPath: recovery.backupURL.path, reason: recovery.reason)
  }

  /// `device_state` key under which the fresh database remembers that it
  /// replaced a set-aside one, until the user has seen the notice.
  static let databaseRecoveryNoticeKey = "database_recovery_notice"

  /// Writes the quarantine into the database that replaced the set-aside one.
  /// The process that met the unreadable file may be a helper (the MCP host, a
  /// widget intent) or may end before anyone reads its in-memory notice; the
  /// app would then open an empty database with nothing to explain it.
  /// The quarantine marker remains on disk until this transaction commits.
  static func recordDatabaseRecovery(
    _ recovery: LorvexStore.DatabaseRecovery, in store: LorvexStore
  ) throws {
    let fields = ["backup_path": recovery.backupURL.path, "reason": recovery.reason]
    let data = try JSONSerialization.data(withJSONObject: fields, options: [.sortedKeys])
    let value = String(decoding: data, as: UTF8.self)
    try store.writer.write { db in
      try db.execute(
        sql: """
          INSERT INTO device_state (key, value) VALUES (?, ?)
          ON CONFLICT(key) DO UPDATE SET value = excluded.value
          """,
        arguments: [databaseRecoveryNoticeKey, value])
    }
  }

  /// A committed notice is authoritative across processes, including after
  /// another window or process acknowledged it.
  public func pendingDatabaseRecoveryNotice() async -> DatabaseRecoveryNotice? {
    try? read { try Self.readDatabaseRecoveryNotice(in: $0) }
  }

  private static func readDatabaseRecoveryNotice(in db: Database) throws -> DatabaseRecoveryNotice? {
    let stored = try String.fetchOne(
      db, sql: "SELECT value FROM device_state WHERE key = ?",
      arguments: [databaseRecoveryNoticeKey])
    guard let stored, let data = stored.data(using: .utf8),
      let fields = (try? JSONSerialization.jsonObject(with: data)) as? [String: String],
      let backupPath = fields["backup_path"], let reason = fields["reason"]
    else { return nil }
    return DatabaseRecoveryNotice(backupPath: backupPath, reason: reason)
  }

  /// Only remove the notice that was shown. This transaction can run in a
  /// newer storage generation than the window that presented it.
  public func acknowledgeDatabaseRecoveryNotice(_ notice: DatabaseRecoveryNotice) async {
    try? write { db in
      guard try Self.readDatabaseRecoveryNotice(in: db) == notice else { return }
      try db.execute(
        sql: "DELETE FROM device_state WHERE key = ?",
        arguments: [Self.databaseRecoveryNoticeKey])
    }
    forgetDatabaseRecovery(atPath: notice.backupPath)
  }
}
