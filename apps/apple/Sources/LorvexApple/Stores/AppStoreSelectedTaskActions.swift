import Foundation
import LorvexCore
import LorvexDomain
import SwiftUI

extension AppStore {
  /// The refresh tail shared by the single-task mutations, run once the write
  /// has committed: refresh the list surfaces, reload the Tasks workspace if
  /// it is loaded, the review's task lists if Review is on screen, and the
  /// calendar window if the Calendar is, re-read the selected task for the
  /// inspector, then publish the Apple sync surfaces. A read that fails is
  /// logged rather than presented, and the steps after it still run, since
  /// the write is stored. Defined once so callers can't drift on which
  /// surfaces they reload; animation stays with the caller.
  func afterSelectedTaskMutation() async {
    await reconcileAfterCommittedMutation(source: "macos.task.surfaces.reconcile") {
      try await refreshListSurfaces()
    }
    await reloadTaskWorkspaceAfterCommittedMutation()
    await reloadReviewEvidenceIfShown()
    await reloadCalendarTimelineIfShown()
    await reloadSelectedTaskAfterMutation()
    await republishSurfacesAfterLocalMutation()
  }

  /// The review pages list tasks a change can move: the day's done and
  /// still-open tasks, the week's overdue and pushed ones. While Review is on
  /// screen, a task completed or reopened from its rows (or by ⌘Z) moves
  /// between those lists right away. A failed read keeps what is shown.
  func reloadReviewEvidenceIfShown() async {
    guard selection == .reviews else { return }
    let date = selectedReviewDate
    let anchor = weeklyReviewAnchor
    let day = try? await core.loadDaySummary(date: date)
    let week = try? await core.getWeeklyReviewSnapshot(weekOf: anchor)
    lorvexAnimated(LorvexDesign.Motion.standard) {
      if let day, selectedReviewDate == date { dayReviewEvidence = day }
      if let week, weeklyReviewAnchor == anchor { weeklyReview = week }
    }
  }
}

extension AppStore {
  func saveSelectedTaskDraft() async {
    guard let id = selectedTask?.id, selectedTaskCanSave else { return }
    await saveTaskDetailDraft(id: id, preserveSelection: id)
  }

  func saveSelectedTaskDraftIfNeeded() async {
    guard selectedTaskCanSave else { return }
    await saveSelectedTaskDraft()
  }

  func saveTaskDetailDraft(id: LorvexTask.ID, preserveSelection: LorvexTask.ID?) async {
    // Edits a selection change handed to the store are already being written;
    // a caller that waits on this save waits on them too.
    await waitForLeftBehindDraftWrites()
    let draftFingerprint = taskDetailDraftFingerprint
    // Only the fields the user edited are written (`taskDetailUpdateDraft`).
    guard taskDetailTitleIsValid, let draft = taskDetailUpdateDraft(id: id) else {
      // Nothing to write. The selection moves to its target unless the user
      // has gone on to a third task, the same rule the write below follows.
      if selectedTaskID == id, selectedTaskID != preserveSelection {
        selectedTaskID = preserveSelection
      }
      syncSelectedTaskDraft()
      return
    }
    await perform {
      let updated = try await core.updateTask(draft)
      // Suppress only the handoff caused by this save. A later edit may
      // legitimately restore the same text after another window changed it.
      lastSavedTaskDraft = (id, draftFingerprint)
      defer { lastSavedTaskDraft = nil }
      await reconcileAfterCommittedMutation(source: "macos.task.save.today.reconcile") {
        today = try await core.loadToday()
      }
      replaceTask(updated)
      await reconcileAfterCommittedMutation(source: "macos.task.save.surfaces.reconcile") {
        try await refreshListSurfaces()
      }
      await reloadTaskWorkspaceAfterCommittedMutation()
      // Re-assert the navigation target this save was told to keep — unless the
      // user navigated on to a *third* task while the save was in flight, in
      // which case the live selection (no longer the saved task or its preserve
      // target) is theirs and must not be snapped back. The reloads above no
      // longer clobber the selection outside the Lists workspace, so the live
      // value here reliably reflects the user's latest navigation.
      if selectedTaskID == id || selectedTaskID == preserveSelection {
        selectedTaskID = preserveSelection
      }
      await republishSurfacesAfterLocalMutation()
      if selectedTaskID == id, taskDetailDraftFingerprint != draftFingerprint {
        // The user kept editing this task while the save was in flight; keep
        // the newer draft (still bound to the task) instead of clobbering the
        // fields with the just-saved values — the next save picks it up.
      } else if taskDetailDraftTaskID == id || taskDetailDraftTaskID == nil {
        // The fields still hold what this save wrote (or nothing): fill them
        // from the stored record. A draft that has since become another
        // task's, with what the user typed there, is left alone.
        let typedTitle = taskDetailTitle
        taskDetailDraftTaskID = nil
        syncSelectedTaskDraft()
        // The title is stored without the space at its ends, and the cursor
        // may still be in the field: a space typed after the last word stays,
        // or the next word would join it.
        if selectedTaskID == id, taskDetailDraftTaskID == id,
          typedTitle.trimmingCharacters(in: .whitespacesAndNewlines) == taskDetailTitle
        {
          taskDetailTitle = typedTitle
        }
      }
    }
  }

