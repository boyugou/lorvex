import GRDB
import LorvexDomain
import LorvexStore

/// Keeps both edits when two devices change different fields of one record
/// while apart.
///
/// The kinds covered here carry one version for the whole record, so on its own
/// the newer copy would replace the older one. `sync_shared_records` holds the
/// fields iCloud was last known to hold for each record. Compared with those,
/// an unsent local edit and a received record each show which fields they
/// changed. The device that still has the unsent edit sends the combination at
/// a new version, so to every other device, whatever its app version, it is an
/// ordinary newer record.
///
/// A field both sides changed follows the newer version. Check-ins of a day are
/// counted instead: each side's added check-ins are added up.
public enum ConcurrentEdits {
  /// The fields of each covered kind. Fields in one group describe one thing
  /// and are taken from the same side.
  private static let fieldGroups: [EntityKind: [[String]]] = [
    .list: [
      ["name"], ["description"], ["ai_notes"], ["color"], ["icon"], ["archived_at"], ["position"],
    ],
    .habit: [
      ["name"], ["icon"], ["color"], ["cue"],
      ["frequency_type", "weekdays", "per_period_target", "day_of_month", "target_count"],
      ["milestone_target"], ["archived"], ["position"],
    ],
    .tag: [["display_name"], ["color"]],
    .taskChecklistItem: [["text"], ["position"], ["completed_at"]],
    .dailyReview: [
      ["summary"], ["mood"], ["energy_level"], ["wins"], ["blockers"], ["learnings"],
      ["linked_task_ids"], ["linked_list_ids"],
    ],
    .habitCompletion: [["note"], [checkInCount]],
  ]

  private static let checkInCount = "value"

  /// Kinds identified by a day, which two devices can each create on their own.
  private static let dayKeyedKinds: Set<EntityKind> = [.dailyReview, .habitCompletion]

  public static func covers(_ kind: EntityKind) -> Bool { fieldGroups[kind] != nil }

  // MARK: - What iCloud holds

  /// Remembers the state of a record the zone delivered or accepted.
  public static func recordShared(_ db: Database, _ envelope: SyncEnvelope) throws {
    guard let groups = fieldGroups[envelope.entityType] else { return }
    let type = envelope.entityType.asString
    let version = envelope.version.description
    guard envelope.operation == .upsert else {
      try db.cachedStatement(
        sql: """
          DELETE FROM sync_shared_records
          WHERE entity_type = ? AND entity_id = ? AND version <= ?
          """
      ).execute(arguments: [type, envelope.entityId, version])
      return
    }
    guard case .object(let object)? = ParsedPayload.read(envelope.payload) else { return }
    let names = Set(groups.joined())
    let fields = try SyncCanonicalize.canonicalizeJSON(
      .object(object.filter { names.contains($0.key) }))
    try db.cachedStatement(
      sql: """
        INSERT INTO sync_shared_records (entity_type, entity_id, version, payload)
        VALUES (?, ?, ?, ?)
        ON CONFLICT(entity_type, entity_id) DO UPDATE SET
          version = excluded.version, payload = excluded.payload
        WHERE excluded.version >= sync_shared_records.version
        """
    ).execute(arguments: [type, envelope.entityId, version, fields])
  }

  /// Drops the remembered state of deleted records. A delete still waiting to
  /// be sent keeps it, since iCloud holds the record until then.
  static func removeSharedStateOfDeletedRecords(_ db: Database) throws -> Int {
    try db.execute(
      sql: """
        DELETE FROM sync_shared_records
        WHERE EXISTS (
            SELECT 1 FROM sync_tombstones t
            WHERE t.entity_type = sync_shared_records.entity_type
              AND t.entity_id = sync_shared_records.entity_id)
          AND NOT EXISTS (
            SELECT 1 FROM sync_outbox o
            WHERE o.entity_type = sync_shared_records.entity_type
              AND o.entity_id = sync_shared_records.entity_id AND o.synced_at IS NULL)
        """)
    return db.changesCount
  }

  // MARK: - Merging

  /// The combination of a received record with this device's unsent edit of it,
  /// or nil when one of the two already says everything. The result carries the
  /// newer of both versions; the caller sends it at a later one
  /// (``ApplyRepairObligation/resolveEqualVersionCollision(contender:additionalFloor:)``).
  ///
  /// `deviceId` is this device. A record it wrote itself is an earlier state of
  /// the local row, not an edit beside it.
  public static func merge(
    _ db: Database, incoming: SyncEnvelope, deviceId: String
  ) throws -> SyncEnvelope? {
    guard let groups = fieldGroups[incoming.entityType], incoming.operation == .upsert,
      incoming.deviceId != deviceId,
      incoming.payloadSchemaVersion <= LorvexVersion.payloadSchemaVersion,
      try hasUnsentEdit(db, of: incoming),
      case .object(let remote)? = JSONValue.parse(incoming.payload),
      let local = try localPayload(db, of: incoming),
      case .string(let rawLocalVersion)? = local["version"],
      let localVersion = try? Hlc.parseCanonical(rawLocalVersion),
      localVersion != incoming.version,
      let shared = try sharedFields(
        db, of: incoming, localVersion: localVersion, local: local, remote: remote),
      try !mustWaitForNewerApp(db, incoming),
      (try? SyncPayloadContractRegistry.violations(for: incoming).isEmpty) == true
    else { return nil }

    let localIsNewer = localVersion > incoming.version
    let (newer, older) = localIsNewer ? (local, remote) : (remote, local)
    func changed(_ side: [String: JSONValue], _ group: [String]) -> Bool {
      group.contains { !isSame(side[$0], shared[$0]) }
    }
    var merged = newer
    for group in groups where changed(older, group) && !changed(newer, group) {
      for field in group { merged[field] = older[field] }
    }
    if incoming.entityType == .habitCompletion {
      merged[checkInCount] = .int(
        try checkIns(db, of: incoming, local: local, remote: remote, shared: shared))
    }
    guard groups.joined().contains(where: { !isSame(merged[$0], newer[$0]) }) else { return nil }

    if case .string(let mine)? = local["created_at"], case .string(let theirs)? = remote["created_at"] {
      merged["created_at"] = .string(min(mine, theirs))
    }
    if case .string(let mine)? = local["updated_at"], case .string(let theirs)? = remote["updated_at"] {
      merged["updated_at"] = .string(max(mine, theirs))
    }
    let version = max(localVersion, incoming.version)
    merged["version"] = .string(version.description)
    return SyncEnvelope(
      entityType: incoming.entityType, entityId: incoming.entityId, operation: .upsert,
      version: version,
      payloadSchemaVersion: LorvexVersion.compatiblePayloadVersion(
        for: incoming.entityType, id: incoming.entityId),
      payload: try SyncCanonicalize.canonicalizeJSON(.object(merged)), deviceId: deviceId)
  }

