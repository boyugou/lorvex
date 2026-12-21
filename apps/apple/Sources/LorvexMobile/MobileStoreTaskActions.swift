import Foundation
import LorvexCore

extension MobileStore {
  func addTaskForToday(_ title: String) async throws {
    _ = try await createPlannedTask(
      TaskCreateDraft(title: title, plannedDate: try captureStorageDate(daysFromLogicalToday: 0)))
  }

  func createPlannedTask(_ draft: TaskCreateDraft) async throws -> LorvexTask {
    let task = try await core.createTask(draft)
    replaceKnownTask(task)
    feedbackProvider.playFeedback(.captureSubmitted)
    await refreshAfterTaskCreation()
    return task
  }

  /// A second capture can commit while the first is repainting the day.
  /// Serialize these reads and run a trailing pass for any later writes.
  func refreshAfterTaskCreation() async {
    invalidateTaskViews()
    invalidateReviewReads()
    await taskCreationSurfacesFlight.run(
      body: {
        if let today = try? await self.core.loadToday() { await self.adoptToday(today) }
        await self.reloadTaskListsAndCalendar()
        await self.reloadReviewEvidenceAfterTaskMutation()
      },
      afterDrain: {
        Task {
          await self.publishMobileSyncSurfaces()
          await self.rescheduleReminders()
          await self.updateBadge()
        }
      })
  }

  @discardableResult
  public func completeTask(_ id: LorvexTask.ID) async -> Bool {
    var before: [LorvexTask] = []
    let didMutate = await mutateTaskReturningToday(id: id) {
      before = await core.tasksBeforeFinishing([id])
      return try await core.completeTask(id: id)
    }
    if didMutate {
      feedbackProvider.playFeedback(.taskCompleted)
      offerReopenUndo(ids: [id], before: before, message: MobileUndoCopy.completed)
    }
    return didMutate
  }

  @discardableResult
  public func cancelTask(_ id: LorvexTask.ID) async -> Bool {
    var before: [LorvexTask] = []
    let result = await mutateTaskReturningToday(id: id) {
      before = await core.tasksBeforeFinishing([id])
      return try await core.cancelTask(id: id)
    }
    if result {
      feedbackProvider.playFeedback(.taskCancelled)
      offerReopenUndo(ids: [id], before: before, message: MobileUndoCopy.cancelled)
    }
    return result
  }

  @discardableResult
  public func reopenTask(_ id: LorvexTask.ID) async -> Bool {
    let result = await mutateTaskReturningToday(id: id) {
      try await core.reopenTask(id: id)
    }
    if result { feedbackProvider.playFeedback(.taskReopened) }
    return result
  }

  /// Permanently removes task `id` and everything attached to it (checklist,
  /// reminders, links). It cannot be taken back, so a caller asks first; there
  /// is no Undo offer. Once the core has deleted it, the read-back that
  /// confirms the deletion evicts every cached copy, so no list page, Today
  /// row, Calendar block, or open detail still shows it. Returns whether the
  /// delete committed.
  @discardableResult
  public func permanentlyDeleteTask(_ id: LorvexTask.ID) async -> Bool {
    let didDelete = await mutateTaskReturningToday(id: id) {
      try await core.permanentlyDeleteTask(id: id)
      return await todayAfterCommittedMutation(source: "ios.task.permanentDelete.reconcile")
    }
    if didDelete { await refreshTaskForRoute(id) }
    return didDelete
  }

  /// Complete `task`, or reopen it when it is already done. The freshest
  /// loaded copy decides which, since a calendar block may carry an older one.
  @discardableResult
  public func toggleTaskCompletion(_ task: LorvexTask) async -> Bool {
    let isDone = (resolveTask(task.id) ?? task).status == .completed
    return isDone ? await reopenTask(task.id) : await completeTask(task.id)
  }

  /// Start a task (`open → in_progress`) — put the "In Progress" marker on.
  /// A dependency-blocked start surfaces the core's typed error.
  @discardableResult
  public func startTask(_ id: LorvexTask.ID) async -> Bool {
    let result = await mutateTaskReturningToday(id: id) {
      try await core.startTask(id: id)
    }
    if result { feedbackProvider.playFeedback(.taskReopened) }
    return result
  }

  /// Pause a started task (`in_progress → open`). Its planned date, time, and
  /// defer count stay as they are.
  @discardableResult
  public func pauseTask(_ id: LorvexTask.ID) async -> Bool {
    let result = await mutateTaskReturningToday(id: id) {
      try await core.pauseTask(id: id)
    }
    if result { feedbackProvider.playFeedback(.taskReopened) }
    return result
  }

  /// Move a task to the product day `days` days after today.
  @discardableResult
  public func deferTask(_ id: LorvexTask.ID, byDays days: Int) async -> Bool {
    let didMutate = await mutateTaskReturningToday(id: id) {
      try await core.deferTask(id: id, until: storageDate(daysFromToday: days))
    }
    if didMutate {
      feedbackProvider.playFeedback(.taskDeferred)
    }
    return didMutate
  }

  /// Park an open task in the GTD Someday/Maybe bucket (`status = 'someday'`),
  /// leaving its list and dates intact. Mirrors the macOS "Move to Someday"
  /// action and the MCP `set_task_someday` tool; reversed via ``reopenTask(_:)``.
  @discardableResult
  public func markTaskSomeday(_ id: LorvexTask.ID) async -> Bool {
    let didMutate = await mutateTaskReturningTask(id: id) {
      try await core.markTaskSomeday(id: id)
    }
    if didMutate {
      feedbackProvider.playFeedback(.taskDeferred)
    }
    return didMutate
  }

