import Foundation
import GRDB
import LorvexDomain
import LorvexRuntime
import LorvexStore
import LorvexSync
import LorvexWorkflow

extension SwiftLorvexCoreService {
  // MARK: - Batch

  public func batchCompleteTasks(ids: [LorvexTask.ID]) async throws -> TaskBatchLifecycleResult {
    try batchLifecycle(ids: ids, operation: nil) { db, hlc, deviceId, id in
      // A cancelled task cannot go straight to completed (a single complete_task refuses it), so
      // the batch skips it like a missing or finished one instead of aborting the rest.
      if let row = try TaskRepo.Read.getTask(db, taskId: TaskId(trusted: id)),
        TaskStatus.parse(row.core.status) == .cancelled
      {
        return .skipped
      }
      return try self.recordTransition(db, hlc: hlc, deviceId: deviceId, id: id, operation: "complete") {
        // A repeat whose next occurrence already moved on refuses after its status
        // is written; the savepoint rolls back that one task and the batch goes on.
        var completed = false
        try db.inSavepoint {
          let result: CompletionLifecycleTransitionResult
          do {
            result = try LifecycleTransitions.applyCompletionTransition(
              db, taskId: TaskId(trusted: id), now: SyncTimestampFormat.syncTimestampNow(),
              reminderVersion: hlc.nextVersionString())
          } catch TaskLifecycleError.completeBlockedByAdvancedSuccessor {
            return .rollback
          }
          guard result.updated else { return .rollback }
          try self.enqueueUpsert(db, hlc: hlc, deviceId: deviceId, kind: .task, entityId: id)
          try self.flushLifecyclePlan(
            db, hlc: hlc, deviceId: deviceId, plan: LifecycleSyncPlan.from(completion: result))
          completed = true
          return .commit
        }
        return completed
      }
    }
  }

  public func batchReopenTasks(ids: [LorvexTask.ID]) async throws -> TaskBatchLifecycleResult {
    try batchLifecycle(ids: ids, operation: "batch_reopen") { db, hlc, deviceId, id in
      guard let row = try TaskRepo.Read.getTask(db, taskId: TaskId(trusted: id)) else {
        return .skipped
      }
      guard let oldStatus = TaskStatus.parse(row.core.status) else { return .skipped }
      // A finished occurrence whose next occurrence has moved on refuses to
      // reopen after its status is already written, so each task runs in a
      // savepoint: a refused one is rolled back and skipped like a missing or
      // open one, and the rest of the batch still reopens.
      var outcome = BatchLifecycleMutationOutcome.skipped
      try db.inSavepoint {
        let result: ReopenLifecycleTransitionResult
        do {
          result = try LifecycleTransitions.applyReopenTransition(
            db, taskId: TaskId(trusted: id), oldStatus: oldStatus,
            now: SyncTimestampFormat.syncTimestampNow(), reminderVersion: hlc.nextVersionString())
        } catch TaskLifecycleError.reopenBlockedByAdvancedSuccessor,
          TaskLifecycleError.reopenBlockedByOtherGeneration,
          TaskLifecycleError.reopenBlockedByLaterOccurrence
        {
          return .rollback
        }
        guard result.updated else { return .rollback }
        try self.enqueueUpsert(db, hlc: hlc, deviceId: deviceId, kind: .task, entityId: id)
        try self.flushLifecyclePlan(
          db, hlc: hlc, deviceId: deviceId, plan: LifecycleSyncPlan.from(reopen: result))
        outcome = .changed
        return .commit
      }
      return outcome
    }
  }

  public func batchDeferTasks(
    _ moves: [TaskDeferralMove], reason: String?, note: String?
  ) async throws -> TaskBatchLifecycleResult {
    let reason = try Self.normalizedDeferField(reason, field: "reason")
    let note = try Self.normalizedDeferField(note, field: "note")
    var days: [LorvexTask.ID: String] = [:]
    for move in moves {
      let day = try Self.dayKey(move.until)
      for id in move.ids { days[id] = day }
    }
    return try batchLifecycle(ids: moves.flatMap(\.ids), operation: nil) { db, hlc, deviceId, id in
      guard let day = days[id] else { return .skipped }
      return try self.recordTransition(
        db, hlc: hlc, deviceId: deviceId, id: id, operation: "defer",
        detail: DeferChangelogDetail(structuredReason: reason, note: note)
      ) {
        try self.deferTaskInTransaction(
          db, hlc: hlc, deviceId: deviceId, id: id, plannedDay: day, reason: reason
        ).updated
      }
    }
  }

