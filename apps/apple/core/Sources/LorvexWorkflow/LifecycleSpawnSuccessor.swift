import Foundation
import GRDB
import LorvexDomain
import LorvexStore

/// Real ``RecurrenceSpawnHandler`` that spawns the next recurrence occurrence
/// when a recurring task is completed (or skip-cancelled) and rewinds its
/// recorded direct successor when a completed recurring parent is reopened.
///
/// All side effects (successor row create/revive, tag/checklist/reminder
/// copy, recurrence rewind) stamp with the single
/// ``reminderVersion`` HLC the orchestrator forwards, so the entire recurrence
/// rollover ships as one HLC's worth of writes.
public struct LifecycleRecurrenceSpawnHandler: RecurrenceSpawnHandler {
  public init() {}

  public func spawnRecurrenceSuccessor(
    _ db: Database,
    taskId: TaskId,
    snapshot: LifecycleTaskSnapshot,
    activeReminders: [ActiveTaskReminder],
    now: String,
    reminderVersion: String
  ) throws -> SpawnedRecurrenceSuccessor? {
    guard
      let decision = try SpawnSuccessor.computeNextDueDate(
        db, snapshot: snapshot, now: now, parentTaskId: taskId.asString)
    else {
      return nil
    }

    guard let groupId = snapshot.recurrenceGroupId else {
      throw StoreError.invariant(
        "recurring task \(taskId.asString) has no recurrence_group_id")
    }
    let successorId = TaskRecurrenceSuccessorID.make(
      parentTaskId: taskId.asString, recurrenceGroupId: groupId)
    if let recordedId = snapshot.recurrenceSuccessorId, recordedId != successorId {
      throw StoreError.invariant(
        "task \(taskId.asString) records successor \(recordedId), expected deterministic id \(successorId)")
    }
    guard
      let instanceKey = Recurrence.generateInstanceKey(
        recurrenceGroupID: groupId,
        canonicalOccurrenceDate: decision.nextDueDate)
    else {
      throw StoreError.invariant(
        "could not derive recurrence instance key for task \(taskId.asString)")
    }
    let successorPlannedDate = SpawnSuccessor.computeSuccessorPlannedDate(
      snapshot: snapshot, nextDueDate: decision.nextDueDate)
    let successorAvailableFrom = SpawnSuccessor.computeSuccessorAvailableFrom(
      snapshot: snapshot, nextDueDate: decision.nextDueDate)

    let rowWrite = try SpawnSuccessor.createOrReviveSuccessorRow(
      db,
      parentId: taskId.asString,
      successorId: successorId,
      nextDueDate: decision.nextDueDate,
      spawnedRecurrence: decision.spawnedRecurrence,
      spawnedGroupId: groupId,
      instanceKey: instanceKey,
      successorPlannedDate: successorPlannedDate,
      successorAvailableFrom: successorAvailableFrom,
      parentLifecycleVersion: snapshot.lifecycleVersion,
      version: reminderVersion,
      now: now)

    try SpawnSuccessor.replaceRecurrenceExceptions(
      db,
      parentId: taskId.asString,
      successorId: successorId)

    let copiedTagEdges =
      rowWrite.inserted
      ? try SpawnSuccessor.copyTaskTags(
        db, parentId: taskId.asString, successorId: successorId,
        version: reminderVersion, now: now)
      : []
    let copiedChecklistItemIds =
      rowWrite.inserted
      ? try SpawnSuccessor.copyChecklistItems(
        db, parentId: taskId.asString, successorId: successorId,
        version: reminderVersion, now: now)
      : []
    let copiedReminderIds: [String]
    if rowWrite.inserted {
      copiedReminderIds = try SpawnSuccessor.copyReminders(
        db, snapshot: snapshot, successorId: successorId,
        nextDueDate: decision.nextDueDate,
        parentActiveReminders: activeReminders,
        version: reminderVersion, now: now)
    } else if let priorLifecycleVersion = rowWrite.priorLifecycleVersion {
      copiedReminderIds = try SpawnSuccessor.reviveRewindCancelledReminders(
        db, successorId: successorId,
        cancellationVersion: priorLifecycleVersion,
        version: reminderVersion, now: now)
    } else {
      copiedReminderIds = []
    }

    try SpawnSuccessor.authorizeParent(
      db, parentId: taskId.asString, successorId: successorId,
      version: reminderVersion)

    return SpawnedRecurrenceSuccessor(
      successorId: successorId,
      copiedTagEdges: copiedTagEdges,
      copiedChecklistItemIds: copiedChecklistItemIds,
      copiedReminderIds: copiedReminderIds)
  }

