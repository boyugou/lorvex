import Foundation
import LorvexCore
import SwiftUI

extension AppStore {
  func addChecklistItemToSelectedTask() async {
    guard let taskID = selectedTask?.id else { return }
    await addChecklistItem(to: taskID)
  }

  /// The original task still owns the submission if the selection moves
  /// before the button's async action runs or while the write is pending.
  func addChecklistItem(to taskID: LorvexTask.ID) async {
    guard let input = taskDetailStorage.newChecklistInputs[taskID] else { return }
    let session = taskDetailStorage.session
    let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !text.isEmpty else { return }
    // Clear the field synchronously, before the await, so a fast second Return
    // sees no text and no-ops instead of adding a duplicate item.
    taskDetailStorage.newChecklistInputs[taskID] = nil
    do {
      let task = try await core.addTaskChecklistItem(taskID: taskID, text: text)
      guard taskDetailStorage.session == session else { return }
      replaceTask(task)
      if selectedTaskID == taskID { syncSelectedTaskChecklistDrafts() }
    } catch {
      guard taskDetailStorage.session == session else { return }
      if taskDetailStorage.newChecklistInputs[taskID] == nil {
        taskDetailStorage.newChecklistInputs[taskID] = input
      }
      await presentUserFacingError(error)
    }
  }

  @discardableResult
  func toggleChecklistItem(_ item: TaskChecklistItem) async -> TaskChecklistItem? {
    guard
      let task = await performCanonicalMutation({
        try await core.toggleTaskChecklistItem(itemID: item.id, completed: item.completedAt == nil)
      })
    else { return nil }
    replaceTask(task)
    if selectedTaskID == task.id { syncSelectedTaskChecklistDrafts() }
    return task.checklistItems.first { $0.id == item.id }
  }

  /// Editing binding for one checklist item's inline field.
  ///
  /// The setter folds any newline into a space: the field wraps long text over
  /// several lines, and on a wrapping field Return types a line break rather
  /// than submitting, which would otherwise split one item's text across lines
  /// with no way to see the break. An item is a single line of text.
  func checklistDraftBinding(for item: TaskChecklistItem) -> Binding<String> {
    Binding(
      get: { self.taskDetailChecklistDrafts[item.id] ?? item.text },
      set: { self.taskDetailChecklistDrafts[item.id] = Self.singleLine($0) }
    )
  }

  private static func singleLine(_ text: String) -> String {
    guard text.contains(where: \.isNewline) else { return text }
    return text.split(whereSeparator: \.isNewline).joined(separator: " ")
  }

  func updateChecklistItem(_ item: TaskChecklistItem) async {
    let text = (taskDetailChecklistDrafts[item.id] ?? item.text)
      .trimmingCharacters(in: .whitespacesAndNewlines)
    // A checklist item must have text; emptying it then blurring/Return is not a
    // save. Snap the draft back to the saved value so the row shows its real
    // text instead of stranding a blank (delete is the right-click action).
    if text.isEmpty {
      taskDetailChecklistDrafts[item.id] = item.text
      return
    }
    guard text != item.text else { return }
    await perform {
      let task = try await core.updateTaskChecklistItem(itemID: item.id, text: text)
      replaceTask(task)
      syncSelectedTaskChecklistDrafts()
    }
  }

  func moveChecklistItem(_ item: TaskChecklistItem, direction: Int) async {
    guard let task = selectedTask,
      let currentIndex = task.checklistItems.firstIndex(where: { $0.id == item.id })
    else { return }
    let targetIndex = currentIndex + direction
    guard task.checklistItems.indices.contains(targetIndex) else { return }
    var itemIDs = task.checklistItems.map(\.id)
    itemIDs.swapAt(currentIndex, targetIndex)
    await perform {
      let updated = try await core.reorderTaskChecklistItems(taskID: task.id, itemIDs: itemIDs)
      replaceTask(updated)
      syncSelectedTaskChecklistDrafts()
    }
  }

  /// Drag-reorder: move the checklist item identified by `draggedID` to the
  /// slot currently held by `targetID`. Items dragged downward land after the
  /// target, items dragged upward land before it (the `remove` then `insert at
  /// target index` arithmetic yields both). No-ops if either id is unknown or
  /// the positions match.
  func reorderChecklistItem(
    _ draggedID: TaskChecklistItem.ID,
    toPositionOf targetID: TaskChecklistItem.ID
  ) async {
    guard let task = selectedTask else { return }
    var itemIDs = task.checklistItems.map(\.id)
    guard let from = itemIDs.firstIndex(of: draggedID),
      let to = itemIDs.firstIndex(of: targetID),
      from != to
    else { return }
    let moved = itemIDs.remove(at: from)
    itemIDs.insert(moved, at: to)
    await perform {
      let updated = try await core.reorderTaskChecklistItems(taskID: task.id, itemIDs: itemIDs)
      replaceTask(updated)
      syncSelectedTaskChecklistDrafts()
    }
  }

  func removeChecklistItem(_ item: TaskChecklistItem) async {
    await perform {
      let task = try await core.removeTaskChecklistItem(itemID: item.id)
      replaceTask(task)
      syncSelectedTaskChecklistDrafts()
    }
  }
}