  public func deferUnscheduledTasks(in proposal: DayTimesProposal) async throws -> TaskBatchLifecycleResult {
    guard let tomorrow = LorvexDateFormatters.ymdUTCAddingDays(proposal.date, days: 1) else {
      throw LorvexCoreError.validation(field: "date", message: "Invalid schedule date.")
    }
    var seen = Set<LorvexTask.ID>()
    let ids = proposal.unscheduled.map(\.id).filter { seen.insert($0).inserted }
    var changes: [ReviewTaskChange] = []
    var batch = try batchLifecycle(
      ids: ids, operation: nil,
      eligibleIDs: { db in proposal.unchangedTasks(in: try Self.loadTodaySnapshot(db)) }
    ) { db, hlc, deviceId, id in
      try self.recordTransition(db, hlc: hlc, deviceId: deviceId, id: id, operation: "defer") {
        guard let row = try TaskRepo.Read.getTask(db, taskId: TaskId(trusted: id)),
          let change = try self.deferForPlan(db, hlc: hlc, deviceId: deviceId, row: row, day: tomorrow)
        else { return false }
        changes.append(change)
        return true
      }
    }
    batch.planChanges = changes
    return batch
  }

  private enum BatchLifecycleMutationOutcome {
    case changed
    case skipped
  }

  /// Defer or complete one task of a batch and log it with the task before and after, as a single
  /// one is, so each task of the batch can be reviewed and put back alone.
  private func recordTransition(
    _ db: Database, hlc: HlcSession, deviceId: String, id: LorvexTask.ID, operation: String,
    detail: DeferChangelogDetail? = nil, _ transition: () throws -> Bool
  ) throws -> BatchLifecycleMutationOutcome {
    guard try TaskRepo.Read.getTask(db, taskId: TaskId(trusted: id)) != nil else { return .skipped }
    var changed = false
    _ = try applyLifecycleTransition(
      db, hlc: hlc, deviceId: deviceId, id: id, operation: operation, deferDetail: detail
    ) { _, _, _ in
      changed = try transition()
      return changed
    }
    return changed ? .changed : .skipped
  }

  /// `operation` names the one log row of the whole batch; nil when `mutate` logs each task itself.
  private func batchLifecycle(
    ids: [LorvexTask.ID],
    operation: String?,
    eligibleIDs: ((Database) throws -> Set<LorvexTask.ID>)? = nil,
    _ mutate: (Database, HlcSession, String, LorvexTask.ID) throws -> BatchLifecycleMutationOutcome
  ) throws -> TaskBatchLifecycleResult {
    try withWrite { db, hlc, deviceId in
      var changedIds: [LorvexTask.ID] = []
      var changedTasks: [LorvexTask] = []
      var skipped: [LorvexTask.ID] = []
      let eligible = try eligibleIDs?(db)
      for id in ids {
        if let eligible, !eligible.contains(id) {
          skipped.append(id)
          continue
        }
        switch try mutate(db, hlc, deviceId, id) {
        case .changed:
          changedIds.append(id)
          // Capture the enriched task in the same transaction as its mutation so
          // the caller never re-reads it after commit (where a concurrent delete
          // could drop a task the batch actually changed).
          changedTasks.append(
            try SwiftLorvexTaskDeserializers.task(
              try TaskResponse.loadEnrichedTaskJSON(db, taskId: TaskId(trusted: id))))
        case .skipped:
          skipped.append(id)
        }
      }
      if let operation, !changedIds.isEmpty {
        try self.writeChangelogRow(
          db,
          ChangelogEntry(
            operation: operation, entityId: changedIds.first, entityIds: changedIds,
            summary: "\(operation): \(changedIds.count) task\(changedIds.count == 1 ? "" : "s")"),
          deviceId: deviceId)
      }
      return TaskBatchLifecycleResult(
        snapshot: try Self.loadTodaySnapshot(db),
        changedIDs: changedIds,
        changedTasks: changedTasks,
        skipped: skipped)
    }
  }