  public func cancelRecurringSuccessors(
    _ db: Database,
    taskId: TaskId,
    snapshot: LifecycleTaskSnapshot,
    now: String,
    reminderVersion: String
  ) throws -> SuccessorCancelOutcome {
    guard snapshot.recurrenceRolloverState == .authorized,
      let successorId = snapshot.recurrenceSuccessorId
    else {
      return SuccessorCancelOutcome(ids: [], sideEffects: .empty)
    }

    if let groupId = snapshot.recurrenceGroupId {
      let expectedId = TaskRecurrenceSuccessorID.make(
        parentTaskId: taskId.asString, recurrenceGroupId: groupId)
      guard successorId == expectedId else {
        throw StoreError.invariant(
          "task \(taskId.asString) records successor \(successorId), expected deterministic id \(expectedId)")
      }
    }

    guard
      let row = try Row.fetchOne(
        db,
        sql:
          "SELECT status, recurrence_rollover_state, spawned_from, spawned_from_version "
          + "FROM tasks WHERE id = ?1",
        arguments: [successorId])
    else {
      return SuccessorCancelOutcome(ids: [], sideEffects: .empty)
    }
    let rawStatus: String = row[0]
    guard let status = TaskStatus.parse(rawStatus) else {
      throw LifecycleStatus.invalidPersistedTaskStatus(
        taskId: TaskId(trusted: successorId), raw: rawStatus)
    }
    let rawRollover: String = row[1]
    guard let successorRollover = TaskRecurrenceRolloverState(rawValue: rawRollover) else {
      throw StoreError.invariant(
        "task \(successorId) has invalid recurrence_rollover_state \"\(rawRollover)\"")
    }
    let spawnedFrom: String? = row[2]
    guard spawnedFrom == taskId.asString else {
      throw StoreError.invariant(
        "task \(successorId) is not a direct successor of \(taskId.asString)")
    }
    let spawnedFromVersion: String? = row[3]
    guard spawnedFromVersion == snapshot.lifecycleVersion else {
      throw TaskLifecycleError.reopenBlockedByOtherGeneration(
        taskId: taskId.asString, successorId: successorId)
    }
    guard status.isActive, successorRollover == .none || successorRollover == .revoked else {
      throw TaskLifecycleError.reopenBlockedByAdvancedSuccessor(
        taskId: taskId.asString, successorId: successorId)
    }

    let activeDescendantExists =
      (try Int.fetchOne(
        db,
        sql:
          "WITH RECURSIVE descendants(id) AS ("
          + "SELECT id FROM tasks WHERE spawned_from = ?1 "
          + "UNION ALL "
          + "SELECT child.id FROM tasks child JOIN descendants parent "
          + "ON child.spawned_from = parent.id"
          + ") SELECT EXISTS(SELECT 1 FROM tasks t JOIN descendants d ON d.id = t.id "
          + "WHERE t.status IN (\(StatusName.activeStatusSqlList)))",
        arguments: [successorId])) ?? 0
    guard activeDescendantExists == 0 else {
      throw TaskLifecycleError.reopenBlockedByLaterOccurrence(taskId: taskId.asString)
    }

    let result = try LifecycleStatus.cancelRecurrenceSuccessorForReopen(
      db, taskId: TaskId(trusted: successorId), oldStatus: status,
      now: now, version: reminderVersion)

    return SuccessorCancelOutcome(
      ids: [successorId],
      sideEffects: SuccessorCancelSideEffects(
        cancelledReminderIds: result.cancelledReminderIds,
        deletedDependencyEdges: result.deletedDependencyEdges,
        affectedDependentIds: result.affectedDependentIds))
  }
}

// MARK: - Internal helpers (file-private namespace)

