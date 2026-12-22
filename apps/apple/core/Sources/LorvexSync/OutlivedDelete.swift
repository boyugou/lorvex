import Foundation
import GRDB
import LorvexDomain
import LorvexStore

/// Keeps what is attached to a record when a delete of the record loses to a
/// newer edit of it.
///
/// Deleting a task, tag, habit or calendar event also deletes its children: the
/// deleting device sends a delete for every child it knows, then the parent's,
/// and every other device that applies the parent's delete drops the children
/// it has. When an edit made later on another device wins, only the parent
/// comes back by itself, so each device puts right the part it can:
///
/// - a device whose newer parent beats the delete ignores the child deletes
///   that belong to it (``belongsToLosingParentDelete(_:envelope:parentDeletes:)``)
///   and sends its children again (``reassertChildren(_:of:mintVersion:)``);
/// - a device that had deleted the parent restores the children it deleted
///   with it, and one that dropped children it can no longer rebuild asks for
///   the whole zone again (``reopen(_:parent:over:)``,
///   ``restoreChildren(_:of:)``).
///
/// Merging two records also deletes one of them, and its children move to the
/// other. ``recoverChildren(_:ofAliasSource:deletedBy:)`` covers a device that
/// receives that delete before the alias that explains it.
public enum OutlivedDelete {
  /// One record whose children its delete takes with it.
  public struct Parent: Hashable, Sendable {
    public let kind: EntityKind
    public let id: String

    public init(kind: EntityKind, id: String) {
      self.kind = kind
      self.id = id
    }
  }

  /// A parent that a newer upsert brought back on a device that held a delete
  /// of it.
  public struct Revival: Equatable, Sendable {
    public let parent: Parent
    /// The version of the delete the upsert outlived.
    public let deleteVersion: String
    /// Children this device dropped only because it applied that delete.
    let dropped: [Child]
  }

  struct Child: Hashable, Sendable {
    let kind: EntityKind
    let id: String
  }

  /// How far before its parent's delete the delete of a child can be stamped
  /// and still belong to it. Both are minted in one local transaction, so the
  /// gap is the time that transaction takes. A child the user deleted earlier
  /// stays deleted.
  static let cascadeWindowMs: UInt64 = 5_000

  public static func isParent(_ kind: EntityKind) -> Bool { table(of: kind) != nil }

  private static func table(of kind: EntityKind) -> String? {
    switch kind {
    case .task: return "tasks"
    case .tag: return "tags"
    case .habit: return "habits"
    case .calendarEvent: return "calendar_events"
    default: return nil
    }
  }

  /// The children of one parent kind, as queries for their entity ids.
  private static func childQueries(of kind: EntityKind) -> [(kind: EntityKind, sql: String)] {
    switch kind {
    case .task:
      return [
        (.taskChecklistItem, "SELECT id FROM task_checklist_items WHERE task_id = ?1"),
        (.taskReminder, "SELECT id FROM task_reminders WHERE task_id = ?1"),
        (.taskTag, "SELECT task_id || ':' || tag_id FROM task_tags WHERE task_id = ?1"),
        (
          .taskDependency,
          """
          SELECT task_id || ':' || depends_on_task_id FROM task_dependencies
          WHERE task_id = ?1 OR depends_on_task_id = ?1
          """
        ),
        (
          .taskCalendarEventLink,
          """
          SELECT task_id || ':' || calendar_event_id FROM task_calendar_event_links
          WHERE task_id = ?1
          """
        ),
        (.taskDelegation, "SELECT task_id || ':' || assignee FROM task_delegations WHERE task_id = ?1"),
      ]
    case .tag:
      return [(.taskTag, "SELECT task_id || ':' || tag_id FROM task_tags WHERE tag_id = ?1")]
    case .habit:
      return [
        (
          .habitCompletion,
          "SELECT habit_id || ':' || completed_date FROM habit_completions WHERE habit_id = ?1"
        ),
        (.habitSkip, "SELECT habit_id || ':' || skipped_date FROM habit_skips WHERE habit_id = ?1"),
        (.habitReminderPolicy, "SELECT id FROM habit_reminder_policies WHERE habit_id = ?1"),
      ]
    case .calendarEvent:
      return [
        (
          .taskCalendarEventLink,
          """
          SELECT task_id || ':' || calendar_event_id FROM task_calendar_event_links
          WHERE calendar_event_id = ?1
          """
        )
      ]
    default:
      return []
    }
  }