  public func batchCreateTasks(_ drafts: [TaskCreateDraft]) async throws -> [LorvexTask] {
    try withWrite { db, hlc, deviceId in
      let inputs = try drafts.map { draft -> TaskCreateInput in
        let plannedTime = Self.plannedTimePatches(draft.plannedTime.map { .set($0) } ?? .unset)
        return TaskCreateInput(
          title: draft.title,
          listId: draft.listID.map { .set($0) } ?? .unset,
          priority: .set(
            UInt8(draft.priority.tier)),
          dueDate: try draft.dueDate.map { .set(try Self.dayKey($0)) } ?? .unset,
          estimatedMinutes: draft.estimatedMinutes.map { .set(UInt32(clamping: max(0, $0))) } ?? .unset,
          tags: draft.tags,
          body: .set(draft.notes),
          rawInput: draft.rawInput.map { .set($0) } ?? .unset,
          dependsOn: draft.dependsOn,
          recurrenceJson: try Self.recurrencePatch(draft.recurrence),
          plannedDate: try draft.plannedDate.map { .set(try Self.dayKey($0)) } ?? .unset,
          plannedStartTime: plannedTime.start,
          plannedEndTime: plannedTime.end,
          availableFrom: try draft.availableFrom.map { .set(try Self.dayKey($0)) } ?? .unset)
      }
      let result = try TaskBatchCreate.batchCreateTasks(
        db, hlc: hlc, input: BatchCreateTasksInput(ids: nil, tasks: inputs, includeAdvice: false))
      try self.flushBatchCreateEffects(db, hlc: hlc, deviceId: deviceId, effects: result.syncEffects)
      try self.writeChangelogRow(
        db,
        ChangelogEntry(
          operation: "batch_create", entityId: result.createdIds.first,
          entityIds: result.createdIds, summary: result.summary),
        deviceId: deviceId)
      return try SwiftLorvexTaskDeserializers.tasks(result.createdTasks)
    }
  }

  public func createTaskRecordForMcp(
    _ spec: TaskRecordCreateSpec
  ) async throws -> (task: LorvexTask, similar: [SimilarTask]) {
    try withWrite { db, hlc, deviceId in
      let task = try self.createTaskRecordInTx(db, hlc: hlc, deviceId: deviceId, spec: spec)
      let existing = try SimilarTasks(db, excluding: [task.id])
      return (task, Self.similarTasks(to: task, from: spec, in: existing))
    }
  }

  /// The tasks already there that say the same as a new one. A task written back
  /// from an export, or one already over, is not a new thing to do and has none.
  private static func similarTasks(
    to task: LorvexTask, from spec: TaskRecordCreateSpec, in existing: SimilarTasks
  ) -> [SimilarTask] {
    spec.originalID == nil && task.status.isActive ? existing.matches(task.title) : []
  }