/// Spawn-successor implementation pieces, split by concern (next-due,
/// insert, copy, timezone) — landed in one file because the
/// surface is small and each helper is consumed only by the handler above.
enum SpawnSuccessor {

  struct SuccessorRowWrite {
    let inserted: Bool
    let priorLifecycleVersion: String?
  }

  struct NextDueDecision {
    let nextDueDate: String
    /// Recurrence rule the successor row should carry. Possibly
    /// `decrementRecurrenceCount`-modified if the original carried a finite
    /// COUNT.
    let spawnedRecurrence: String
  }

  /// Walk the EXDATE list past excluded dates, decrement COUNT, and surface the
  /// next successor anchor. Duplicate suppression belongs to the deterministic
  /// successor UUID, so this computation never hides an existing row that a
  /// re-completion must revive.
  static func computeNextDueDate(
    _ db: Database, snapshot: LifecycleTaskSnapshot, now: String, parentTaskId: String
  ) throws -> NextDueDecision? {
    guard let rule = snapshot.recurrence else { return nil }
    guard let cadenceAnchor = snapshot.canonicalOccurrenceDate else { return nil }

    let todayYmd = try Self.todayYmdInUserTimezone(db, now: now)

    let exclusionSet: Set<String>
    do {
      exclusionSet = try RecurrenceExceptionsRepo.parseExceptionDatesAsSet(
        snapshot.recurrenceExceptions)
    } catch {
      throw StoreError.serialization(
        "malformed recurrence_exceptions JSON: \(error)")
    }

    let maxExdateSkipIterations = 1000
    // Completion-anchored rules ignore the calendar cadence: the next due date
    // is INTERVAL units after the completion day (`todayYmd`), so a task closed
    // late slips forward instead of piling up missed occurrences. BYMONTHDAY
    // injection is skipped — positional keys are rejected for this anchor.
    let isCompletionAnchored =
      try CalendarRecurrence.recurrenceAnchorIsCompletion(recurrenceJson: rule)

    let enrichedRule: String
    let resolvedNextDueDate: String
    if isCompletionAnchored {
      enrichedRule = rule
      var candidateBase = todayYmd
      var found: String? = nil
      for _ in 0..<maxExdateSkipIterations {
        guard
          let candidate = try CalendarRecurrence.nextOccurrenceAfterCompletion(
            recurrenceJson: rule, completionYmd: candidateBase)
        else {
          break
        }
        // The next occurrence is never the one being completed: finishing the
        // occurrence just spawned, on the day it was spawned, measures the same
        // interval from the same day and would name that occurrence's own date,
        // and with it its own occurrence key. Another interval on. (An earlier
        // date is fine: a task completed ahead of its due date spawns the next
        // one a full interval from the completion day, which can precede it.)
        //
        // Nor an occurrence another task of the series already holds: a task
        // completed ahead of time can measure back to a date an earlier
        // occurrence kept its key for, and the series' unique occurrence key
        // would refuse the new row.
        if !exclusionSet.contains(candidate), candidate != cadenceAnchor,
          try Self.occurrenceKeyIsFree(
            db, groupId: snapshot.recurrenceGroupId, parentId: parentTaskId, date: candidate)
        {
          found = candidate
          break
        }
        candidateBase = candidate
      }
      guard let resolved = found else { return nil }
      resolvedNextDueDate = resolved
    } else {
      enrichedRule =
        (try CalendarRecurrence.injectBymonthday(
          recurrenceJson: rule, dueDateYmd: cadenceAnchor)) ?? rule
      var candidateAnchor = cadenceAnchor
      var nextDueDate: String? = nil
      for _ in 0..<maxExdateSkipIterations {
        guard
          let candidate = try CalendarRecurrence.nextOccurrenceStrictlyAfter(
            recurrenceJson: enrichedRule,
            baseDateYmd: candidateAnchor,
            todayYmd: todayYmd)
        else {
          break
        }
        // Two devices that completed one occurrence on different days can
        // leave a finished task on a later day of the series.
        if !exclusionSet.contains(candidate),
          try Self.occurrenceKeyIsFree(
            db, groupId: snapshot.recurrenceGroupId, parentId: parentTaskId, date: candidate)
        {
          nextDueDate = candidate
          break
        }
        candidateAnchor = candidate
      }
      guard let resolved = nextDueDate else { return nil }
      resolvedNextDueDate = resolved
    }

    guard
      let spawnedRecurrence = try CalendarRecurrence.decrementRecurrenceCount(
        recurrenceJson: enrichedRule)
    else {
      return nil
    }

    return NextDueDecision(
      nextDueDate: resolvedNextDueDate,
      spawnedRecurrence: spawnedRecurrence)
  }

