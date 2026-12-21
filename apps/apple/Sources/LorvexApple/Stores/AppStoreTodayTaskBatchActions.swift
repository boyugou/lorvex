import Foundation
import LorvexCore

/// Today's entry points for the shared batch operations
/// (``AppStore/completeBatch(on:)`` & co. in `AppStoreBatchTaskActions`). The
/// `.today` surface additionally prunes its selection to the rows still shown
/// after each batch.
extension AppStore {
  func completeTodaySelection(undoManager: UndoManager? = nil) async {
    await completeBatch(on: .today, undoManager: undoManager)
  }

  func deferTodaySelection(undoManager: UndoManager? = nil) async {
    await deferBatch(on: .today, undoManager: undoManager)
  }

  func markTodaySelectionSomeday(undoManager: UndoManager? = nil) async {
    await markBatchSomeday(on: .today, undoManager: undoManager)
  }

  func moveTodaySelection(toListID listID: LorvexList.ID, undoManager: UndoManager? = nil) async {
    await moveBatch(on: .today, toListID: listID, undoManager: undoManager)
  }

  func cancelTodaySelection(
    recurringScope: RecurringTaskCancelScope? = nil,
    pending: AppStorePendingRecurringBatchCancel? = nil
  ) async {
    await cancelBatch(on: .today, recurringScope: recurringScope, pending: pending)
  }

  func reopenTodaySelection() async { await reopenBatch(on: .today) }

  /// Move the overbooked decision's tasks to tomorrow, the answer to Today's
  /// "About 6 hr of work, 4 hr free" well.
  func moveTodayTasksToTomorrow(_ ids: [LorvexTask.ID]) async {
    await deferTasksToTomorrow(ids: ids, on: .today)
  }

  /// Put tasks dropped on Today on today's list: each one not already on it is
  /// planned for today at its own time of day, in one batch write that ⌘Z takes
  /// back, as Plan Task > Today does.
  func planTasksForToday(ids: [LorvexTask.ID], undoManager: UndoManager? = nil) async {
    let onToday = Set(today.tasks.map(\.id))
    let ids = ids.filter { !onToday.contains($0) }
    guard !ids.isEmpty else { return }
    await perform {
      let day = try storageDate(daysFromLogicalToday: 0)
      var before: [TaskPlanSnapshot] = []
      for id in ids {
        let task = try await core.loadTask(id: id)
        before.append(
          TaskPlanSnapshot(id: id, plannedDate: task.plannedDate, plannedTime: task.plannedTime))
      }
      let after = before.map {
        TaskPlanSnapshot(id: $0.id, plannedDate: day, plannedTime: $0.plannedTime)
      }
      _ = try await core.batchUpdateTasks(
        after.map { plan in
          TaskUpdateDraft(
            id: plan.id, plannedDate: .set(day), plannedTime: plan.plannedTime.map { .set($0) } ?? .unset)
        })
      registerPlanUndo(undo: before, redo: after, undoManager: undoManager)
      await reconcileAfterCommittedMutation(source: "macos.task.planToday.today.reconcile") {
        let updatedToday = try await core.loadToday()
        lorvexAnimated(LorvexDesign.Motion.quick) { today = updatedToday }
      }
      await afterSelectedTaskMutation()
    }
  }
}