  public func batchCreateTaskRecordsForMcp(
    _ specs: [TaskRecordCreateSpec], includeAdvice: Bool
  ) async throws -> [McpTaskRecordCreateOutcome] {
    try withWrite { db, hlc, deviceId in
      var outcomes: [McpTaskRecordCreateOutcome] = []
      outcomes.reserveCapacity(specs.count)
      for spec in specs {
        do {
          let task = try StoreTransactions.withSavepoint(db, "batch_create_task_record") { db in
            try self.createTaskRecordInTx(db, hlc: hlc, deviceId: deviceId, spec: spec)
          }
          outcomes.append(.created(task: task, similar: [], advice: []))
        } catch  where Self.isWriteFunnelControlFlow(error) {
          // Not a per-row failure: the whole transaction is stale/refused and
          // `withWrite` owns the cutover/LWW retry. The same errors were
          // previously raised inside each row's own private transaction,
          // invisible to the per-row loop.
          throw error
        } catch {
          outcomes.append(.failed(reference: spec.reference, error: error))
        }
      }
      let created = Set(outcomes.compactMap { if case .created(let task, _, _) = $0 { task.id } else { nil } })
      let existing = try SimilarTasks(db, excluding: created)
      return try zip(specs, outcomes).map { spec, outcome in
        guard case .created(let task, _, _) = outcome else { return outcome }
        let advice =
          includeAdvice
          ? TaskCreateAdvice.buildTaskIntakeAdvice(
            task: try TaskResponse.loadEnrichedTaskJSON(db, taskId: TaskId(trusted: task.id))
          ).compactMap(Self.taskIntakeAdviceItem(from:)) : []
        return .created(
          task: task, similar: Self.similarTasks(to: task, from: spec, in: existing), advice: advice)
      }
    }
  }

  /// One complete task-record create inside an open write transaction: the
  /// id-preserving import arm (when `originalID` is set) or the ordinary create
  /// arm, then the requested lifecycle transition, historical timestamps, and —
  /// on the ordinary arm only — the initial checklist (the import arm's
  /// checklist is part of its record write). Mirrors the single `create_task`
  /// composition exactly, one savepoint-atomic row at a time.
  private func createTaskRecordInTx(
    _ db: Database, hlc: HlcSession, deviceId: String, spec: TaskRecordCreateSpec
  ) throws -> LorvexTask {
    if let originalID = spec.originalID {
      let exported = ExportTask(
        id: originalID, title: spec.title, notes: spec.notes,
        priority: spec.priority.rawValue,
        status: (spec.status ?? .open).rawValue, dueDate: nil, plannedDate: nil,
        plannedStartTime: spec.plannedTime.map { TimeOfDay.rangeBoundString($0.lowerBound) },
        plannedEndTime: spec.plannedTime.map { TimeOfDay.rangeBoundString($0.upperBound) },
        availableFrom: nil, estimatedMinutes: spec.estimatedMinutes, tags: spec.tags,
        rawInput: spec.rawInput, dependsOn: spec.dependsOn,
        listID: spec.listID,
        checklist: spec.checklistTexts.enumerated().map {
          ExportChecklistItem(position: $0.offset, text: $0.element, completed: false)
        })
      let didImport = try importTaskRecordInTx(
        db, hlc: hlc, deviceId: deviceId, task: exported, priority: spec.priority,
        dueDate: spec.dueDate, plannedDate: spec.plannedDate,
        availableFrom: spec.availableFrom, dependenciesToApply: spec.dependsOn ?? [])
      guard didImport else {
        // Same id already live → return it untouched (idempotent re-create);
        // tombstoned → conflict, matching the single-create surface. Any other
        // load failure propagates rather than masquerading as the conflict.
        do {
          return try SwiftLorvexTaskDeserializers.task(
            try TaskResponse.loadEnrichedTaskJSON(db, taskId: TaskId(trusted: originalID)))
        } catch StoreError.notFound {
          throw LorvexCoreError.conflict(
            message:
              "That original_id belongs to a deleted task. Omit original_id to create a new task.")
        }
      }
      if let recurrence = spec.recurrence {
        try setTaskRecurrenceInTx(
          db, hlc: hlc, deviceId: deviceId, taskID: originalID, rule: recurrence)
      }
      if !spec.reminders.isEmpty {
        try setTaskRemindersInTx(
          db, hlc: hlc, deviceId: deviceId, taskID: originalID, reminderAts: spec.reminders)
      }
      // A `.cancelled` / `.inProgress` export was created `.open`; transition it
      // through the same guarded lifecycle funnel the live tools use. The export
      // holds the task that followed a repeating one, and an ordinary cancel
      // would create another.
      if spec.status == .cancelled, spec.recurrence != nil {
        try restoreImportedTaskLifecycleStateInTx(
          db, hlc: hlc, deviceId: deviceId, id: originalID, status: .cancelled)
      } else if spec.status == .cancelled {
        _ = try applyLifecycleTransition(
          db, hlc: hlc, deviceId: deviceId, id: originalID, operation: "cancel"
        ) { db, hlc, deviceId in
          try self.applyCancelMutation(db, hlc: hlc, deviceId: deviceId, id: originalID)
        }
      } else if spec.status == .inProgress {
        _ = try applyLifecycleTransition(
          db, hlc: hlc, deviceId: deviceId, id: originalID, operation: "start"
        ) { db, hlc, deviceId in
          try self.applyStartMutation(db, hlc: hlc, deviceId: deviceId, id: originalID)
        }
      }
      try restoreSpecTimestampsInTx(db, hlc: hlc, deviceId: deviceId, id: originalID, spec: spec)
      return try SwiftLorvexTaskDeserializers.task(
        try TaskResponse.loadEnrichedTaskJSON(db, taskId: TaskId(trusted: originalID)))
    }

    let task = try createTaskInTx(
      db, hlc: hlc, deviceId: deviceId,
      draft: TaskCreateDraft(
        title: spec.title,
        notes: spec.notes,
        listID: spec.listID,
        priority: spec.priority,
        estimatedMinutes: spec.estimatedMinutes,
        dueDate: spec.dueDate,
        plannedDate: spec.plannedDate,
        plannedTime: spec.plannedTime,
        availableFrom: spec.availableFrom,
        tags: spec.tags,
        dependsOn: spec.dependsOn,
        rawInput: spec.rawInput,
        recurrence: spec.recurrence),
      reminders: spec.reminders)
    switch spec.status {
    case .none, .open:
      break
    case .completed:
      _ = try applyLifecycleTransition(
        db, hlc: hlc, deviceId: deviceId, id: task.id, operation: "complete"
      ) { db, hlc, deviceId in
        try self.applyCompletionMutation(db, hlc: hlc, deviceId: deviceId, id: task.id)
      }
    case .cancelled:
      _ = try applyLifecycleTransition(
        db, hlc: hlc, deviceId: deviceId, id: task.id, operation: "cancel"
      ) { db, hlc, deviceId in
        try self.applyCancelMutation(db, hlc: hlc, deviceId: deviceId, id: task.id)
      }
    case .inProgress:
      _ = try applyLifecycleTransition(
        db, hlc: hlc, deviceId: deviceId, id: task.id, operation: "start"
      ) { db, hlc, deviceId in
        try self.applyStartMutation(db, hlc: hlc, deviceId: deviceId, id: task.id)
      }
    case .someday:
      _ = try markTaskSomedayInTx(db, hlc: hlc, deviceId: deviceId, id: task.id)
    }
    try restoreSpecTimestampsInTx(db, hlc: hlc, deviceId: deviceId, id: task.id, spec: spec)
    return try addTaskChecklistItemsInTx(
      db, hlc: hlc, deviceId: deviceId, taskID: task.id, texts: spec.checklistTexts)
  }