  /// Whether no task other than the parent's own successor holds the occurrence
  /// key of `date` in the series.
  private static func occurrenceKeyIsFree(
    _ db: Database, groupId: String?, parentId: String, date: String
  ) throws -> Bool {
    guard let groupId,
      let key = Recurrence.generateInstanceKey(
        recurrenceGroupID: groupId, canonicalOccurrenceDate: date)
    else { return true }
    let successorId = TaskRecurrenceSuccessorID.make(
      parentTaskId: parentId, recurrenceGroupId: groupId)
    let owner = try String.fetchOne(
      db, sql: "SELECT id FROM tasks WHERE recurrence_instance_key = ?1", arguments: [key])
    return owner == nil || owner == successorId
  }

  /// Resolves today's date in the configured timezone: missing preference
  /// ⇒ system local, malformed preference ⇒ typed
  /// ``StoreError/validation``.
  ///
  /// Distinct from ``WorkflowTimezone/todayYmdForConn(_:now:)``: that helper
  /// substitutes the system identifier when the preference is missing
  /// (different DST-day-boundary semantics on hosts whose system zone differs
  /// from UTC). This helper passes `nil` straight through to the domain
  /// renderer when the preference is absent.
  static func todayYmdInUserTimezone(
    _ db: Database, now: String
  ) throws -> String {
    guard let nowDate = ReminderAnchor.parseRfc3339ToDate(now) else {
      throw StoreError.validation(
        "completion timestamp must be valid RFC3339: \(now)")
    }
    let rawTz: String? = try String.fetchOne(
      db,
      sql: "SELECT value FROM preferences WHERE key = 'timezone'")
    let timezoneName: String?
    if let raw = rawTz {
      switch Timezone.parseRequiredTimezonePreference(raw, key: "timezone") {
      case .success(let name):
        timezoneName = name
      case .failure(let error):
        throw StoreError.validation(error.description)
      }
    } else {
      timezoneName = nil
    }
    return Timezone.todayYmdForTimezoneName(
      now: nowDate,
      timezoneName: timezoneName,
      systemFallback: TimeZone.current)
  }

  // MARK: - planned-date and available-from leads

  /// The successor's planned date: as many days ahead of its occurrence date as
  /// the parent's was. See ``carryLead(of:from:to:)``.
  static func computeSuccessorPlannedDate(
    snapshot: LifecycleTaskSnapshot, nextDueDate: String
  ) -> String? {
    carryLead(of: snapshot.plannedDate, from: snapshot.canonicalOccurrenceDate, to: nextDueDate)
  }

  /// The successor's `available_from` (defer-until) date: as many days ahead of
  /// its occurrence date as the parent's was. See ``carryLead(of:from:to:)``.
  static func computeSuccessorAvailableFrom(
    snapshot: LifecycleTaskSnapshot, nextDueDate: String
  ) -> String? {
    carryLead(of: snapshot.availableFrom, from: snapshot.canonicalOccurrenceDate, to: nextDueDate)
  }

  /// `date` moved by the distance from `anchor` to `nextDueDate`. The cadence
  /// anchor is the reference because it never moves under deferral.
  ///
  /// Nil when `date` falls after `anchor`: a day past the occurrence is a
  /// postponement of that one occurrence, and carrying it over would keep every
  /// later one off its own day.
  private static func carryLead(
    of date: String?, from anchor: String?, to nextDueDate: String
  ) -> String? {
    guard let date, let anchor,
      let dateYmd = IsoDate.parse(date),
      let anchorYmd = IsoDate.parse(anchor),
      let nextDueYmd = IsoDate.parse(nextDueDate)
    else { return nil }
    let offsetDays = IsoDate.dayNumber(dateYmd) - IsoDate.dayNumber(anchorYmd)
    guard offsetDays <= 0 else { return nil }
    return IsoDate.addingDays(nextDueYmd, offsetDays).canonicalString
  }

