import Foundation
import GRDB
import LorvexDomain
import LorvexStore

/// Cross-row effects of taking a task out of its series: turning its repeat
/// off, cancelling its series, or repairing a link it kept without a series.
/// All listed rows are mutated in the same transaction as that task.
public struct RecurrenceDisableEffects: Sendable, Equatable {
  public var taskUpsertIds: [String] = []
  /// Predecessors whose record of their next occurrence was ended.
  public var severedPredecessorIds: [String] = []
  /// Successors cancelled and released from their parent.
  public var cancelledSuccessorIds: [String] = []
  /// Tasks released from their parent and otherwise kept as they were.
  public var rerootedSuccessorIds: [String] = []
  public var reminderUpsertIds: [String] = []
  public var affectedDependentIds: [String] = []
  public var deletedDependencyEdges: [DeletedDependencyEdge] = []

  public init() {}

  mutating func normalize() {
    taskUpsertIds = Array(Set(taskUpsertIds)).sorted()
    severedPredecessorIds = Array(Set(severedPredecessorIds)).sorted()
    cancelledSuccessorIds = Array(Set(cancelledSuccessorIds)).sorted()
    rerootedSuccessorIds = Array(Set(rerootedSuccessorIds)).sorted()
    reminderUpsertIds = Array(Set(reminderUpsertIds)).sorted()
    affectedDependentIds = Array(Set(affectedDependentIds)).sorted()
  }
}

/// Local counterpart of sync's parent/child rollover reconciliation. A local
/// recurrence-clear must converge immediately; waiting for the device's own
/// CloudKit envelope to round-trip would leave local UI and peers disagreeing.
enum RecurrenceDisableReconciliation {
  static func apply(
    _ db: Database,
    taskId: String,
    spawnedFrom: String?,
    recurrenceGroupId: String?,
    recordedSuccessorId: String?,
    decisionVersion: String,
    now: String
  ) throws -> RecurrenceDisableEffects {
    var effects = RecurrenceDisableEffects()
    var visited: Set<String> = []

    if let predecessorId = spawnedFrom {
      guard let recurrenceGroupId else {
        throw StoreError.invariant(
          "generated task \(taskId) has no recurrence_group_id before recurrence disable")
      }
      let expected = TaskRecurrenceSuccessorID.make(
        parentTaskId: predecessorId, recurrenceGroupId: recurrenceGroupId)
      guard expected == taskId else {
        throw StoreError.invariant(
          "task \(taskId) is not the deterministic successor of \(predecessorId)")
      }
      if try severPredecessor(
        db, predecessorId: predecessorId, successorId: taskId,
        version: decisionVersion, now: now)
      {
        effects.taskUpsertIds.append(predecessorId)
        effects.severedPredecessorIds.append(predecessorId)
      }
    }

    var candidates = Set(
      try String.fetchAll(
        db, sql: "SELECT id FROM tasks WHERE spawned_from = ?1", arguments: [taskId]))
    if let recordedSuccessorId, recordedSuccessorId != taskId {
      candidates.insert(recordedSuccessorId)
    }
    for successorId in candidates.sorted() {
      try reconcileSuccessor(
        db, rootTaskId: taskId, parentId: taskId, successorId: successorId,
        decisionVersion: decisionVersion, now: now,
        visited: &visited, effects: &effects)
    }
    effects.normalize()
    return effects
  }

  /// End `predecessorId`'s record of `successorId` as its next occurrence:
  /// an authorized record becomes `ended`, a revoked one `none`. Returns
  /// `false`, writing nothing, when the predecessor is missing or records
  /// another task or none. Throws `StoreError.staleVersion` when `version`
  /// does not follow the predecessor's lifecycle stamp.
  static func severPredecessor(
    _ db: Database,
    predecessorId: String,
    successorId: String,
    version: String,
    now: String
  ) throws -> Bool {
    guard
      let row = try Row.fetchOne(
        db,
        sql:
          "SELECT recurrence_rollover_state, recurrence_successor_id, lifecycle_version, "
          + "recurrence_release_versions, version "
          + "FROM tasks WHERE id = ?1",
        arguments: [predecessorId])
    else { return false }
    let state: String = row[0]
    let recorded: String? = row[1]
    guard recorded == successorId, state == "authorized" || state == "revoked" else {
      return false
    }
    let lifecycleVersion: String = row[2]
    guard version > lifecycleVersion else {
      throw StoreError.staleVersion(entity: EntityName.task, id: predecessorId)
    }
    let authorization = try Hlc.parseCanonical(lifecycleVersion)
    let rowVersion = try Hlc.parseCanonical(row[4])
    var releases = try TaskRecurrenceReleases.decode(row[3], through: rowVersion)
    releases[successorId] = max(releases[successorId] ?? authorization, authorization)
    let serializedReleases = try TaskRecurrenceReleases.encode(releases)
    let nextState = state == "authorized" ? "ended" : "none"
    try db.execute(
      sql:
        "UPDATE tasks SET recurrence_rollover_state = ?1, "
        + "recurrence_successor_id = NULL, lifecycle_version = ?2, "
        + "version = MAX(version, ?2), updated_at = ?3, recurrence_release_versions = ?4 "
        + "WHERE id = ?5",
      arguments: [nextState, version, now, serializedReleases, predecessorId])
    return db.changesCount == 1
  }