  func clearTaskAINotes(reviewing task: LorvexTask) async {
    guard selectedTaskID == task.id else { return }
    guard
      let updated = await performCanonicalMutation({
        try await core.clearReviewedTaskAINotes(task)
      })
    else { return }
    replaceTask(updated)
    await afterSelectedTaskMutation()
  }

  func completeSelectedTask(undoManager: UndoManager? = nil) async {
    guard let id = selectedTask?.id else { return }
    await completeTask(id: id, undoManager: undoManager)
  }

  /// Complete the task `id` from a control that names it (a row's circle, the
  /// selected task's action, a review page's row), without changing
  /// `selectedTaskID`. Plays completion feedback and registers a ⌘Z reopen.
  ///
  /// While Today is on screen the task's row shows it done at once and
  /// stays where it stands (``holdTodayCompletions(_:)``): the feedback and
  /// the undo come with that change, and the undo waits for the write.
  /// Otherwise both follow the write.
  func completeTask(id: LorvexTask.ID, undoManager: UndoManager? = nil) async {
    let held = holdTodayCompletions([id])
    let record = FinishedTaskRecord()
    if held {
      feedbackProvider.playFeedback(.taskCompleted)
      registerReopenUndo(
        id: id, record: record, undoManager: undoManager, actionName: TaskCommand.complete.title)
    }
    var wrote = false
    await perform {
      let updatedToday = try await writeCompletion(of: [id]) { [self] in
        if undoManager != nil || reviewUndoDestination != nil { record.tasks = await core.tasksBeforeFinishing([id]) }
        return try await core.completeTask(id: id)
      }
      wrote = true
      if !held {
        feedbackProvider.playFeedback(.taskCompleted)
        registerReopenUndo(
          id: id, record: record, undoManager: undoManager, actionName: TaskCommand.complete.title)
      }
      lorvexAnimated(LorvexDesign.Motion.standard) {
        today = updatedToday
      }
      if held { finishTodayCompletionWrites([id], succeeded: true) }
      await afterSelectedTaskMutation()
      syncSelectedTaskDraft()
    }
    if held, !wrote { finishTodayCompletionWrites([id], succeeded: false) }
  }

  /// Toggle a specific task's completion from a list row's leading circle.
  /// Does not change `selectedTaskID`, so checking a task off never opens its
  /// detail inspector. Completing is ``completeTask(id:undoManager:)``.
  /// Reopening waits for a completion of the task still being written, and a
  /// row Today holds shows the task open where it stands; cancelled tasks
  /// are inert.
  func toggleTaskCompletion(_ task: LorvexTask, undoManager: UndoManager? = nil) async {
    // A cancelled task is inert here, and a parked Someday task is activated via
    // its own action — neither participates in the complete/reopen toggle.
    guard task.status != .cancelled, task.status != .someday else { return }
    guard task.status == .completed else {
      await completeTask(id: task.id, undoManager: undoManager)
      return
    }
    await waitForCompletionWrites(of: [task.id])
    await perform {
      // A completion that failed since the row drew the task done left it
      // open or started, and a reopen would turn a started task back to open.
      guard try await !core.loadTask(id: task.id).status.isActionable else { return }
      let updatedToday = try await core.reopenTask(id: task.id)
      feedbackProvider.playFeedback(.taskReopened)
      lorvexAnimated(LorvexDesign.Motion.standard) {
        adoptReopenedDay(updatedToday, reopened: [task.id])
      }
      await afterSelectedTaskMutation()
      syncSelectedTaskDraft()
    }
  }