  /// The parents a child record names, from its composite id or its payload.
  static func parents(ofChild kind: EntityKind, id: String, payload: String) -> [Parent] {
    func edge(_ left: EntityKind, _ right: EntityKind? = nil) -> [Parent] {
      guard case .success(let pair) = CompositeEdge.splitCompositeEdgeId(id) else { return [] }
      return [Parent(kind: left, id: pair.0)] + (right.map { [Parent(kind: $0, id: pair.1)] } ?? [])
    }
    func field(_ name: String, _ parent: EntityKind) -> [Parent] {
      guard case .object(let object)? = JSONValue.parse(payload),
        case .string(let value)? = object[name]
      else { return [] }
      return [Parent(kind: parent, id: value)]
    }
    switch kind {
    case .taskChecklistItem, .taskReminder: return field("task_id", .task)
    case .habitReminderPolicy: return field("habit_id", .habit)
    case .taskTag: return edge(.task, .tag)
    case .taskDependency: return edge(.task, .task)
    case .taskCalendarEventLink: return edge(.task, .calendarEvent)
    case .taskDelegation: return edge(.task)
    case .habitCompletion, .habitSkip: return edge(.habit)
    default: return []
    }
  }

  /// Whether a parent that `child` names is deleted on this device.
  static func hasDeletedParent(_ db: Database, child: SyncEnvelope) throws -> Bool {
    try parents(ofChild: child.entityType, id: child.entityId, payload: child.payload).contains {
      try Tombstone.isTombstoned(db, entityType: $0.kind.asString, entityId: $0.id)
    }
  }

  private static func liveVersion(_ db: Database, of parent: Parent) throws -> Hlc? {
    guard let table = table(of: parent.kind) else { return nil }
    return try String.fetchOne(
      db, sql: "SELECT version FROM \(table) WHERE id = ?", arguments: [parent.id]
    ).flatMap { try? Hlc.parseCanonical($0) }
  }

  private static func isCascade(_ child: Hlc, of parent: Hlc) -> Bool {
    child.deviceSuffix == parent.deviceSuffix && child <= parent
      && parent.physicalMs - child.physicalMs <= cascadeWindowMs
  }

  // MARK: - A device whose newer parent beats the delete

  /// The parent deletes among `envelopes`, by the record they delete.
  public static func parentDeletes(in envelopes: [SyncEnvelope]) -> [Parent: Hlc] {
    var deletes: [Parent: Hlc] = [:]
    for envelope in envelopes where envelope.operation == .delete && isParent(envelope.entityType) {
      let parent = Parent(kind: envelope.entityType, id: envelope.entityId)
      deletes[parent] = max(deletes[parent] ?? envelope.version, envelope.version)
    }
    return deletes
  }

  /// Whether `envelope` deletes a child as part of a parent delete in the same
  /// page that this device's newer parent beats. The parent keeps the child,
  /// so its delete must not run either.
  public static func belongsToLosingParentDelete(
    _ db: Database, envelope: SyncEnvelope, parentDeletes: [Parent: Hlc]
  ) throws -> Bool {
    guard envelope.operation == .delete, !parentDeletes.isEmpty else { return false }
    for parent in parents(
      ofChild: envelope.entityType, id: envelope.entityId, payload: envelope.payload)
    {
      guard let delete = parentDeletes[parent], isCascade(envelope.version, of: delete),
        let live = try liveVersion(db, of: parent), live > delete
      else { continue }
      return true
    }
    return false
  }