  // MARK: - create / revive

  /// Create a direct successor or revive its previously-cancelled stable row.
  /// Returns `true` only for a fresh insert; callers use that bit to avoid
  /// duplicating child content on re-completion.
  ///
  /// A fresh row's content, lifecycle and archive clocks are the parent's from
  /// before the completion, not `version`. Another device may have completed
  /// the same occurrence earlier and worked on the successor since. This row
  /// only repeats what the parent held, so it must lose to that work when the
  /// two copies merge: with clocks of its own it would reopen a finished
  /// occurrence and bring back its old title. The schedule clock is `version`:
  /// the date is this completion's own result, and the later completion's date
  /// is kept.
  static func createOrReviveSuccessorRow(
    _ db: Database,
    parentId: String,
    successorId: String,
    nextDueDate: String,
    spawnedRecurrence: String,
    spawnedGroupId: String,
    instanceKey: String,
    successorPlannedDate: String?,
    successorAvailableFrom: String?,
    parentLifecycleVersion: String,
    version: String,
    now: String
  ) throws -> SuccessorRowWrite {
    if let existing = try Row.fetchOne(
      db,
      sql:
        "SELECT status, recurrence_rollover_state, spawned_from, version, lifecycle_version "
        + "FROM tasks WHERE id = ?1",
      arguments: [successorId])
    {
      let rawStatus: String = existing[0]
      guard let status = TaskStatus.parse(rawStatus) else {
        throw LifecycleStatus.invalidPersistedTaskStatus(
          taskId: TaskId(trusted: successorId), raw: rawStatus)
      }
      let rawRollover: String = existing[1]
      guard let rollover = TaskRecurrenceRolloverState(rawValue: rawRollover) else {
        throw StoreError.invariant(
          "task \(successorId) has invalid recurrence_rollover_state \"\(rawRollover)\"")
      }
      let spawnedFrom: String? = existing[2]
      // A contradictory parent decision may have re-rooted this reserved
      // deterministic id to preserve a concurrent edit. A later explicit
      // re-authorization is allowed to adopt that root again; an id owned by a
      // different parent remains a hard invariant failure.
      guard spawnedFrom == parentId || spawnedFrom == nil else {
        throw StoreError.invariant(
          "deterministic successor id \(successorId) belongs to a different parent")
      }
      guard status.isActive || (status == .cancelled && rollover == .ended) else {
        throw TaskLifecycleError.completeBlockedByAdvancedSuccessor(
          taskId: parentId, successorId: successorId)
      }
      let existingVersion: String = existing[3]
      guard version > existingVersion else {
        throw StoreError.staleVersion(entity: EntityName.task, id: successorId)
      }

      try db.execute(
        sql:
          "UPDATE tasks SET "
          + "status = 'open', completed_at = NULL, "
          + "due_date = ?1, planned_date = ?2, available_from = ?3, "
          + "planned_start_minutes = NULL, planned_end_minutes = NULL, "
          + "canonical_occurrence_date = ?1, recurrence = ?4, "
          + "recurrence_group_id = ?5, recurrence_instance_key = ?6, "
          + "spawned_from = ?7, spawned_from_version = ?8, "
          + "last_deferred_at = NULL, last_defer_reason = NULL, defer_count = 0, "
          + "recurrence_rollover_state = 'none', recurrence_successor_id = NULL, "
          + "schedule_version = ?8, lifecycle_version = ?8, "
          + "version = ?8, updated_at = ?9 "
          + "WHERE id = ?10 AND ?8 > version",
        arguments: [
          nextDueDate, successorPlannedDate, successorAvailableFrom,
          spawnedRecurrence, spawnedGroupId, instanceKey, parentId,
          version, now, successorId,
        ])
      guard db.changesCount == 1 else {
        throw StoreError.staleVersion(entity: EntityName.task, id: successorId)
      }
      return SuccessorRowWrite(
        inserted: false, priorLifecycleVersion: existing[4])
    }

    try db.execute(
      sql:
        "INSERT INTO tasks ("
        + "id, title, body, ai_notes, "
        + "status, list_id, priority, "
        + "due_date, planned_date, available_from, canonical_occurrence_date, "
        + "estimated_minutes, recurrence, recurrence_group_id, "
        + "recurrence_instance_key, spawned_from, spawned_from_version, "
        + "content_version, schedule_version, lifecycle_version, archive_version, "
        + "recurrence_rollover_state, version, created_at, updated_at, defer_count"
        + ") SELECT "
        + "?1, title, body, ai_notes, "
        + "'open', list_id, priority, "
        + "?2, ?10, ?11, ?2, "
        + "estimated_minutes, ?3, ?9, "
        + "?4, ?5, ?6, "
        + "content_version, ?6, ?12, archive_version, "
        + "'none', ?6, ?7, ?7, 0 "
        + "FROM tasks WHERE id = ?8",
      arguments: [
        successorId,
        nextDueDate,
        spawnedRecurrence,
        instanceKey,
        parentId,
        version,
        now,
        parentId,
        spawnedGroupId,
        successorPlannedDate,
        successorAvailableFrom,
        parentLifecycleVersion,
      ])
    guard db.changesCount == 1 else {
      throw StoreError.notFound(entity: EntityName.task, id: parentId)
    }
    return SuccessorRowWrite(inserted: true, priorLifecycleVersion: nil)
  }