  private static func hasUnsentEdit(_ db: Database, of envelope: SyncEnvelope) throws -> Bool {
    try String.fetchOne(
      db.cachedStatement(
        sql: """
          SELECT operation FROM sync_outbox
          WHERE entity_type = ? AND entity_id = ? AND synced_at IS NULL
          """),
      arguments: [envelope.entityType.asString, envelope.entityId]) == SyncNaming.opUpsert
  }

  private static func localPayload(
    _ db: Database, of envelope: SyncEnvelope
  ) throws -> [String: JSONValue]? {
    do {
      guard
        case .object(let object) = try OutboxEnqueue.readEntityPayloadSnapshot(
          db, entityType: envelope.entityType.asString, entityId: envelope.entityId)
      else { return nil }
      return object
    } catch EnqueueError.entityNotFound {
      return nil
    }
  }

  /// The common starting point of both sides. Two devices that each created the
  /// record of a day started from an empty one. Nil when the two are not edits
  /// made beside each other.
  private static func sharedFields(
    _ db: Database, of incoming: SyncEnvelope, localVersion: Hlc,
    local: [String: JSONValue], remote: [String: JSONValue]
  ) throws -> [String: JSONValue]? {
    guard
      let row = try Row.fetchOne(
        db.cachedStatement(
          sql: """
            SELECT version, payload FROM sync_shared_records
            WHERE entity_type = ? AND entity_id = ?
            """),
        arguments: [incoming.entityType.asString, incoming.entityId])
    else {
      return dayKeyedKinds.contains(incoming.entityType)
        && local["created_at"] != remote["created_at"] ? [:] : nil
    }
    let version = try Hlc.parseCanonical(row["version"] as String)
    guard incoming.version > version, localVersion > version,
      case .object(let fields)? = JSONValue.parse(row["payload"] as String)
    else { return nil }
    return fields
  }

  /// Whether fields or a record this app version cannot read are involved. They
  /// decide the record once an update can read them. Two habits or tags that
  /// take the same name merge, and that merge waits for any such field too.
  private static func mustWaitForNewerApp(
    _ db: Database, _ envelope: SyncEnvelope
  ) throws -> Bool {
    let type = envelope.entityType.asString
    if try FutureRecordHold.isHeld(db, entityType: type, entityId: envelope.entityId) { return true }
    return try Bool.fetchOne(
      db, sql: "SELECT EXISTS(SELECT 1 FROM sync_payload_shadow WHERE entity_type = ?)",
      arguments: [type]) == true
  }

  /// Check-ins both sides added, never more than either side has or the habit's
  /// goal, since a check-in stops at the goal. Removing check-ins on both sides
  /// leaves one: taking back a whole day is a delete.
  private static func checkIns(
    _ db: Database, of envelope: SyncEnvelope, local: [String: JSONValue],
    remote: [String: JSONValue], shared: [String: JSONValue]
  ) throws -> Int64 {
    func count(_ side: [String: JSONValue]) -> Int64 {
      if case .int(let value)? = side[checkInCount] { return value }
      return 0
    }
    var goal: Int64 = 1
    if case .success(let (habit, _)) = CompositeEdge.splitCompositeEdgeId(envelope.entityId) {
      goal =
        try Int64.fetchOne(
          db, sql: "SELECT target_count FROM habits WHERE id = ?", arguments: [habit]) ?? 1
    }
    let mine = count(local)
    let theirs = count(remote)
    let (sum, overflow) = mine.addingReportingOverflow(theirs - count(shared))
    let highest = max(mine, theirs, goal)
    return overflow ? highest : min(max(1, sum), highest)
  }

  /// Two devices write an empty optional field differently (null, an empty
  /// text, an empty list), and a record nobody has filled in yet has none.
  private static func isSame(_ lhs: JSONValue?, _ rhs: JSONValue?) -> Bool {
    func filled(_ value: JSONValue?) -> JSONValue? {
      switch value {
      case .null, .string(""), .array([]): return nil
      default: return value
      }
    }
    return filled(lhs) == filled(rhs)
  }
}