  /// Sends every child of a parent that outlived `delete` again, at a new
  /// version. Devices that applied the delete dropped the children at a version
  /// up to their stored one, so a replay at that version would not bring them
  /// back. Does nothing when the parent is not on this device.
  public static func reassertChildren(
    _ db: Database, of delete: SyncEnvelope, mintVersion: (Hlc?) -> String
  ) throws {
    let parent = Parent(kind: delete.entityType, id: delete.entityId)
    guard try liveVersion(db, of: parent) != nil else { return }
    let deviceId = try SyncCheckpoints.getOrCreateDeviceId(db)
    for (kind, sql) in childQueries(of: parent.kind) {
      for id in try String.fetchAll(db, sql: sql, arguments: [parent.id]) {
        try ConvergenceEmitter.enqueueCurrentSnapshot(
          db, entityType: kind.asString, entityId: id,
          mintVersion: { floor in mintVersion(floor.map { max($0, delete.version) } ?? delete.version) },
          deviceId: deviceId)
      }
    }
  }

  // MARK: - A device that had applied the delete

  /// The delete this device holds for the parent `envelope` writes, read
  /// before the envelope applies.
  public static func heldDelete(
    _ db: Database, for envelope: SyncEnvelope
  ) throws -> Tombstone.Record? {
    guard envelope.operation == .upsert, isParent(envelope.entityType) else { return nil }
    return try Tombstone.getTombstone(
      db, entityType: envelope.entityType.asString, entityId: envelope.entityId)
  }

  /// Records that `envelope` brought its record back over `delete`, and drops
  /// the tombstones that applying that delete left on its children. Nil when
  /// the record is still deleted, or nothing deleted it.
  public static func reopen(
    _ db: Database, parent envelope: SyncEnvelope, over delete: Tombstone.Record?
  ) throws -> Revival? {
    let parent = Parent(kind: envelope.entityType, id: envelope.entityId)
    guard let delete, try liveVersion(db, of: parent) != nil else { return nil }
    return Revival(
      parent: parent, deleteVersion: delete.version,
      dropped: try removeCascadeTombstones(db, of: parent.kind, deletedBy: delete))
  }

  /// Removes the tombstones that applying `delete` to a parent left on its
  /// children, and returns those children. Such a tombstone carries the
  /// delete's version, or the child's own when that is newer, and always the
  /// delete's time, since both are written in one pass. A child that was deleted
  /// for itself in the same millisecond looks the same; the fetch of the whole
  /// zone that follows brings that delete back.
  private static func removeCascadeTombstones(
    _ db: Database, of parentKind: EntityKind, deletedBy delete: Tombstone.Record
  ) throws -> [Child] {
    let kinds = childQueries(of: parentKind).map(\.kind)
    let dropped = try Row.fetchAll(
      db,
      sql: """
        SELECT entity_type, entity_id FROM sync_tombstones
        WHERE version = ?1 OR (version > ?1 AND deleted_at = ?2)
        """,
      arguments: [delete.version, delete.deletedAt]
    ).compactMap { row -> Child? in
      guard let kind = EntityKind.parse(row["entity_type"] as String), kinds.contains(kind) else {
        return nil
      }
      return Child(kind: kind, id: row["entity_id"])
    }
    for child in dropped {
      try Tombstone.removeTombstone(db, entityType: child.kind.asString, entityId: child.id)
    }
    return dropped
  }

  /// What restoring the children of a revived parent changed.
  public struct Restoration: Sendable {
    public var kinds: Set<EntityKind> = []
    /// Writes the caller still has to send, such as a reminder that came back
    /// cancelled because its task was finished in the meantime.
    public var repairs: [ApplyRepairObligation] = []
  }