  /// Settle `successorId`, generated from `parentId`, now that `rootTaskId`
  /// is leaving the series. A successor changed after the decision is released
  /// from its parent and kept; any other is withdrawn: cancelled, released,
  /// and its own successors settled the same way.
  ///
  /// Throws ``TaskLifecycleError/seriesEndBlockedByCompletedOccurrence(taskId:successorId:)``
  /// when the successor to withdraw is completed. Withdrawing is for an
  /// occurrence nobody finished; a completed one is a record of work done, and
  /// the caller's transaction must not commit a write that erases it.
  private static func reconcileSuccessor(
    _ db: Database,
    rootTaskId: String,
    parentId: String,
    successorId: String,
    decisionVersion: String,
    now: String,
    visited: inout Set<String>,
    effects: inout RecurrenceDisableEffects
  ) throws {
    guard visited.insert(successorId).inserted else {
      throw StoreError.invariant("recurrence successor lineage contains a cycle at \(successorId)")
    }
    guard
      let row = try Row.fetchOne(
        db,
        sql:
          "SELECT spawned_from, recurrence_group_id, content_version, schedule_version, "
          + "lifecycle_version, archive_version, version, "
          + "recurrence_successor_id, status FROM tasks WHERE id = ?1",
        arguments: [successorId])
    else { return }
    let spawnedFrom: String? = row[0]
    guard spawnedFrom == parentId else { return }
    guard let groupId: String = row[1] else {
      throw StoreError.invariant(
        "generated task \(successorId) has no recurrence_group_id")
    }
    let expected = TaskRecurrenceSuccessorID.make(
      parentTaskId: parentId, recurrenceGroupId: groupId)
    guard expected == successorId else {
      throw StoreError.invariant(
        "task \(successorId) is not the deterministic successor of \(parentId)")
    }

    let clocks = TaskRolloverRegisterClocks(
      content: row[2], schedule: row[3], lifecycle: row[4], archive: row[5])
    switch try TaskRolloverPolicy.resolveContradiction(
      decisionVersion: decisionVersion, childClocks: clocks)
    {
    case .rerootAdvancedSuccessor:
      let existingSchedule: String = row[3]
      let existingVersion: String = row[6]
      try db.execute(
        sql:
          "UPDATE tasks SET spawned_from = NULL, spawned_from_version = NULL, "
          + "schedule_version = ?1, version = ?2, updated_at = ?3 WHERE id = ?4",
        arguments: [
          max(existingSchedule, decisionVersion),
          max(existingVersion, decisionVersion), now, successorId,
        ])
      effects.taskUpsertIds.append(successorId)
      effects.rerootedSuccessorIds.append(successorId)

    case .cancelStableSuccessor:
      let descendantId: String? = row[7]
      let status: String = row[8]
      guard status != StatusName.completed else {
        throw TaskLifecycleError.seriesEndBlockedByCompletedOccurrence(
          taskId: rootTaskId, successorId: successorId)
      }
      // The parent stops recording this row in this transaction, so the row
      // drops its link with the cancel: a link is valid only while the parent
      // records it. The cancellation is derived from the parent's decision:
      // keep the child's authored lifecycle clock so a completion from
      // another device can still win.
      try db.execute(
        sql:
          "UPDATE tasks SET status = 'cancelled', completed_at = NULL, "
          + "recurrence_rollover_state = 'ended', recurrence_successor_id = NULL, "
          + "spawned_from = NULL, spawned_from_version = NULL, "
          + "schedule_version = ?1, version = MAX(version, ?1), updated_at = ?2 "
          + "WHERE id = ?3",
        arguments: [decisionVersion, now, successorId])
      effects.taskUpsertIds.append(successorId)
      effects.cancelledSuccessorIds.append(successorId)
      effects.reminderUpsertIds.append(
        contentsOf:
          try LifecycleReminders.cancelActiveReminders(
            db, taskId: TaskId(trusted: successorId), now: now,
            version: decisionVersion))
      let dependencies = try LifecycleDependencies.detachTaskDependencyEdges(
        db, taskId: TaskId(trusted: successorId))
      effects.affectedDependentIds.append(contentsOf: dependencies.affected)
      effects.deletedDependencyEdges.append(contentsOf: dependencies.deleted)

      var descendants = Set(
        try String.fetchAll(
          db, sql: "SELECT id FROM tasks WHERE spawned_from = ?1",
          arguments: [successorId]))
      if let descendantId, descendantId != successorId {
        descendants.insert(descendantId)
      }
      for childId in descendants.sorted() {
        try reconcileSuccessor(
          db, rootTaskId: rootTaskId, parentId: successorId, successorId: childId,
          decisionVersion: decisionVersion, now: now,
          visited: &visited, effects: &effects)
      }
    }
  }
}