  /// Errors that are `withWrite`-funnel control flow (storage-cutover retry and
  /// the LWW stale/superseded family that re-runs the transaction at a
  /// dominating clock). They must propagate out of the per-row savepoint loop so
  /// the funnel can retry the whole batch; everything else is a per-row failure.
  private static func isWriteFunnelControlFlow(_ error: any Error) -> Bool {
    switch error {
    case is StorageCutoverDuringWrite: return true
    case StoreError.staleVersion, StoreError.versionSuperseded: return true
    case EnqueueError.versionSuperseded: return true
    default: return false
    }
  }

  /// Apply a spec's optional historical `created_at` / `completed_at` inside the
  /// open transaction; a spec without either is a no-op.
  private func restoreSpecTimestampsInTx(
    _ db: Database, hlc: HlcSession, deviceId: String, id: LorvexTask.ID,
    spec: TaskRecordCreateSpec
  ) throws {
    guard spec.createdAt != nil || spec.completedAt != nil else { return }
    try restoreImportedTaskMetadataInTx(
      db, hlc: hlc, deviceId: deviceId, id: id, archivedAt: nil, deferCount: nil,
      lastDeferReason: nil, lastDeferredAt: nil, completedAt: spec.completedAt,
      createdAt: spec.createdAt, updatedAt: nil)
  }

