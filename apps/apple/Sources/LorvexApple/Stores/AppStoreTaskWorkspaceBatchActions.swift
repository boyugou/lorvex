import Foundation
import LorvexCore

/// Tasks-workspace entry points for the shared batch operations
/// (``AppStore/completeBatch(on:)`` & co. in `AppStoreBatchTaskActions`).
extension AppStore {
  func completeTaskWorkspaceSelection(undoManager: UndoManager? = nil) async {
    await completeBatch(on: .taskWorkspace, undoManager: undoManager)
  }

  func deferTaskWorkspaceSelection(undoManager: UndoManager? = nil) async {
    await deferBatch(on: .taskWorkspace, undoManager: undoManager)
  }

  func markTaskWorkspaceSelectionSomeday(undoManager: UndoManager? = nil) async {
    await markBatchSomeday(on: .taskWorkspace, undoManager: undoManager)
  }

  func moveTaskWorkspaceSelection(
    toListID listID: LorvexList.ID, undoManager: UndoManager? = nil
  ) async {
    await moveBatch(on: .taskWorkspace, toListID: listID, undoManager: undoManager)
  }

  func cancelTaskWorkspaceSelection(
    recurringScope: RecurringTaskCancelScope? = nil,
    pending: AppStorePendingRecurringBatchCancel? = nil
  ) async {
    await cancelBatch(on: .taskWorkspace, recurringScope: recurringScope, pending: pending)
  }

  func reopenTaskWorkspaceSelection() async { await reopenBatch(on: .taskWorkspace) }
}
