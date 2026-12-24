import Foundation
import GRDB
import LorvexDomain

/// Retention of this device's `ai_changelog` audit trail.
///
/// The audit trail never leaves the device, so its retention is device-local:
/// the user's ``ChangelogRetentionPolicy`` is stored as its wire value in
/// `device_state` under ``PreferenceKeys/prefAiChangelogRetentionPolicy``, and
/// pruning is a plain local delete (entity links cascade). An absent or
/// malformed stored value reads as ``ChangelogRetentionPolicy/maximum``, so
/// corruption never causes a purge.
public enum AuditRetention {
  /// The stored policy, or `maximum` when none is stored or it is malformed.
  public static func policy(_ db: Database) -> ChangelogRetentionPolicy {
    let raw = try? String.fetchOne(
      db, sql: "SELECT value FROM device_state WHERE key = ?",
      arguments: [PreferenceKeys.prefAiChangelogRetentionPolicy])
    return ChangelogRetentionPolicy.parse(raw ?? nil)
  }

  /// Store `policy`. Storing `maximum` removes the row, since an absent row
  /// already reads as `maximum`.
  public static func setPolicy(_ db: Database, _ policy: ChangelogRetentionPolicy) throws {
    if policy == .maximum {
      try db.execute(
        sql: "DELETE FROM device_state WHERE key = ?",
        arguments: [PreferenceKeys.prefAiChangelogRetentionPolicy])
    } else {
      try db.execute(
        sql: """
          INSERT INTO device_state (key, value) VALUES (?, ?)
          ON CONFLICT(key) DO UPDATE SET value = excluded.value
          """,
        arguments: [PreferenceKeys.prefAiChangelogRetentionPolicy, policy.wireValue])
    }
  }

  /// Whether a new audit row may be recorded: false only under `off`.
  public static func recordsAudit(_ db: Database) -> Bool {
    policy(db) != .off
  }

  /// How many bytes the long records of the log may hold together. A change that can be undone keeps
  /// the long text it moved (``ChangelogWrite/maxUndoableStateJsonBytes``), which the row cap does not
  /// bound.
  static let maxLongRecordBytes = 20_000_000

  /// Apply the stored policy, then keep at most
  /// ``SyncNaming/auditMaxEntriesSafeguard`` rows (the newest), and cut the oldest long records over
  /// ``maxLongRecordBytes`` to a preview. Returns how many rows were removed.
  ///
  /// `off` removes every row; `days(N)` removes rows strictly older than `N`
  /// days before now; `maximum` applies only the row cap.
  @discardableResult
  public static func gcChangelog(_ db: Database) throws -> UInt64 {
    var removed = 0
    switch policy(db) {
    case .off:
      try db.execute(sql: "DELETE FROM ai_changelog")
      removed += db.changesCount
    case .days(let days):
      try db.execute(
        sql: """
          DELETE FROM ai_changelog
          WHERE timestamp < strftime('%Y-%m-%dT%H:%M:%fZ', 'now', ?)
          """,
        arguments: ["-\(days) days"])
      removed += db.changesCount
    case .maximum:
      break
    }
    try db.execute(
      sql: """
        DELETE FROM ai_changelog WHERE id IN (
          SELECT id FROM ai_changelog
          ORDER BY timestamp DESC, id DESC
          LIMIT -1 OFFSET ?
        )
        """,
      arguments: [Int(SyncNaming.auditMaxEntriesSafeguard)])
    removed += db.changesCount
    try forgetDeletedMemories(db)
    try cutOldLongRecords(db, keeping: maxLongRecordBytes)
    return UInt64(removed)
  }

  /// Takes the recorded text of memories that no longer exist out of the log. A memory is deleted to
  /// be forgotten, and nothing can be put back into one that is gone.
  public static func forgetDeletedMemories(_ db: Database) throws {
    try db.execute(
      sql: """
        UPDATE ai_changelog SET before_json = NULL, after_json = NULL
        WHERE entity_type = ? AND (before_json IS NOT NULL OR after_json IS NOT NULL)
          AND NOT EXISTS (
            SELECT 1 FROM memories m WHERE m.id = json_extract(COALESCE(after_json, before_json), '$.id'))
        """,
      arguments: [EntityName.memory])
  }

  /// Cuts the snapshots of long records to the sentinel ``ChangelogWrite`` writes, except those of the
  /// newest ones that fit in `bytes` together.
  static func cutOldLongRecords(_ db: Database, keeping bytes: Int) throws {
    let long = ChangelogWrite.maxChangelogStateJsonBytes
    func cut(_ column: String) -> String {
      """
      \(column) = CASE WHEN octet_length(\(column)) > \(long) THEN json_object(
        '_lorvex_truncated', json('true'), 'original_bytes', octet_length(\(column)),
        'preview', substr(\(column), 1, 500) || '…') ELSE \(column) END
      """
    }
    try db.execute(
      sql: """
        UPDATE ai_changelog SET \(cut("before_json")), \(cut("after_json"))
        WHERE id IN (
          SELECT id FROM (
            SELECT id, SUM(COALESCE(octet_length(before_json), 0) + COALESCE(octet_length(after_json), 0))
              OVER (ORDER BY timestamp DESC, id DESC) AS total
            FROM ai_changelog
            WHERE octet_length(before_json) > \(long) OR octet_length(after_json) > \(long)
          ) WHERE total > ?
        )
        """,
      arguments: [bytes])
  }
}

extension ChangelogRetentionPolicy {
  /// The stored policy (``AuditRetention/policy(_:)``). Safe to call inside a
  /// mutation transaction.
  public static func read(_ db: Database) -> ChangelogRetentionPolicy {
    AuditRetention.policy(db)
  }
}
