import GRDB

extension PendingInboxDrain {
  /// Whether `(entity_type, entity_id, version)` is on the poison-envelope
  /// blocklist.
  static func isQuarantined(
    _ db: Database, entityType: String, entityID: String, version: String
  ) throws -> Bool {
    try Int64.fetchOne(
      db.cachedStatement(
        sql: """
          SELECT 1 FROM sync_quarantine_blocklist
          WHERE entity_type = ? AND entity_id = ? AND version = ?
          LIMIT 1
          """),
      arguments: [entityType, entityID, version]) != nil
  }

  /// Record `(entity_type, entity_id, version)` on the poison-envelope
  /// blocklist. First write wins (`ON CONFLICT DO NOTHING`) so the original
  /// `quarantined_at` is preserved under a redelivery storm. The per-cause
  /// diagnostic stays in the conflict log for exhausted retries or in the
  /// error log for a deterministic rejection on first delivery.
  static func recordQuarantine(
    _ db: Database, entityType: String, entityID: String, version: String
  ) throws {
    try db.execute(
      sql: """
        INSERT INTO sync_quarantine_blocklist
            (entity_type, entity_id, version, quarantined_at)
         VALUES (?, ?, ?, strftime('%Y-%m-%dT%H:%M:%fZ', 'now'))
         ON CONFLICT(entity_type, entity_id, version) DO NOTHING
        """,
      arguments: [entityType, entityID, version])
  }

  /// A deterministic apply failure has no retry budget. Keep the same
  /// identity-only marker as an exhausted inbox row. Call only after wire
  /// validation and rollback of the failed envelope, inside the page write.
  public static func quarantineRejectedEnvelope(_ db: Database, envelope: SyncEnvelope) throws {
    try recordQuarantine(
      db, entityType: envelope.entityType.asString, entityID: envelope.entityId,
      version: envelope.version.description)
  }

  /// A valid terminal envelope for the same CloudKit record slot proves every
  /// quarantined predecessor at or below its HLC is obsolete. Keep any strictly
  /// newer quarantined version: an out-of-order stale envelope must not erase
  /// evidence for state it does not dominate.
  public static func clearQuarantineThroughResolvedEnvelope(
    _ db: Database, entityType: String, entityID: String, version: String
  ) throws {
    try db.cachedStatement(
      sql: """
        DELETE FROM sync_quarantine_blocklist
        WHERE entity_type = ? AND entity_id = ? AND version <= ?
        """
    ).execute(arguments: [entityType, entityID, version])
  }
}
