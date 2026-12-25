import Foundation
import LorvexCore

extension MobileStore {
  func addWelcomeTask(_ title: String) async throws {
    let task = try await addTaskForToday(title)
    selectedTab = .today
    routePath = []
    captureReceipt = MobileCaptureReceipt(tasks: [task], lists: lists?.lists ?? [])
  }

  @discardableResult
  func addTaskForToday(_ title: String) async throws -> LorvexTask {
    try await createPlannedTask(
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
    scheduleTaskSearchUpdate()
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

  /// The next occurrence of a repeating task takes over its title and notes, so words still being
  /// written are saved first. ``cancelTask(_:)`` and the others that finish a task do the same.
  @discardableResult
  public func completeTask(_ id: LorvexTask.ID) async -> Bool {
    guard await openWriting.save(for: id) else { return false }
    var before: [LorvexTask] = []
    let didMutate = await mutateTaskReturningToday(id: id, changesSearch: true) {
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
    guard await openWriting.save(for: id) else { return false }
    var before: [LorvexTask] = []
    let result = await mutateTaskReturningToday(id: id, changesSearch: true) {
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
    // Leaving Completed can dismiss the editor holding the latest notes.
    guard await openWriting.save(for: id) else { return false }
    let result = await mutateTaskReturningToday(id: id, changesSearch: true) {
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
    let didDelete = await mutateTaskReturningToday(id: id, changesSearch: true) {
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

  /// Start a task (`open → in_progress`) — put the "Started" marker on.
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
    await rescheduleTasks([id], to: .day(try dayKey(daysFromToday: days)))
  }

  /// Moves `ids` to a day or to Someday, and offers to take the move back.
  private func rescheduleTasks(
    _ ids: [LorvexTask.ID], to makeDestination: @autoclosure () throws -> ReviewTaskDestination
  ) async -> Bool {
    var offer: (changes: [ReviewTaskChange], message: String)?
    let didMutate = await mutateTaskReturningToday(id: ids.count == 1 ? ids[0] : nil, affectedIDs: ids) {
      let destination = try makeDestination()
      let moved = try await core.rescheduleTasks(ids, to: destination)
      offer = (moved.planChanges, MobileReviewCalmCopy.moved(to: destination, tomorrow: try dayKey(daysFromToday: 1)))
      return moved.snapshot
    }
    if didMutate {
      feedbackProvider.playFeedback(.taskDeferred)
      if let offer, !offer.changes.isEmpty { offerPlanUndo(offer.changes, message: offer.message) }
    }
    return didMutate
  }

  /// Park an open task in the GTD Someday/Maybe bucket (`status = 'someday'`),
  /// leaving its list and dates intact. Mirrors the macOS "Move to Someday"
  /// action and the MCP `set_task_someday` tool.
  @discardableResult
  public func markTaskSomeday(_ id: LorvexTask.ID) async -> Bool {
    await rescheduleTasks([id], to: .someday)
  }

  @discardableResult
  public func completeTasks(_ ids: [LorvexTask.ID]) async -> Bool {
    let uniqueIDs = stableUniqueTaskIDs(ids)
    guard !uniqueIDs.isEmpty else { return false }
    for id in uniqueIDs { guard await openWriting.save(for: id) else { return false } }
    var before: [LorvexTask] = []
    let didMutate = await mutateTaskReturningToday(affectedIDs: uniqueIDs, changesSearch: true) {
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
    for id in uniqueIDs { guard await openWriting.save(for: id) else { return false } }
    let didMutate = await mutateTaskReturningToday(affectedIDs: uniqueIDs, changesSearch: true) {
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
    return await rescheduleTasks(uniqueIDs, to: .day(try dayKey(daysFromToday: 1)))
  }

  func stableUniqueTaskIDs(_ ids: [LorvexTask.ID]) -> [LorvexTask.ID] {
    var seen = Set<LorvexTask.ID>()
    return ids.filter { seen.insert($0).inserted }
  }

  /// The product day `days` days after today. This stays stable when the
  /// iPhone's current zone differs from the synced product zone.
  private func dayKey(daysFromToday days: Int) throws -> String {
    guard let key = LorvexDateFormatters.ymdUTCAddingDays(logicalTodayString, days: days) else {
      throw LorvexCoreError.unsupportedOperation("Couldn't compute the deferred day.")
    }
    return key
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
    guard await openWriting.save(for: id) else { return false }
    let result = await mutateTaskReturningToday(id: id, changesSearch: true) {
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
