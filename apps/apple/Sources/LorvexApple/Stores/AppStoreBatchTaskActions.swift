import Foundation
import LorvexCore
import SwiftUI

/// Per-surface behavior for the shared batch-task operations. The task
/// surfaces (Tasks workspace, Today, a list detail) run the same six batch
/// operations and differ only in three things, captured here: which selection
/// set they act on, how they refresh their owning view, and whether they prune
/// the selection afterward (Today alone does).
extension AppStoreBatchCancelSurface {
  @MainActor
  func selectedTasks(_ store: AppStore) -> [LorvexTask] {
    switch self {
    case .taskWorkspace: store.taskWorkspaceSelectedTasks
    case .today: store.todaySelectedTasks
    case .selectedList: store.selectedListTasksForBatch
    }
  }

  /// Reload the surface that owns the selection. The list detail reloads its own
  /// pane; the others refresh the shared list surfaces.
  @MainActor
  func refreshOwningSurface(_ store: AppStore) async throws {
    switch self {
    case .selectedList: try await store.loadSelectedListDetail()
    case .taskWorkspace, .today: try await store.refreshListSurfaces()
    }
  }

  /// A batch that takes tasks off Today (completing, deferring, cancelling)
  /// must drop them from Today's selection too; the other surfaces re-derive
  /// their selection from the reloaded results.
  @MainActor
  func pruneSelection(_ store: AppStore) {
    if case .today = self { store.pruneTodaySelection() }
  }
}

extension AppStore {
  /// The refresh tail every batch operation shares: reload the owning surface,
  /// the Tasks workspace (if loaded), and the calendar window (if the Calendar
  /// is on screen), re-read the selected task for the inspector, prune the
  /// selection where applicable, then publish the Apple sync surfaces.
  func finishBatchMutation(on surface: AppStoreBatchCancelSurface) async {
    await reconcileAfterCommittedMutation(source: "macos.task.batch.reconcile") {
      try await surface.refreshOwningSurface(self)
    }
    await reloadTaskWorkspaceAfterCommittedMutation()
    await reloadCalendarTimelineIfShown()
    await reloadSelectedTaskAfterMutation()
    surface.pruneSelection(self)
    await republishSurfacesAfterLocalMutation()
  }

  /// Publishes a batch's new Today snapshot. A batch over a few tasks
  /// animates, so its rows settle into their new places; a batch over many
  /// replaces Today's rows at once (``TaskRowChangeAnimation``).
  func publishBatchToday(_ updatedToday: TodaySnapshot, taskCount: Int) {
    if TaskRowChangeAnimation.animates(batchOf: taskCount) {
      lorvexAnimated(TaskRowChangeAnimation.animation) { today = updatedToday }
    } else {
      today = updatedToday
    }
  }

  /// Completes the surface's active selection. With an `undoManager`, one ⌘Z
  /// ("Complete Task") reopens every task the batch finished. On Today, while
  /// it is on screen, the rows show their tasks done at once and stay where
  /// they stand (``holdTodayCompletions(_:)``), leaving the batch selection,
  /// with the feedback and the undo; a failed write gives the selection back.
  func completeBatch(on surface: AppStoreBatchCancelSurface, undoManager: UndoManager? = nil) async {
    let ids = surface.selectedTasks(self)
      .filter { $0.status.isActive }
      .map(\.id)
    guard !ids.isEmpty else { return }
    let held = surface == .today && holdTodayCompletions(ids)
    let record = FinishedTaskRecord()
    let selection = todayStorage.selectedTaskIDs
    if held {
      // The held rows stay on the page done; the batch they made is over.
      todayStorage.selectedTaskIDs.subtract(ids)
      feedbackProvider.playFeedback(.taskCompleted)
      registerReopenUndo(
        ids: ids, record: record, undoManager: undoManager, actionName: TaskCommand.complete.title)
    }
    var wrote = false
    await perform {
      let updatedToday = try await writeCompletion(of: ids) { [self] in
        if undoManager != nil { record.tasks = await core.tasksBeforeFinishing(ids) }
        return try await core.batchCompleteTasks(ids: ids).snapshot
      }
      wrote = true
      if !held { feedbackProvider.playFeedback(.taskCompleted) }
      publishBatchToday(updatedToday, taskCount: ids.count)
      if held { finishTodayCompletionWrites(ids, succeeded: true) }
      await finishBatchMutation(on: surface)
      if !held {
        registerReopenUndo(
          ids: ids, record: record, undoManager: undoManager, actionName: TaskCommand.complete.title)
      }
    }
    if held, !wrote {
      finishTodayCompletionWrites(ids, succeeded: false)
      if todayStorage.selectedTaskIDs == selection.subtracting(ids) {
        todayStorage.selectedTaskIDs = selection
      }
    }
  }