  public func batchUpdateTasks(_ drafts: [TaskUpdateDraft]) async throws -> [LorvexTask] {
    try withWrite { db, hlc, deviceId in
      let updates = try drafts.map { draft -> TaskUpdateInput in
        if let title = draft.title, title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
          throw LorvexCoreError.emptyTitle
        }
        let plannedTime = Self.plannedTimePatches(draft.plannedTime)
        return TaskUpdateInput(
          id: draft.id,
          title: draft.title.map { .set($0) } ?? .unset,
          body: draft.notes.map { .set($0) } ?? .unset,
          listId: draft.listID.map { .set($0) } ?? .unset,
          tagsSet: draft.tags,
          priority: draft.clearsPriority
            ? .clear
            : draft.priority.map { .set(UInt8($0.tier)) } ?? .unset,
          dueDate: try Self.formatTaskDatePatch(draft.dueDate),
          estimatedMinutes: Self.estimatedMinutesPatch(draft.estimatedMinutes),
          dependsOn: draft.dependsOn,
          plannedDate: try Self.formatTaskDatePatch(draft.plannedDate),
          plannedStartTime: plannedTime.start,
          plannedEndTime: plannedTime.end,
          availableFrom: try Self.formatTaskDatePatch(draft.availableFrom))
      }
      var beforeSyncPayloads: [String: JSONValue] = [:]
      for id in Set(updates.map(\.id)) {
        beforeSyncPayloads[id] = try OutboxEnqueue.readEntityPayloadSnapshot(
          db, entityType: EntityName.task, entityId: id)
      }
      let result = try TaskBatchUpdate.batchUpdateTasksInTransaction(
        db, hlc: hlc, input: BatchUpdateTasksInput(updates: updates))
      // Every requested task comes back in request order; a row whose update left it as it
      // was wrote nothing, and a batch that changed nothing leaves no sync or changelog row.
      if !result.updatedIds.isEmpty {
        var registerIntents: [String: TaskRegisterIntent] = [:]
        for (id, before) in beforeSyncPayloads {
          let after = try OutboxEnqueue.readEntityPayloadSnapshot(
            db, entityType: EntityName.task, entityId: id)
          registerIntents[id] = try TaskRegisterIntent.authoredRegisters(
            between: before, and: after)
        }
        try self.flushTaskUpdateEffects(
          db, hlc: hlc, deviceId: deviceId, effects: result.syncEffects,
          primaryRegisterIntents: registerIntents)
        // One row for each task with the task before and after, as a single update has, so each can
        // be reviewed and put back alone.
        let before = Dictionary(uniqueKeysWithValues: zip(updates.map(\.id), result.beforeTasks))
        for (id, after) in zip(result.updatedIds, result.updatedTasks) {
          try self.writeChangelogRow(
            db,
            ChangelogEntry(
              operation: "update", entityId: id,
              summary: "Updated task '\(TaskResponse.taskTitle(after))'",
              before: before[id], after: after),
            deviceId: deviceId)
        }
      }
      return try SwiftLorvexTaskDeserializers.tasks(
        TaskResponse.loadEnrichedTasksJSON(db, taskIds: updates.map(\.id)))
    }
  }

  public func batchMoveTasks(ids: [LorvexTask.ID], toListID listID: LorvexList.ID) async throws
    -> TaskBatchMoveResult
  {
    try withWrite { db, hlc, deviceId in
      try TaskClassification.validateTaskListExists(db, listId: ListId(trusted: listID))
      let listName = try ListRepo.getList(db, id: ListId(trusted: listID))?.name ?? listID
      let now = SyncTimestampFormat.syncTimestampNow()
      var moved: [JSONValue] = []
      var unchanged: [JSONValue] = []
      var skipped: [LorvexTask.ID] = []
      moved.reserveCapacity(ids.count)
      for id in ids {
        guard let row = try TaskRepo.Read.getTask(db, taskId: TaskId(trusted: id)) else {
          skipped.append(id)
          continue
        }
        guard row.core.listId != listID else {
          unchanged.append(try TaskResponse.loadEnrichedTaskJSON(db, taskId: TaskId(trusted: id)))
          continue
        }
        let before = try TaskResponse.loadEnrichedTaskJSON(db, taskId: TaskId(trusted: id))
        let version = hlc.nextVersionString()
        try db.execute(
          sql: """
            UPDATE tasks
            SET list_id = ?, content_version = ?, version = ?, updated_at = ?
            WHERE id = ? AND ? > version
            """,
          arguments: [listID, version, version, now, id, version])
        guard db.changesCount > 0 else {
          skipped.append(id)
          continue
        }
        let after = try TaskResponse.loadEnrichedTaskJSON(db, taskId: TaskId(trusted: id))
        moved.append(after)
        try self.enqueueUpsert(
          db, deviceId: deviceId, kind: .task, entityId: id, version: version,
          registerIntent: .task(.content))
        // One row for each task with the task before and after, so each can be put back alone.
        try self.writeChangelogRow(
          db,
          ChangelogEntry(
            operation: "move", entityId: id,
            summary: "Moved task '\(TaskResponse.taskTitle(after))' to list '\(listName)'",
            before: before, after: after),
          deviceId: deviceId)
      }
      return TaskBatchMoveResult(
        moved: try SwiftLorvexTaskDeserializers.tasks(moved),
        skipped: skipped,
        alreadyInList: try SwiftLorvexTaskDeserializers.tasks(unchanged))
    }
  }
}