  /// Toggle completion for a task drawn on the calendar grid. The task is read
  /// fresh from the core, since the grid's copy may be older, so the toggle
  /// acts on its current status, then behaves exactly like
  /// `toggleTaskCompletion`. The visible calendar window reloads afterwards so
  /// a block on another day, which Today does not cover, picks up the new
  /// status: the mutation's own tail does it while the Calendar is selected,
  /// and this reloads it otherwise.
  func toggleCalendarTaskCompletion(id: LorvexTask.ID, undoManager: UndoManager? = nil) async {
    guard let task = try? await core.loadTask(id: id) else { return }
    await toggleTaskCompletion(task, undoManager: undoManager)
    if selection != .calendar {
      try? await refreshCurrentCalendarTimeline(ingestingEventKit: false)
    }
  }

  /// Defer a specific task to `date` from a list-row control, without changing
  /// `selectedTaskID`. Inert for completed / cancelled tasks. Plays defer
  /// feedback and animates the task out of today's lanes.
  func deferTaskFromRow(_ task: LorvexTask, until date: Date, undoManager: UndoManager? = nil) async {
    guard task.status != .completed, task.status != .cancelled else { return }
    await deferTask(id: task.id, until: date, undoManager: undoManager)
  }

  private func deferTask(id: LorvexTask.ID, until date: Date, undoManager: UndoManager?) async {
    await perform {
      let moved = try await core.rescheduleTasks(
        [id], to: .day(LorvexDateFormatters.ymdUTC.string(from: date)))
      registerReviewUndo(moved.planChanges, undo: true, manager: undoManager)
      feedbackProvider.playFeedback(.taskDeferred)
      lorvexAnimated(LorvexDesign.Motion.standard) {
        today = moved.snapshot
      }
      await afterSelectedTaskMutation()
    }
  }

  /// Reopens `id` (the inverse of complete/cancel) without disturbing the
  /// current selection — used by the registered undo action. It waits for a
  /// completion of the task still being written, and leaves a task that is
  /// not finished as it is: an undo registered as a completion was asked for
  /// outlives a write that failed. `record` gives the task back what finishing
  /// it took.
  func reopenTaskForUndo(_ id: LorvexTask.ID, record: FinishedTaskRecord? = nil) async {
    await waitForCompletionWrites(of: [id])
    await perform {
      guard try await core.loadTask(id: id).status.isResolved else { return }
      let updatedToday = try await core.reopenTask(id: id)
      await finishReopenForUndo(updatedToday, reopened: [id], record: record)
    }
  }

  /// The tail of an undone completion or cancellation: restores what the
  /// reopened tasks held, then shows them. The reopen is stored by now, so a
  /// restore that fails is presented without hiding it.
  private func finishReopenForUndo(
    _ reopenedDay: TodaySnapshot, reopened ids: [LorvexTask.ID], record: FinishedTaskRecord?
  ) async {
    var day = reopenedDay
    let before = (record?.tasks ?? []).filter { ids.contains($0.id) }
    if !before.isEmpty {
      do { try await core.restoreReopenedTasks(before) } catch { await presentUserFacingError(error) }
      await reconcileAfterCommittedMutation(source: "macos.task.undo.today.reconcile") {
        day = try await core.loadToday()
      }
    }
    adoptReopenedDay(day, reopened: ids)
    await afterSelectedTaskMutation()
    syncSelectedTaskDraft()
  }

  /// Reopens those of `ids` that are still finished in one core call, the
  /// inverse of a batch completion. It waits for a completion of them still
  /// being written, and leaves a task that is not finished as it is: an undo
  /// registered as a batch completion was asked for outlives a write that
  /// failed. Assistant Activity takes back an assistant's completion with it.
  func reopenTasksForUndo(_ ids: [LorvexTask.ID], record: FinishedTaskRecord? = nil) async {
    await waitForCompletionWrites(of: ids)
    await perform {
      let finished = try await finishedTaskIDs(ids)
      guard !finished.isEmpty else { return }
      let updatedToday = try await core.batchReopenTasks(ids: finished).snapshot
      await finishReopenForUndo(updatedToday, reopened: finished, record: record)
    }
  }

