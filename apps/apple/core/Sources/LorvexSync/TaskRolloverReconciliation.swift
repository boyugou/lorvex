import GRDB
import LorvexDomain
import LorvexStore

/// Cross-record convergence for a recurring task parent's durable rollover
/// decision and its deterministic successor row.
enum TaskRolloverReconciliation {
  private struct ReconciledSuccessor {
    let row: TaskSyncRow
    var projectsCancellation = false

    func repairIntent(comparedTo original: TaskSyncRow) throws -> TaskRegisterIntent {
      var intent = try row.changedRegisters(comparedTo: original)
      if projectsCancellation { intent.remove(.lifecycle) }
      return intent
    }
  }

  /// Hold an early successor until the exact parent authorization clock has
  /// arrived. A parent tombstone is terminal authority and lets apply re-root
  /// the surviving successor instead of waiting forever.
  static func deferralReason(
    _ db: Database, envelope: SyncEnvelope
  ) throws -> DeferralReason? {
    guard envelope.operation == .upsert, envelope.entityType == .task,
      case .object(let object)? = ParsedPayload.read(envelope.payload),
      case .string(let parentId)? = object["spawned_from"],
      case .string(let rawAuthorization)? = object["spawned_from_version"]
    else { return nil }
    guard let authorization = try? Hlc.parseCanonical(rawAuthorization) else {
      throw ApplyError.invalidPayload(
        "task \(envelope.entityId) spawned_from_version must be a canonical HLC")
    }
    guard let parent = try TaskSyncRow.load(db, id: parentId) else {
      if let tombstone = try Tombstone.getTombstone(
        db, entityType: EntityName.task, entityId: parentId)
      {
        guard let tombstoneClock = try? Hlc.parseCanonical(tombstone.version) else {
          throw ApplyError.invalidPayload("task \(parentId) has a corrupt tombstone version")
        }
        if tombstoneClock >= authorization { return nil }
      }
      return .missingDependency(entityType: .task, entityId: parentId)
    }
    guard let parentClock = try? Hlc.parseCanonical(parent.lifecycleVersion) else {
      throw ApplyError.invalidPayload(
        "task \(parentId) has a corrupt lifecycle_version")
    }
    if parentClock < authorization {
      return .aggregateInvariantBlocked(
        entityType: .task, entityId: parentId,
        invariant: "successor authorization \(rawAuthorization) has not arrived on its parent")
    }
    return nil
  }

  /// Reconcile an incoming successor against the current parent decision before
  /// writing it. The deferral preflight guarantees a live parent is never older
  /// than `spawned_from_version` here.
  static func reconcileIncoming(
    _ db: Database, row: TaskSyncRow
  ) throws -> (row: TaskSyncRow, repairIntent: TaskRegisterIntent, projectsCancellation: Bool) {
    guard let parentId = row.spawnedFrom else { return (row, [], false) }
    guard let parent = try TaskSyncRow.load(db, id: parentId) else {
      guard
        let tombstone = try Tombstone.getTombstone(
          db, entityType: EntityName.task, entityId: parentId)
      else {
        throw ApplyError.invalidPayload(
          "task \(row.id) successor parent disappeared after dependency preflight")
      }
      var survivor = row
      try survivor.reRootSuccessor(at: tombstone.version)
      return (survivor, try survivor.changedRegisters(comparedTo: row), false)
    }
    let reconciled = try reconcile(child: row, parent: parent, releasedSuccessorId: nil)
    return (reconciled.row, try reconciled.repairIntent(comparedTo: row), reconciled.projectsCancellation)
  }