  /// Puts back the children of a revived parent once its whole page has
  /// applied.
  ///
  /// Children this device deleted together with the parent are rebuilt from the
  /// delete records its outbox still holds, at the first version above the
  /// parent's delete: enough to beat every trace of that delete, and older than
  /// anything another device wrote to the child since. Children it only dropped
  /// or never stored are still in the zone but will not be delivered again, so
  /// a missing one requests a fetch of the whole zone.
  public static func restoreChildren(_ db: Database, of revival: Revival) throws -> Restoration {
    var restoration = Restoration()
    guard try liveVersion(db, of: revival.parent) != nil else { return restoration }
    let registry = EntityApplierRegistry(appliers: EntityApplierRegistry.defaultEntityAppliers())
    let discarded = try discardedChildren(db, of: revival.parent)
    for envelope in try ownChildDeletes(db, of: revival) {
      // Another device already sent this child again, and this one threw that
      // newer write away: the fetch below brings it back.
      let child = Child(kind: envelope.entityType, id: envelope.entityId)
      if let newer = discarded[child], newer > envelope.version { continue }
      // A record from a newer app version decides this child later.
      if try FutureRecordHold.isHeld(
        db, entityType: child.kind.asString, entityId: child.id)
      {
        continue
      }
      let result: ApplyResult
      do {
        result = try StoreTransactions.withSavepoint(db, "restore_child_of_revived_parent") { db in
          try Apply.applyEnvelope(db, registry: registry, envelope: envelope)
        }
      } catch let error as ApplyError {
        switch error {
        case .db, .store, .dbTransient, .transactionRequired:
          throw error
        default:
          // This child stays deleted: a repair's delete holds no content to
          // rebuild it from, and an edge can close a cycle by now. Throwing
          // would stop the page, and every later one, for good.
          continue
        }
      }
      switch result {
      case .applied:
        try Outbox.enqueueCoalesced(db, envelope)
      case .repairRequired(let obligation):
        restoration.repairs.append(obligation)
      case .skipped, .deferred, .remapped:
        continue
      }
      restoration.kinds.insert(envelope.entityType)
    }
    // Applying another device's delete of a tag removes its task links without
    // a trace, so there is nothing to compare.
    let mayMissTaskLinks = try revival.parent.kind == .tag && !isAuthor(db, ofDeleteIn: revival)
    if try mayMissTaskLinks || isMissingChildren(db, of: revival, discarded: discarded) {
      try SyncCheckpoints.set(db, key: SyncNaming.refetchRequiredCheckpointKey, value: "true")
    }
    return restoration
  }

  /// Whether the parent's delete was made on this device, as far as its outbox
  /// still tells.
  private static func isAuthor(_ db: Database, ofDeleteIn revival: Revival) throws -> Bool {
    try Bool.fetchOne(
      db,
      sql: """
        SELECT EXISTS (
          SELECT 1 FROM sync_outbox
          WHERE entity_type = ? AND entity_id = ? AND operation = 'delete' AND version = ?)
        """,
      arguments: [revival.parent.kind.asString, revival.parent.id, revival.deleteVersion]) ?? false
  }

  /// The smallest version above `version` from the same device.
  private static func firstVersion(after version: Hlc) -> Hlc? {
    guard Hlc.hasOperationalWireSuccessor(after: version) else { return nil }
    let hasRoom = version.counter < Hlc.maxCounter
    return try? Hlc(
      physicalMs: hasRoom ? version.physicalMs : version.physicalMs + 1,
      counter: hasRoom ? version.counter + 1 : 0, deviceSuffix: version.deviceSuffix)
  }