  /// Registers a reopen of `id` as the undo for a complete/cancel, so an
  /// accidental complete or non-recurring cancel is recoverable with ⌘Z.
  /// No-op without an `undoManager`, which the menu-bar panel and the
  /// background paths do not have.
  func registerReopenUndo(
    id: LorvexTask.ID, record: FinishedTaskRecord, undoManager: UndoManager?, actionName: String
  ) {
    if let (owner, history) = reviewUndoDestination {
      history.register(named: actionName, sheet: undoManager) { [weak owner, weak self] in
        Task { @MainActor in
          guard let owner else { return }
          await owner.reopenTaskForUndo(id, record: record)
          await owner.reloadReviewDayAfterEditorUndo()
          await self?.reloadDetachedWindowEntity()
        }
      }
      return
    }
    guard let undoManager else { return }
    undoManager.registerUndo(withTarget: self) { store in
      Task { @MainActor in await store.reopenTaskForUndo(id, record: record) }
    }
    undoManager.setActionName(actionName)
  }

  /// Rereads the reviewed day after an undo of a change made in the task
  /// editor. The undo is stored; a failed read leaves the day as shown and is
  /// logged. While Review is on screen the undo has already reloaded it.
  func reloadReviewDayAfterEditorUndo() async {
    guard selection != .reviews else { return }
    let date = selectedReviewDate
    await reconcileAfterCommittedMutation(source: "macos.review.undo.reconcile") {
      adoptDayReviewEvidence(try await core.loadDaySummary(date: date), readFor: date)
    }
  }

  /// Registers one undo that reopens all of `ids`, for a batch completion. No-op
  /// without an `undoManager`.
  func registerReopenUndo(
    ids: [LorvexTask.ID], record: FinishedTaskRecord, undoManager: UndoManager?, actionName: String
  ) {
    guard let undoManager, !ids.isEmpty else { return }
    undoManager.registerUndo(withTarget: self) { store in
      Task { @MainActor in await store.reopenTasksForUndo(ids, record: record) }
    }
    undoManager.setActionName(actionName)
  }

  /// Begin cancelling `task` from any surface. Selects the task, then routes a
  /// recurring task to the scope dialog (via ``pendingRecurringCancelTaskID``)
  /// and cancels a non-recurring task immediately. This is the single entry
  /// point so context menus and the detail pane behave identically.
  func requestCancel(_ task: LorvexTask, undoManager: UndoManager? = nil) {
    selectedTaskID = task.id
    if task.recurrence != nil {
      pendingRecurringCancelTaskID = task.id
    } else {
      Task { await cancelTask(id: task.id, undoManager: undoManager) }
    }
  }

  func cancelSelectedTask(undoManager: UndoManager? = nil) async {
    guard let id = selectedTask?.id else { return }
    await cancelTask(id: id, undoManager: undoManager)
  }

  /// Cancel the task `id`, from a control that names it. A calendar's task may
  /// be in none of the pools ``selectedTask`` searches.
  func cancelTask(id: LorvexTask.ID, undoManager: UndoManager? = nil) async {
    let record = FinishedTaskRecord()
    if undoManager != nil || reviewUndoDestination != nil { record.tasks = await core.tasksBeforeFinishing([id]) }
    do {
      today = try await core.cancelTask(id: id)
      await afterSelectedTaskMutation()
      syncSelectedTaskDraft()
      registerReopenUndo(
        id: id, record: record, undoManager: undoManager, actionName: TaskCommand.cancel.title)
    } catch {
      await presentUserFacingError(error)
    }
  }

  /// Stage `task` for the irreversible permanent-delete confirmation. The shared
  /// `.lorvexPermanentDeleteDialog(_:)` modifier presents the destructive prompt;
  /// confirming calls ``confirmPermanentDelete()``.
  func requestPermanentDelete(_ task: LorvexTask) {
    pendingPermanentDeleteTask = task
  }