  @discardableResult
  public func completeTasks(_ ids: [LorvexTask.ID]) async -> Bool {
    let uniqueIDs = stableUniqueTaskIDs(ids)
    guard !uniqueIDs.isEmpty else { return false }
    var before: [LorvexTask] = []
    let didMutate = await mutateTaskReturningToday(affectedIDs: uniqueIDs) {
      before = await core.tasksBeforeFinishing(uniqueIDs)
      return try await core.batchCompleteTasks(ids: uniqueIDs).snapshot
    }
    if didMutate {
      feedbackProvider.playFeedback(.taskCompleted)
      offerReopenUndo(ids: uniqueIDs, before: before, message: MobileUndoCopy.completed)
    }
    return didMutate
  }

  @discardableResult
  public func reopenTasks(_ ids: [LorvexTask.ID]) async -> Bool {
    let uniqueIDs = stableUniqueTaskIDs(ids)
    guard !uniqueIDs.isEmpty else { return false }
    let didMutate = await mutateTaskReturningToday(affectedIDs: uniqueIDs) {
      try await core.batchReopenTasks(ids: uniqueIDs).snapshot
    }
    if didMutate {
      feedbackProvider.playFeedback(.taskReopened)
    }
    return didMutate
  }

  @discardableResult
  public func deferTasksToTomorrow(_ ids: [LorvexTask.ID]) async -> Bool {
    let uniqueIDs = stableUniqueTaskIDs(ids)
    guard !uniqueIDs.isEmpty else { return false }
    let didMutate = await mutateTaskReturningToday(affectedIDs: uniqueIDs) {
      try await core.batchDeferTasks(ids: uniqueIDs, until: storageDate(daysFromToday: 1))
    }
    if didMutate {
      feedbackProvider.playFeedback(.taskDeferred)
    }
    return didMutate
  }

  func stableUniqueTaskIDs(_ ids: [LorvexTask.ID]) -> [LorvexTask.ID] {
    var seen = Set<LorvexTask.ID>()
    return ids.filter { seen.insert($0).inserted }
  }

  /// The product day `days` days after today as a storage-frame date. This
  /// stays stable when the iPhone's current zone differs from the synced
  /// product zone.
  private func storageDate(daysFromToday days: Int) throws -> Date {
    guard
      let date = PlannedDayBridge.storageDate(forLogicalDay: logicalTodayString, addingDays: days)
    else {
      throw LorvexCoreError.unsupportedOperation("Couldn't compute the deferred day.")
    }
    return date
  }

  /// The row actions for task `id` (``MobileTaskRowActions``). `afterSuccess`
  /// runs after an action that changed the task, for a host page that reloads
  /// itself, such as a scoped Tasks workspace (a list's screen among them).
  func rowActions(
    for id: LorvexTask.ID, afterSuccess: (@MainActor () async -> Void)? = nil
  ) -> MobileTaskRowActions {
    func then(_ action: @escaping @MainActor () async -> Bool) -> () async -> Void {
      {
        guard await action(), let afterSuccess else { return }
        await afterSuccess()
      }
    }
    return MobileTaskRowActions(
      complete: then { await self.completeTask(id) },
      reopen: then { await self.reopenTask(id) },
      start: then { await self.startTask(id) },
      pause: then { await self.pauseTask(id) },
      deferByDays: { days in
        guard await self.deferTask(id, byDays: days), let afterSuccess else { return }
        await afterSuccess()
      },
      lists: lists?.lists ?? [],
      moveToList: { listID in
        guard await self.moveTasks([id], toListID: listID), let afterSuccess else { return }
        await afterSuccess()
      },
      delegate: { action, reviewed in
        guard reviewed.id == id, await self.performDelegationAction(action, reviewing: reviewed),
          let afterSuccess
        else { return }
        await afterSuccess()
      })
  }

  func handOffReviewedTask(
    _ task: LorvexTask, request: String?, onCommitted: @MainActor () -> Void
  ) async -> Bool {
    await mutateTaskReturningTask(id: task.id) {
      let updated = try await core.delegateReviewedTask(task, request: request)
      onCommitted()
      return updated
    }
  }

  @discardableResult
  public func performDelegationAction(
    _ action: LorvexTaskDelegationAction, reviewing task: LorvexTask
  ) async -> Bool {
    await mutateTaskReturningTask(id: task.id) {
      try await core.performDelegationAction(action, reviewing: task)
    }
  }

  /// Plan task `id` for the local day `day` falls on (a task dropped on a
  /// Calendar day). Writes the planned date alone, so every other field keeps
  /// the value stored when the write lands. A move to another day clears the
  /// task's planned time; planning it for the day it already has keeps it.
  public func planTask(_ id: LorvexTask.ID, on day: Date) async {
    await mutateTaskReturningTask(id: id) {
      try await core.updateTask(
        TaskUpdateDraft(
          id: id, plannedDate: .set(PlannedDayBridge.storageDate(forLocalInstant: day))))
    }
  }

  /// Apply a recurring-task cancel for the chosen scope.
  /// `.thisOccurrence` cancels the current task and lets the series spawn its
  /// successor; `.all` removes the recurrence rule first so no successor is
  /// spawned, then cancels.
  @discardableResult
  public func cancelRecurringTask(id: LorvexTask.ID, scope: RecurringTaskCancelScope) async -> Bool {
    let result = await mutateTaskReturningToday(id: id) {
      var snapshot: TodaySnapshot?
      for operation in scope.coreOperations {
        switch operation {
        case .removeRecurrence:
          _ = try await core.removeTaskRecurrence(taskID: id)
        case .cancelTask:
          snapshot = try await core.cancelTask(id: id)
        }
      }
      guard let snapshot else { return try await core.loadToday() }
      return snapshot
    }
    if result { feedbackProvider.playFeedback(.taskCancelled) }
    return result
  }

}