extension SwiftLorvexCoreService {
  public func batchCancelTasks(ids: [LorvexTask.ID], cancelSeries: Bool) async throws
    -> TaskBatchCancelByIdResult
  {
    try withWrite { db, hlc, deviceId in
      if ids.isEmpty {
        throw StoreError.validation("batch_cancel_tasks requires at least one ID")
      }
      var cancelledIds: [String] = []
      var cancelledTasks: [JSONValue] = []
      var skipped: [String] = []
      var syncPlans: [LifecycleSyncPlan] = []
      let now = SyncTimestampFormat.syncTimestampNow()

      for id in ids {
        let typedId = TaskId(trusted: id)
        guard let row = try TaskRepo.Read.getTask(db, taskId: typedId) else {
          skipped.append(id)
          continue
        }
        guard let status = TaskStatus.parse(row.core.status) else {
          skipped.append(id)
          continue
        }
        // An explicit id cancel applies to any non-terminal task — open,
        // in_progress (started), or someday. Only an already-terminal
        // (completed / cancelled) task is skipped as a no-op.
        guard status.isActive else {
          skipped.append(id)
          continue
        }
        let before = try TaskResponse.loadEnrichedTaskJSON(db, taskId: typedId)

        // A repeat whose next occurrence already moved on, or whose series
        // holds a completed later occurrence, refuses after its status is
        // written; the savepoint rolls back that one task and the batch goes
        // on.
        var cancelled: CancelLifecycleTransitionResult?
        try db.inSavepoint {
          let result: CancelLifecycleTransitionResult
          do {
            result = try LifecycleTransitions.applyCancelTransition(
              db, taskId: typedId, now: now,
              reminderVersion: hlc.nextVersionString(),
              cancelSeries: cancelSeries,
              seriesClearVersion: cancelSeries ? hlc.nextVersionString() : nil)
          } catch TaskLifecycleError.cancelBlockedByAdvancedSuccessor,
            TaskLifecycleError.seriesEndBlockedByCompletedOccurrence
          {
            return .rollback
          }
          guard result.updated else { return .rollback }
          try self.enqueueUpsert(db, hlc: hlc, deviceId: deviceId, kind: .task, entityId: id)
          try self.flushRecurrenceDisableEffects(
            db, hlc: hlc, deviceId: deviceId, effects: result.seriesEndEffects)
          cancelled = result
          return .commit
        }
        guard let cancelled else {
          skipped.append(id)
          continue
        }
        syncPlans.append(LifecycleSyncPlan.from(cancel: cancelled))
        cancelledIds.append(id)
        let after = try TaskResponse.loadEnrichedTaskJSON(db, taskId: typedId)
        cancelledTasks.append(after)
        try self.logCancellation(db, deviceId: deviceId, id: id, before: before, after: after)
      }

      if !cancelledIds.isEmpty {
        for plan in syncPlans {
          try self.flushLifecyclePlan(db, hlc: hlc, deviceId: deviceId, plan: plan)
        }
      }
      return TaskBatchCancelByIdResult(
        cancelled: try SwiftLorvexTaskDeserializers.tasks(cancelledTasks),
        skipped: skipped)
    }
  }