  /// Finalize the parent's terminal rollover decision after the successor row
  /// and its generated children are durable in the same transaction.
  static func authorizeParent(
    _ db: Database, parentId: String, successorId: String, version: String
  ) throws {
    try db.execute(
      sql:
        "UPDATE tasks SET recurrence_rollover_state = 'authorized', "
        + "recurrence_successor_id = ?1, lifecycle_version = ?2, "
        + "schedule_version = ?2 "
        + "WHERE id = ?3 AND status IN ('completed', 'cancelled') "
        + "AND version = ?2 AND lifecycle_version = ?2",
      arguments: [successorId, version, parentId])
    guard db.changesCount == 1 else {
      throw StoreError.invariant(
        "could not authorize recurrence successor \(successorId) on parent \(parentId)")
    }
  }

  // MARK: - copy tags / checklist / reminders

  static func copyTaskTags(
    _ db: Database,
    parentId: String,
    successorId: String,
    version: String,
    now: String
  ) throws -> [CopiedTagEdge] {
    try db.execute(
      sql:
        "INSERT OR IGNORE INTO task_tags (task_id, tag_id, version, created_at) "
        + "SELECT ?1, tag_id, ?2, ?3 FROM task_tags WHERE task_id = ?4",
      arguments: [successorId, version, now, parentId])
    let tagIds = try String.fetchAll(
      db,
      sql: "SELECT tag_id FROM task_tags WHERE task_id = ?1",
      arguments: [successorId])
    return tagIds.map { tagId in
      CopiedTagEdge(
        taskId: successorId, tagId: tagId, version: version, createdAt: now)
    }
  }

  /// Carry the parent series' EXDATE registry onto the spawned successor so a
  /// future-dated skip survives across generations. Without this, completing an
  /// occurrence drops every recurrence exception — the next-date walk only
  /// protects the immediate slot, so a later generation would land on a skipped
  /// date. EXDATE rows are PK-only (no version/HLC); they ride to sync inside
  /// the successor's task payload, whose projection rebuilds them from this
  /// table via json_group_array.
  static func replaceRecurrenceExceptions(
    _ db: Database,
    parentId: String,
    successorId: String
  ) throws {
    try db.execute(
      sql: "DELETE FROM task_recurrence_exceptions WHERE task_id = ?1",
      arguments: [successorId])
    try db.execute(
      sql:
        "INSERT INTO task_recurrence_exceptions (task_id, exception_date) "
        + "SELECT ?1, exception_date FROM task_recurrence_exceptions WHERE task_id = ?2",
      arguments: [successorId, parentId])
  }