  /// Permanently delete the staged task (archive + hard delete in one core
  /// transaction). Clears the selection and inspector if they pointed at it, and
  /// refreshes every task surface. No undo — the deletion is irreversible.
  func confirmPermanentDelete() async {
    guard let task = pendingPermanentDeleteTask else { return }
    pendingPermanentDeleteTask = nil
    await perform {
      try await core.permanentlyDeleteTask(id: task.id)
      if selectedTaskID == task.id { selectedTaskID = nil }
      await reconcileAfterCommittedMutation(source: "macos.task.permanentDelete.today.reconcile") {
        today = try await core.loadToday()
      }
      await afterSelectedTaskMutation()
    }
  }

  /// Cancel `id` (a recurring task) with the chosen Calendar.app-style scope,
  /// dispatching the core operations the scope maps to
  /// (`RecurringTaskCancelScope.coreOperations`) in order. The final
  /// `cancelTask` result drives the refreshed `today` snapshot. Takes an
  /// explicit `id` — captured from `pendingRecurringCancelTaskID` when the scope
  /// dialog opened — so a selection change in another window while the dialog is
  /// up can't redirect the cancel to the wrong task.
  func cancelRecurringTask(id: LorvexTask.ID, scope: RecurringTaskCancelScope) async {
    await perform {
      if let snapshot = try await applyRecurringCancelScope(scope, taskID: id) {
        today = snapshot
      }
      await afterSelectedTaskMutation()
      syncSelectedTaskDraft()
    }
  }

  func markSelectedTaskSomeday(undoManager: UndoManager? = nil) async {
    guard let id = selectedTask?.id else { return }
    await markTaskSomeday(id: id, undoManager: undoManager)
  }

  /// Park the task `id` in the GTD Someday/Maybe bucket (`status='someday'`).
  /// The task drops out of Today's open lanes while keeping its list
  /// membership (status is orthogonal to `list_id`).
  func markTaskSomeday(id: LorvexTask.ID, undoManager: UndoManager? = nil) async {
    await perform {
      let moved = try await core.rescheduleTasks([id], to: .someday)
      registerReviewUndo(moved.planChanges, undo: true, manager: undoManager)
      moved.changedTasks.forEach(replaceTask)
      today = moved.snapshot
      await afterSelectedTaskMutation()
      syncSelectedTaskDraft()
    }
  }

  /// Reopen the selected task (the inverse of complete/cancel) from the detail
  /// ⋯-menu, a row context menu, or Someday → Open. Mirrors
  /// ``completeSelectedTask(undoManager:)``: plays the reopen feedback and
  /// animates the task's row back into the queue instead of snapping it in.
  func reopenSelectedTask() async {
    // Use the stored selection id, not `selectedTask?.id`: a just-completed task
    // sits in the completed bucket and is briefly unresolvable in every pool
    // `selectedTask` searches while the workspace is mid-reload (only observable
    // under heavy concurrency), which would silently no-op the reopen. The id is
    // all `reopenTask` needs.
    guard let id = selectedTaskID else { return }
    let detail = taskDetailReloadSnapshot()
    await waitForCompletionWrites(of: [id])
    await perform {
      // A completion that failed since the row drew the task done left it
      // open or started, and a reopen would turn a started task back to open.
      guard try await !core.loadTask(id: id).status.isActionable else { return }
      let updatedToday = try await core.reopenTask(id: id)
      feedbackProvider.playFeedback(.taskReopened)
      lorvexAnimated(LorvexDesign.Motion.standard) {
        adoptReopenedDay(updatedToday, reopened: [id])
      }
      await reconcileAfterCommittedMutation(source: "macos.task.reopen.reconcile") {
        try await refreshListSurfaces()
      }
      await reloadTaskWorkspaceAfterCommittedMutation()
      await reloadCalendarTimelineIfShown()
      await refreshSelectedTaskRecord()
      await republishSurfacesAfterLocalMutation()
      // The editor takes the new status and dates unless it holds unsaved
      // edits, which include text typed while the change was being written.
      if selectedTaskID == id, dirtyTaskIDToPreserve(after: detail) != id {
        syncSelectedTaskDraft(force: true)
      }
    }
  }