  public func batchCancelTasksInList(
    listID: LorvexList.ID, statuses: [String]?, cancelSeries: Bool
  ) async throws -> [LorvexTask] {
    try withWrite { db, hlc, deviceId in
      let parsedStatuses = try statuses?.map { try BatchCancelStatus.parse($0) }
      let input = BatchCancelInListInput(
        listId: ListId(trusted: listID),
        statuses: parsedStatuses,
        cancelSeries: cancelSeries
      )
      let result = try TaskBatchCancel.batchCancelTasksInList(db, hlc: hlc, input: input)
      guard !result.taskIds.isEmpty else { return [] }
      try self.flushBatchCancelEffects(
        db, hlc: hlc, deviceId: deviceId, effects: result.syncEffects)
      // Enrich the cancelled tasks in this same transaction; a post-commit
      // re-read could miss one a concurrent delete removed.
      let cancelledTasks = try zip(result.taskIds, result.beforeTasks).map { id, before in
        let after = try TaskResponse.loadEnrichedTaskJSON(db, taskId: id)
        try self.logCancellation(db, deviceId: deviceId, id: id.asString, before: before, after: after)
        return after
      }
      return try SwiftLorvexTaskDeserializers.tasks(cancelledTasks)
    }
  }

  /// Log one task of a batch as a single cancellation is, with the task before and after.
  private func logCancellation(
    _ db: Database, deviceId: String, id: LorvexTask.ID, before: JSONValue, after: JSONValue
  ) throws {
    try writeChangelogRow(
      db,
      ChangelogEntry(
        operation: "cancel", entityId: id,
        summary: Self.lifecycleSummary(operation: "cancel", after: after), before: before, after: after),
      deviceId: deviceId)
  }

  /// The key a task's day is stored under. A day is a UTC midnight (``PlannedDayBridge``). A caller that
  /// passes an instant of the person's day stores another day in some time zones, so a debug build,
  /// and with it every test, refuses one.
  static func dayKey(_ day: Date) throws -> String {
    #if DEBUG
      guard day.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 86_400) == 0 else {
        throw LorvexCoreError.validation(
          field: "day", message: "\(day) is an instant. Convert it with PlannedDayBridge.storageDate.")
      }
    #endif
    return LorvexDateFormatters.ymdUTC.string(from: day)
  }

  static func formatTaskDatePatch(_ patch: Patch<Date>) throws -> Patch<String> {
    switch patch {
    case .unset:
      return .unset
    case .clear:
      return .clear
    case .set(let date):
      return .set(try dayKey(date))
    }
  }

  /// The `planned_start_time` and `planned_end_time` patches for a planned
  /// time: both `HH:MM` (the end may be `24:00`), both cleared, or both left
  /// alone.
  static func plannedTimePatches(_ patch: Patch<Range<Int>>)
    -> (start: Patch<String>, end: Patch<String>)
  {
    switch patch {
    case .unset:
      return (.unset, .unset)
    case .clear:
      return (.clear, .clear)
    case .set(let time):
      return (
        .set(TimeOfDay.rangeBoundString(time.lowerBound)),
        .set(TimeOfDay.rangeBoundString(time.upperBound))
      )
    }
  }

  static func estimatedMinutesPatch(_ patch: Patch<Int>) -> Patch<UInt32> {
    switch patch {
    case .unset:
      return .unset
    case .clear:
      return .clear
    case .set(let value):
      return .set(UInt32(clamping: max(0, value)))
    }
  }
}