  /// The successor a parent stopped recording in the write that turned
  /// `before` into `after`, when that is all the write did to the parent: it
  /// was finished and authorized the successor before, and is finished the
  /// same way after, recording no successor, with its schedule register
  /// untouched.
  ///
  /// Only a device that holds the successor writes this, in the transaction
  /// that takes the successor out of the series (its repeat turned off, or
  /// its series cancelled), so the successor's own record carries what became
  /// of it. Any other end of an authorization returns `nil`: the parent
  /// reopened, completed again, or taken out of the series itself, each of
  /// which changes its status, its completion time or its schedule register.
  static func releasedSuccessorId(before: TaskSyncRow?, after: TaskSyncRow) -> String? {
    guard let before, before.recurrenceRolloverState == "authorized",
      let successorId = before.recurrenceSuccessorId,
      after.recurrenceRolloverState == "ended", after.recurrenceSuccessorId == nil,
      after.status == before.status, after.completedAt == before.completedAt,
      after.scheduleVersion == before.scheduleVersion
    else { return nil }
    return successorId
  }

  /// After a parent decision lands, normalize every already-materialized direct
  /// successor and its independently-synced dependent graph. The caller returns
  /// typed repair targets so the host re-emits every normalized record before
  /// acknowledging CloudKit.
  ///
  /// `releasedSuccessorId` names the successor this apply released
  /// (``releasedSuccessorId(before:after:)``). It is not cancelled here: its
  /// own record decides, and a cancel worked out from the parent's record
  /// would outlast that record whenever the parent's is applied first,
  /// cancelling on every device a task whose repeat was only turned off.
  static func reconcileDescendants(
    _ db: Database, parentId: String, applyTs: String, releasedSuccessorId: String?
  ) throws -> [TaskGraphRepairTarget] {
    guard var parent = try TaskSyncRow.load(db, id: parentId) else { return [] }
    var changed: [TaskGraphRepairTarget] = []

    // CloudKit does not order records across identities. The successor Delete
    // can therefore arrive before the parent snapshot that authorized it. If
    // that tombstone is at least as new as the authorization clock, the durable
    // delete is the terminal fact and the parent must not retain an authorization
    // pointing at a missing child. An older tombstone is superseded history: keep
    // the authorization so the later child Upsert can clear it normally.
    if parent.recurrenceRolloverState == "authorized",
      let successorId = parent.recurrenceSuccessorId,
      try TaskSyncRow.load(db, id: successorId) == nil,
      let tombstone = try Tombstone.getTombstone(
        db, entityType: EntityName.task, entityId: successorId)
    {
      guard let tombstoneVersion = try? Hlc.parseCanonical(tombstone.version),
        let authorizationVersion = try? Hlc.parseCanonical(parent.lifecycleVersion)
      else {
        throw ApplyError.invalidPayload(
          "task \(parentId) or successor \(successorId) has a non-canonical rollover clock")
      }
      if tombstoneVersion >= authorizationVersion {
        let original = parent
        try parent.endAuthorizationForDeletedSuccessor(at: tombstone.version)
        try ApplyTask.writeReconciledTask(db, row: parent)
        changed.append(
          .taskUpsert(
            taskId: parentId,
            registerIntent: try parent.changedRegisters(comparedTo: original)))
      }
    }

    var ids = Set(
      try String.fetchAll(
        db.cachedStatement(sql: "SELECT id FROM tasks WHERE spawned_from = ?"),
        arguments: [parentId]))
    if let successorId = parent.recurrenceSuccessorId, successorId != parentId {
      ids.insert(successorId)
    }
    for id in ids.sorted() {
      guard let child = try TaskSyncRow.load(db, id: id) else { continue }
      let reconciled = try reconcile(
        child: child, parent: parent, releasedSuccessorId: releasedSuccessorId)
      if reconciled.row != child {
        try ApplyTask.writeReconciledTask(db, row: reconciled.row)
        changed.append(
          .taskUpsert(taskId: id, registerIntent: try reconciled.repairIntent(comparedTo: child)))
        changed += try TaskGraphReconciliation.repairTargetsAfterTaskWrite(
          db, taskId: id, applyTs: applyTs)
      }
    }
    return TaskGraphRepairTarget.coalesced(changed)
  }