  func deferBatch(on surface: AppStoreBatchCancelSurface, undoManager: UndoManager? = nil) async {
    let ids = surface.selectedTasks(self)
      .filter { $0.status.isActive }
      .map(\.id)
    await deferTasksToTomorrow(ids: ids, on: surface, undoManager: undoManager)
  }

  /// Defer `ids` to tomorrow in one core call, then refresh `surface`. One ⌘Z
  /// puts every task back on its own day.
  func deferTasksToTomorrow(
    ids: [LorvexTask.ID], on surface: AppStoreBatchCancelSurface, undoManager: UndoManager? = nil
  ) async {
    guard !ids.isEmpty else { return }
    await perform {
      let tomorrow = LorvexDateFormatters.ymdUTC.string(from: try tomorrowDate())
      let moved = try await core.rescheduleTasks(ids, to: .day(tomorrow))
      registerReviewUndo(moved.planChanges, undo: true, manager: undoManager)
      feedbackProvider.playFeedback(.taskDeferred)
      publishBatchToday(moved.snapshot, taskCount: ids.count)
      await finishBatchMutation(on: surface)
    }
  }

  /// Park the selected open tasks in the GTD Someday/Maybe bucket in one write
  /// that one ⌘Z takes back. Only `open` tasks are eligible.
  func markBatchSomeday(on surface: AppStoreBatchCancelSurface, undoManager: UndoManager? = nil) async {
    let ids = surface.selectedTasks(self)
      .filter { $0.status == .open }
      .map(\.id)
    guard !ids.isEmpty else { return }
    await perform {
      let moved = try await core.rescheduleTasks(ids, to: .someday)
      registerReviewUndo(moved.planChanges, undo: true, manager: undoManager)
      today = moved.snapshot
      await finishBatchMutation(on: surface)
    }
  }

  /// Moves the surface's selected tasks into `listID` through
  /// ``moveTasks(ids:toListID:undoManager:)``, so a move from a selection menu
  /// confirms itself and undoes like a drag onto the list does.
  func moveBatch(
    on surface: AppStoreBatchCancelSurface, toListID listID: LorvexList.ID,
    undoManager: UndoManager? = nil
  ) async {
    await moveTasks(
      ids: surface.selectedTasks(self).map(\.id), toListID: listID, undoManager: undoManager)
  }

  func reopenBatch(on surface: AppStoreBatchCancelSurface) async {
    let ids = surface.selectedTasks(self)
      .filter { $0.status.isResolved }
      .map(\.id)
    guard !ids.isEmpty else { return }
    await waitForCompletionWrites(of: ids)
    await perform {
      // A row drawn done whose completion failed meanwhile holds a task that
      // is open or started again.
      let finished = try await finishedTaskIDs(ids)
      guard !finished.isEmpty else { return }
      let updatedToday = try await core.batchReopenTasks(ids: finished).snapshot
      if TaskRowChangeAnimation.animates(batchOf: finished.count) {
        lorvexAnimated(TaskRowChangeAnimation.animation) {
          adoptReopenedDay(updatedToday, reopened: finished)
        }
      } else {
        adoptReopenedDay(updatedToday, reopened: finished)
      }
      await finishBatchMutation(on: surface)
      syncSelectedTaskDraft()
    }
  }

  /// Cancel the surface's selection. With no `recurringScope`, a selection that
  /// has any cancellable task stages `pendingRecurringBatchCancel` (the shared
  /// occurrence-vs-series / confirm dialog) and returns; the dialog re-enters
  /// with the captured `pending` and a chosen scope.
  func cancelBatch(
    on surface: AppStoreBatchCancelSurface,
    recurringScope: RecurringTaskCancelScope? = nil,
    pending: AppStorePendingRecurringBatchCancel? = nil
  ) async {
    let selectedTasks = surface.selectedTasks(self)
    if recurringScope == nil,
      let staged = pendingBatchCancel(surface: surface, tasks: selectedTasks)
    {
      pendingRecurringBatchCancel = staged
      return
    }
    let ids =
      pending?.taskIDs
      ?? selectedTasks
      .filter { $0.status.isActive }
      .map(\.id)
    guard !ids.isEmpty else { return }
    await perform {
      let updatedToday = try await cancelTaskBatch(
        ids: ids,
        recurringIDs: pending?.recurringTaskIDs ?? [],
        recurringScope: recurringScope ?? .thisOccurrence
      )
      if let updatedToday {
        publishBatchToday(updatedToday, taskCount: ids.count)
      }
      await finishBatchMutation(on: surface)
      syncSelectedTaskDraft()
    }
  }
}