  static func copyChecklistItems(
    _ db: Database,
    parentId: String,
    successorId: String,
    version: String,
    now: String
  ) throws -> [String] {
    let parentItems = try Row.fetchAll(
      db,
      sql:
        "SELECT position, text, id FROM task_checklist_items "
        + "WHERE task_id = ?1 ORDER BY position ASC",
      arguments: [parentId])
    var copied: [String] = []
    copied.reserveCapacity(parentItems.count)
    for row in parentItems {
      let position: Int64 = row[0]
      let text: String = row[1]
      let itemId = TaskRecurrenceSuccessorID.makeChild(
        successorId: successorId, sourceId: row[2])
      try db.execute(
        sql:
          "INSERT INTO task_checklist_items "
          + "(id, task_id, position, text, completed_at, version, created_at, updated_at) "
          + "VALUES (?1, ?2, ?3, ?4, NULL, ?5, ?6, ?6)",
        arguments: [itemId, successorId, position, text, version, now])
      copied.append(itemId)
    }
    return copied
  }

  /// Copy parent-active reminders to the successor, advancing each reminder by
  /// the parent→successor calendar-day delta in the user's anchored timezone so
  /// its local wall-clock time survives a DST transition between the two due
  /// dates. A raw `days * 86400` UTC shift would drift the reminder ±1h when a
  /// DST boundary falls between the dates; a calendar-day add preserves both the
  /// wall clock and the day offset, and reduces to `days * 86400` whenever no
  /// boundary is crossed. A deferral past the occurrence moved the reminders
  /// with the planned day, and that postponement belongs to this occurrence
  /// alone (see ``carryLead(of:from:to:)``), so it is taken back out of them.
  /// A reminder whose recomputed time has passed is copied too, as one that
  /// already rang (``settlePastReminders(_:ids:now:)``): a reminder the evening
  /// before, on a task completed after that evening came, would otherwise be
  /// gone from every later occurrence. A malformed stored or computed timestamp
  /// surfaces as ``StoreError/validation`` rather than silently dropping the
  /// reminder.
  static func copyReminders(
    _ db: Database,
    snapshot: LifecycleTaskSnapshot,
    successorId: String,
    nextDueDate: String,
    parentActiveReminders: [ActiveTaskReminder],
    version: String,
    now: String
  ) throws -> [String] {
    var copied: [String] = []
    guard let parentDue = snapshot.dueDate else { return copied }
    guard let parentDueYmd = IsoDate.parse(parentDue) else {
      throw StoreError.validation(
        "spawn_successor: corrupt parent due_date \(parentDue)")
    }
    guard let successorDueYmd = IsoDate.parse(nextDueDate) else {
      throw StoreError.validation(
        "spawn_successor: corrupt next_due_date \(nextDueDate)")
    }

    let deltaDays = IsoDate.dayNumber(successorDueYmd) - IsoDate.dayNumber(parentDueYmd)
    let anchoredZone =
      TimeZone(identifier: try WorkflowTimezone.anchoredTimezoneName(db))
      ?? TimeZone(secondsFromGMT: 0)!
    var cal = Calendar(identifier: .gregorian)
    cal.locale = Locale(identifier: "en_US_POSIX")
    cal.timeZone = anchoredZone

    var postponedDay: Int?
    if let planned = snapshot.plannedDate.flatMap(IsoDate.parse),
      IsoDate.dayNumber(planned) > IsoDate.dayNumber(parentDueYmd)
    {
      postponedDay = IsoDate.dayNumber(planned)
    }
    let lastDeferral = snapshot.lastDeferredAt.flatMap(ReminderAnchor.parseRfc3339ToDate)

    for reminder in parentActiveReminders {
      let reminderAtStr = reminder.reminderAt
      guard let reminderDt = ReminderAnchor.parseRfc3339ToDate(reminderAtStr) else {
        throw StoreError.validation(
          "spawn_successor: corrupt parent reminder_at \"\(reminderAtStr)\"")
      }
      var deltaDays = deltaDays
      if let postponedDay, let lastDeferral {
        let on = cal.dateComponents([.year, .month, .day], from: reminderDt)
        let reminderDay = IsoDate.dayNumber(
          IsoDate.YMD(year: on.year ?? 0, month: on.month ?? 0, day: on.day ?? 0))
        if reminderDt > lastDeferral {
          deltaDays = IsoDate.dayNumber(successorDueYmd) - postponedDay
        } else if reminderDay > IsoDate.dayNumber(parentDueYmd) {
          // It rang on a day an earlier deferral had moved the task to.
          deltaDays = IsoDate.dayNumber(successorDueYmd) - reminderDay
        }
      }
      guard
        let successorReminderDt = cal.date(
          byAdding: .day, value: deltaDays, to: reminderDt)
      else {
        throw StoreError.validation(
          "spawn_successor: could not shift reminder_at \"\(reminderAtStr)\" "
            + "by \(deltaDays) days")
      }

      let reminderId = TaskRecurrenceSuccessorID.makeChild(
        successorId: successorId, sourceId: reminder.id)
      let successorReminderAt = SyncTimestampFormat.formatSyncTimestamp(
        successorReminderDt)
      let (originalLocalTime, originalTz) =
        try ReminderAnchor.resolveTaskReminderLocalAnchorForUtc(
          db, reminderUtc: successorReminderDt)
      try db.execute(
        sql:
          "INSERT INTO task_reminders ("
          + "id, task_id, reminder_at, original_local_time, original_tz, "
          + "dismissed_at, cancelled_at, version, created_at"
          + ") VALUES (?1, ?2, ?3, ?4, ?5, NULL, NULL, ?6, ?7)",
        arguments: [
          reminderId,
          successorId,
          successorReminderAt,
          originalLocalTime,
          originalTz,
          version,
          now,
        ])
      copied.append(reminderId)
    }
    try settlePastReminders(db, ids: copied, now: now)
    return copied
  }