  /// The children this device deleted together with the revived parent and that
  /// are still deleted, as upserts at the first version above that delete.
  /// Empty when another device authored the delete.
  private static func ownChildDeletes(
    _ db: Database, of revival: Revival
  ) throws -> [SyncEnvelope] {
    let parent = revival.parent
    guard let deleteVersion = try? Hlc.parseCanonical(revival.deleteVersion),
      let restoredVersion = firstVersion(after: deleteVersion), try isAuthor(db, ofDeleteIn: revival)
    else { return [] }
    var envelopes: [SyncEnvelope] = []
    for kind in childQueries(of: parent.kind).map(\.kind) {
      let rows = try Row.fetchAll(
        db,
        sql: """
          SELECT o.entity_id, o.version, o.payload, o.payload_schema_version, o.device_id
          FROM sync_outbox o
          JOIN sync_tombstones t
            ON t.entity_type = o.entity_type AND t.entity_id = o.entity_id AND t.version = o.version
          WHERE o.entity_type = ?1 AND o.operation = 'delete'
            AND (instr(o.entity_id, ?2) > 0 OR instr(o.payload, ?2) > 0)
          ORDER BY o.id
          """,
        arguments: [kind.asString, parent.id])
      for row in rows {
        let id: String = row["entity_id"]
        let payload: String = row["payload"]
        guard parents(ofChild: kind, id: id, payload: payload).contains(parent),
          let version = try? Hlc.parseCanonical(row["version"] as String),
          isCascade(version, of: deleteVersion),
          case .object(var object)? = JSONValue.parse(payload)
        else { continue }
        object["version"] = .string(restoredVersion.description)
        guard let canonical = try? SyncCanonicalize.canonicalizeJSON(.object(object)) else { continue }
        envelopes.append(
          SyncEnvelope(
            entityType: kind, entityId: id, operation: .upsert, version: restoredVersion,
            payloadSchemaVersion: row["payload_schema_version"], payload: canonical,
            deviceId: row["device_id"]))
      }
    }
    return envelopes
  }

  /// The children of `parent` whose writes this device discarded because the
  /// parent was deleted, with the newest version it discarded of each.
  private static func discardedChildren(
    _ db: Database, of parent: Parent
  ) throws -> [Child: Hlc] {
    var discarded: [Child: Hlc] = [:]
    for kind in childQueries(of: parent.kind).map(\.kind) {
      let rows = try Row.fetchAll(
        db,
        sql: """
          SELECT entity_id, loser_version, loser_payload FROM sync_conflict_log
          WHERE entity_type = ?1 AND resolution_type = ?2
            AND (instr(entity_id, ?3) > 0 OR instr(loser_payload, ?3) > 0)
          """,
        arguments: [kind.asString, ResolutionName.fkUnresolved, parent.id])
      for row in rows {
        let id: String = row["entity_id"]
        guard parents(ofChild: kind, id: id, payload: row["loser_payload"] ?? "").contains(parent),
          let version = try? Hlc.parseCanonical(row["loser_version"] as String)
        else { continue }
        let child = Child(kind: kind, id: id)
        discarded[child] = max(discarded[child] ?? version, version)
      }
    }
    return discarded
  }

  /// Whether a child this device dropped with the parent's delete, or whose
  /// write it discarded, is neither here nor deleted since.
  private static func isMissingChildren(
    _ db: Database, of revival: Revival, discarded: [Child: Hlc]
  ) throws -> Bool {
    let candidates = Set(revival.dropped).union(discarded.keys)
    guard !candidates.isEmpty else { return false }
    var live = Set<Child>()
    for (kind, sql) in childQueries(of: revival.parent.kind) {
      for id in try String.fetchAll(db, sql: sql, arguments: [revival.parent.id]) {
        live.insert(Child(kind: kind, id: id))
      }
    }
    return try candidates.contains { child in
      guard !live.contains(child) else { return false }
      guard
        let tombstone = try Tombstone.getTombstone(
          db, entityType: child.kind.asString, entityId: child.id)
      else { return true }
      // An older delete does not cover the write this device discarded.
      guard let write = discarded[child], let delete = try? Hlc.parseCanonical(tombstone.version)
      else { return false }
      return delete < write
    }
  }

  // MARK: - A device that learns of a merge after the merged record's delete

  /// Asks for the whole zone again when this device deleted a merged record
  /// before it learned which record it was merged into.
  ///
  /// The merged record's children belong to the surviving one, but the delete
  /// dropped those that were here and discarded those that arrived after it.
  /// They are still in the zone under the merged record's id, which the alias
  /// now maps.
  static func recoverChildren(
    _ db: Database, ofAliasSource source: Parent, deletedBy delete: Tombstone.Record
  ) throws {
    guard isParent(source.kind) else { return }
    do {
      _ = try removeCascadeTombstones(db, of: source.kind, deletedBy: delete)
      try SyncCheckpoints.set(db, key: SyncNaming.refetchRequiredCheckpointKey, value: "true")
    } catch { throw ApplyError.lift(error) }
  }
}