  private static func reconcile(
    child: TaskSyncRow, parent: TaskSyncRow, releasedSuccessorId: String?
  ) throws -> ReconciledSuccessor {
    if child.spawnedFrom == parent.id {
      guard let groupId = child.recurrenceGroupId,
        TaskRecurrenceSuccessorID.make(
          parentTaskId: parent.id, recurrenceGroupId: groupId) == child.id
      else {
        throw ApplyError.invalidPayload(
          "task \(child.id) is not the deterministic successor of \(parent.id)")
      }
    }
    if parent.recurrenceRolloverState == "authorized"
      || parent.recurrenceRolloverState == "revoked"
    {
      guard let groupId = parent.recurrenceGroupId,
        let recorded = parent.recurrenceSuccessorId,
        TaskRecurrenceSuccessorID.make(
          parentTaskId: parent.id, recurrenceGroupId: groupId) == recorded
      else {
        throw ApplyError.invalidPayload(
          "task \(parent.id) has a non-deterministic recurrence_successor_id")
      }
    }
    // A previously re-rooted advanced successor is independent unless the
    // parent explicitly re-authorizes its reserved deterministic identity.
    if child.spawnedFrom == nil,
      !(parent.recurrenceRolloverState == "authorized"
        && parent.recurrenceSuccessorId == child.id)
    {
      return ReconciledSuccessor(row: child)
    }
    let authorized =
      parent.recurrenceRolloverState == "authorized"
      && parent.recurrenceSuccessorId == child.id
    var result = child
    if authorized {
      // An independent row outside the parent's series does not take the
      // link here: a link is valid only inside the parent's series, and a
      // row linked outside it fails inbound validation. The row rejoins when
      // a record carrying both the series and the link wins its schedule
      // register; until then the parent names a successor that does not link
      // back.
      if child.spawnedFrom == nil, child.recurrenceGroupId != parent.recurrenceGroupId {
        return ReconciledSuccessor(row: child)
      }
      try result.acceptAuthorization(
        parentId: parent.id, parentVersion: parent.lifecycleVersion,
        reviveIfDominated: true)
      return ReconciledSuccessor(row: result)
    }

    // A parent can withdraw an unfinished occurrence. A completion is a
    // separate fact authored on the child, even when it arrives at an older
    // clock than the unrelated parent decision.
    if child.status == StatusName.completed {
      try result.reRootSuccessor(at: parent.lifecycleVersion)
      return ReconciledSuccessor(row: result)
    }

    // A genuine edit that causally follows the contradicting parent decision is
    // preserved as an independent task. A pristine generated row is retained in
    // a cancelled form so re-completion can revive the exact deterministic id.
    let resolution: TaskRolloverContradictionResolution
    do {
      resolution = try TaskRolloverPolicy.resolveContradiction(
        decisionVersion: parent.lifecycleVersion,
        childClocks: TaskRolloverRegisterClocks(
          content: result.contentVersion, schedule: result.scheduleVersion,
          lifecycle: result.lifecycleVersion, archive: result.archiveVersion))
    } catch {
      throw ApplyError.invalidPayload(
        "task \(child.id) rollover register clocks are invalid: \(error)")
    }
    switch resolution {
    case .rerootAdvancedSuccessor:
      try result.reRootSuccessor(at: parent.lifecycleVersion)
      return ReconciledSuccessor(row: result)
    case .cancelStableSuccessor:
      // The parent's author took this row out of the series in the same
      // write, so the row's own record decides what became of it.
      if child.id == releasedSuccessorId { return ReconciledSuccessor(row: child) }
      // A later authorization of the same task ID is a different generation.
      if child.spawnedFrom == parent.id,
        let releasedThrough = parent.recurrenceReleases[child.id],
        let authorization = child.spawnedFromVersion,
        try Hlc.parseCanonical(authorization) <= releasedThrough
      {
        return ReconciledSuccessor(row: child)
      }
      try result.projectRevokedSuccessorCancellation(at: parent.lifecycleVersion)
      return ReconciledSuccessor(row: result, projectsCancellation: true)
    }
  }
}