  /// Mark those of `ids` whose time has passed as delivered on this device, so
  /// that none is reported as due.
  private static func settlePastReminders(_ db: Database, ids: [String], now: String) throws {
    guard let instant = ReminderAnchor.parseRfc3339ToDate(now) else {
      throw StoreError.validation("spawn_successor: corrupt `now` timestamp \"\(now)\"")
    }
    let stamp = SyncTimestampFormat.formatSyncTimestamp(instant)
    for id in ids {
      try db.execute(
        sql:
          "INSERT INTO task_reminder_delivery_state (reminder_id, delivery_state, updated_at) "
          + "SELECT id, 'delivered', ?2 FROM task_reminders WHERE id = ?1 AND reminder_at <= ?2 "
          + "ON CONFLICT(reminder_id) DO UPDATE SET delivery_state = excluded.delivery_state, "
          + "updated_at = excluded.updated_at",
        arguments: [id, stamp])
    }
  }

  /// Re-enable only reminders cancelled by the exact parent-reopen lifecycle
  /// generation. User-cancelled reminders carry a different HLC and remain
  /// cancelled. One whose time has passed comes back as already delivered.
  static func reviveRewindCancelledReminders(
    _ db: Database,
    successorId: String,
    cancellationVersion: String,
    version: String,
    now: String
  ) throws -> [String] {
    let ids = try String.fetchAll(
      db,
      sql:
        "SELECT id FROM task_reminders WHERE task_id = ?1 "
        + "AND dismissed_at IS NULL AND cancelled_at IS NOT NULL "
        + "AND version = ?2 AND ?3 > version "
        + "ORDER BY id ASC",
      arguments: [successorId, cancellationVersion, version])
    guard !ids.isEmpty else { return [] }

    let placeholders = Sql.sqlCsvPlaceholders(ids.count)
    var arguments: [DatabaseValueConvertible] = [version]
    arguments.append(contentsOf: ids)
    try db.execute(
      sql:
        "UPDATE task_reminders SET cancelled_at = NULL, version = ? "
        + "WHERE id IN (\(placeholders)) AND ? > version",
      arguments: StatementArguments(arguments + [version]))
    try settlePastReminders(db, ids: ids, now: now)
    return try String.fetchAll(
      db,
      sql:
        "SELECT id FROM task_reminders WHERE id IN (\(placeholders)) "
        + "AND version = ? ORDER BY id ASC",
      arguments: StatementArguments(ids + [version]))
  }
}