  /// Start the selected task (`open → in_progress`): mark it as begun, which
  /// moves it to the top of Today. Mirrors ``reopenSelectedTask()``: animates
  /// the row and leaves the selection where the person has it. A
  /// dependency-blocked start surfaces the core's typed error.
  func startSelectedTask() async {
    guard let id = selectedTaskID else { return }
    let detail = taskDetailReloadSnapshot()
    await perform {
      let updatedToday = try await core.startTask(id: id)
      feedbackProvider.playFeedback(.taskReopened)
      lorvexAnimated(LorvexDesign.Motion.standard) {
        today = updatedToday
      }
      await reconcileAfterCommittedMutation(source: "macos.task.start.reconcile") {
        try await refreshListSurfaces()
      }
      await reloadTaskWorkspaceAfterCommittedMutation()
      await reloadCalendarTimelineIfShown()
      await refreshSelectedTaskRecord()
      await republishSurfacesAfterLocalMutation()
      // The editor takes the new status and dates unless it holds unsaved
      // edits, which include text typed while the change was being written.
      if selectedTaskID == id, dirtyTaskIDToPreserve(after: detail) != id {
        syncSelectedTaskDraft(force: true)
      }
    }
  }

  /// Pause the selected task (`in_progress → open`): take the started mark
  /// off. Leaves the task's planning state (planned_date / defer_count)
  /// untouched.
  func pauseSelectedTask() async {
    guard let id = selectedTaskID else { return }
    let detail = taskDetailReloadSnapshot()
    await perform {
      let updatedToday = try await core.pauseTask(id: id)
      feedbackProvider.playFeedback(.taskReopened)
      lorvexAnimated(LorvexDesign.Motion.standard) {
        today = updatedToday
      }
      await reconcileAfterCommittedMutation(source: "macos.task.pause.reconcile") {
        try await refreshListSurfaces()
      }
      await reloadTaskWorkspaceAfterCommittedMutation()
      await reloadCalendarTimelineIfShown()
      await refreshSelectedTaskRecord()
      await republishSurfacesAfterLocalMutation()
      // The editor takes the new status and dates unless it holds unsaved
      // edits, which include text typed while the change was being written.
      if selectedTaskID == id, dirtyTaskIDToPreserve(after: detail) != id {
        syncSelectedTaskDraft(force: true)
      }
    }
  }

  /// Start the selected task, or pause it when it is already started. Does
  /// nothing for a task that is neither open nor started.
  func toggleSelectedTaskStarted() async {
    switch selectedTask?.status {
    case .open: await startSelectedTask()
    case .inProgress: await pauseSelectedTask()
    default: return
    }
  }

  /// Start `task` from a row's hover control or context menu, without changing
  /// `selectedTaskID`, so acting on a row never moves the inspector.
  func startTaskFromRow(_ task: LorvexTask) async {
    guard task.status == .open else { return }
    await perform {
      let updatedToday = try await core.startTask(id: task.id)
      feedbackProvider.playFeedback(.taskReopened)
      lorvexAnimated(LorvexDesign.Motion.standard) { today = updatedToday }
      await afterSelectedTaskMutation()
    }
  }

  /// Pause `task` from a row's hover control or context menu, without
  /// changing `selectedTaskID`.
  func pauseTaskFromRow(_ task: LorvexTask) async {
    guard task.status == .inProgress else { return }
    await perform {
      let updatedToday = try await core.pauseTask(id: task.id)
      feedbackProvider.playFeedback(.taskReopened)
      lorvexAnimated(LorvexDesign.Motion.standard) { today = updatedToday }
      await afterSelectedTaskMutation()
    }
  }

  /// Defer the selected task to tomorrow (the default action).
  func deferSelectedTask(undoManager: UndoManager? = nil) async {
    guard let date = deferStorageDate(daysFromNow: 1) else { return }
    await deferSelectedTask(until: date, undoManager: undoManager)
  }

  /// Defer the selected task to `date`, with feedback. The task animates out of
  /// today's lanes into the deferred lane.
  func deferSelectedTask(until date: Date, undoManager: UndoManager? = nil) async {
    guard let id = selectedTask?.id else { return }
    await deferTask(id: id, until: date, undoManager: undoManager)
  }
}
