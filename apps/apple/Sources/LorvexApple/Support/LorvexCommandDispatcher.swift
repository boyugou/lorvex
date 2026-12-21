import LorvexCore
import SwiftUI

@MainActor
struct LorvexCommandDispatcher {
  let store: AppStore
  var openWindow: (LorvexWindowID) -> Void
  var activateApplication: () -> Void = {}
  var terminateApplication: () -> Void = {}

  func perform(_ action: AppCommandAction) {
    switch action {
    case .focusQuickAdd:
      // Capture happens inline in the current surface. Today and Tasks (whether
      // scoped to a list or showing all tasks) both host a `QuickAddRow`; any
      // other workspace has none, so route to Tasks first, then signal focus.
      if store.selection != .today, store.selection != .tasks {
        store.selection = .tasks
      }
      store.requestQuickAddFocus()
    case .showQuickCapture:
      NotificationCenter.default.post(name: QuickCaptureController.requestNotification, object: nil)
    case .refreshStore:
      Task { await store.refresh() }
    }
  }

  /// Runs a task command on the selection. With an `undoManager`, completing
  /// and cancelling a non-recurring task register ⌘Z reopens, as the row
  /// controls do; the menu-bar panel has no window and passes none.
  func perform(
    _ action: TaskCommandAction,
    selectionSurface: AppStoreBatchCancelSurface? = nil,
    fallbackTaskID: LorvexTask.ID? = nil,
    openTaskDetail: ((LorvexTask.ID) -> Void)? = nil,
    undoManager: UndoManager? = nil
  ) {
    let selectedTasks = taskCommandSelection(
      on: selectionSurface,
      fallbackTaskID: fallbackTaskID
    )
    switch action {
    case .openTaskDetail:
      guard let task = singleTask(in: selectedTasks) else { return }
      activate(task, on: selectionSurface)
      if let openTaskDetail {
        openTaskDetail(task.id)
      } else {
        openWindow(.taskDetail)
      }
    case .saveSelectedTaskDraft:
      guard let task = singleTask(in: selectedTasks) else { return }
      activate(task, on: selectionSurface)
      Task { await store.saveSelectedTaskDraft() }
    case .toggleSelectedTaskStarted:
      guard let task = singleTask(in: selectedTasks) else { return }
      activate(task, on: selectionSurface)
      Task { await store.toggleSelectedTaskStarted() }
    case .deferSelectedTask:
      if let selectionSurface, selectedTasks.count > 1 {
        Task { await store.deferTaskSelection(on: selectionSurface, undoManager: undoManager) }
      } else if let task = singleTask(in: selectedTasks) {
        activate(task, on: selectionSurface)
        Task { await store.deferSelectedTask(undoManager: undoManager) }
      }
    case .completeSelectedTask:
      if let selectionSurface, selectedTasks.count > 1 {
        Task { await store.completeTaskSelection(on: selectionSurface, undoManager: undoManager) }
      } else if let task = singleTask(in: selectedTasks) {
        activate(task, on: selectionSurface)
        Task { await store.completeSelectedTask(undoManager: undoManager) }
      }
    case .reopenSelectedTask:
      if let selectionSurface, selectedTasks.count > 1 {
        Task { await store.reopenTaskSelection(on: selectionSurface) }
      } else if let task = singleTask(in: selectedTasks) {
        activate(task, on: selectionSurface)
        Task { await store.reopenSelectedTask() }
      }
    case .cancelSelectedTask:
      // A multi-selection in the active workspace fans out to the batch cancel
      // (which raises the occurrence-vs-series dialog for recurring tasks);
      // otherwise route a single task through `requestCancel` so it gets the
      // same scope dialog, matching the context menus and detail pane.
      if let selectionSurface, selectedTasks.count > 1 {
        Task { await store.cancelTaskSelection(on: selectionSurface) }
      } else if let task = singleTask(in: selectedTasks) {
        activate(task, on: selectionSurface)
        store.requestCancel(task, undoManager: undoManager)
      }
    }
  }

  private func taskCommandSelection(
    on selectionSurface: AppStoreBatchCancelSurface?,
    fallbackTaskID: LorvexTask.ID?
  ) -> [LorvexTask] {
    guard let selectionSurface else {
      return store.selectedTask.map { [$0] } ?? []
    }
    let surfaceTasks = selectionSurface.selectedTasks(store)
    guard surfaceTasks.isEmpty,
      let fallbackTaskID,
      store.selectedTask?.id == fallbackTaskID
    else { return surfaceTasks }
    return store.selectedTask.map { [$0] } ?? []
  }

  private func singleTask(in tasks: [LorvexTask]) -> LorvexTask? {
    tasks.count == 1 ? tasks[0] : nil
  }

  private func activate(
    _ task: LorvexTask,
    on selectionSurface: AppStoreBatchCancelSurface?
  ) {
    guard let selectionSurface else { return }
    store.selectOnlyTask(task.id, on: selectionSurface)
  }

  func perform(_ action: MainToolbarCommandAction) {
    switch action {
    case .appCommand(let appAction):
      perform(appAction)
    case .openWindow(let windowID):
      openWindow(windowID)
    }
  }

  func perform(_ action: MenuBarStatusCommandAction) {
    switch action {
    case .openWindow(let windowID):
      openWindow(windowID)
      activateApplication()
    case .appCommand(let appAction):
      perform(appAction)
      if appAction == .focusQuickAdd {
        activateApplication()
      }
    case .taskCommand(let taskAction):
      perform(taskAction)
      if taskAction == .openTaskDetail {
        activateApplication()
      }
    case .quitApplication:
      terminateApplication()
    }
  }
}
