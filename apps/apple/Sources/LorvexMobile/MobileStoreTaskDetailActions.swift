import Foundation
import LorvexCore

extension MobileStore {
  @discardableResult
  public func toggleChecklistItem(_ item: TaskChecklistItem) async -> TaskChecklistItem? {
    // Return the committed version. Sync may replace the visible item while
    // the mutation publishes, and Today must not offer to undo that later edit.
    var committed: TaskChecklistItem?
    await mutateTaskReturningTask(id: item.taskID) {
      let task = try await core.toggleTaskChecklistItem(itemID: item.id, completed: item.completedAt == nil)
      committed = task.checklistItems.first { $0.id == item.id }
      return task
    }
    return committed
  }

  public func addChecklistItem(taskID: LorvexTask.ID, text: String) async -> Bool {
    let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else { return false }
    return await mutateTaskReturningTask(id: taskID) {
      try await core.addTaskChecklistItem(taskID: taskID, text: trimmed)
    }
  }

  public func removeChecklistItem(_ item: TaskChecklistItem) async -> Bool {
    await mutateTaskReturningTask(id: item.taskID) {
      try await core.removeTaskChecklistItem(itemID: item.id)
    }
  }

  public func addReminder(taskID: LorvexTask.ID, date: Date) async -> Bool {
    let reminderAt = LorvexDateFormatters.iso8601.string(from: date)
    return await mutateTaskReturningTask(id: taskID) {
      try await core.addTaskReminder(taskID: taskID, reminderAt: reminderAt)
    }
  }

  public func removeReminder(taskID: LorvexTask.ID, reminder: TaskReminder) async -> Bool {
    await mutateTaskReturningTask(id: taskID) {
      try await core.removeTaskReminder(taskID: taskID, reminderID: reminder.id)
    }
  }

  /// Lorvex's today as the day a date picker shows: midnight of
  /// ``logicalTodayString`` in the device's calendar.
  public var logicalTodayPickerDate: Date {
    PlannedDayBridge.displayDate(forLogicalDay: logicalTodayString) ?? Date()
  }

  /// An edit draft of `task` whose missing dates start on Lorvex's today.
  public func taskEditDraft(for task: LorvexTask) -> MobileTaskEditDraft {
    MobileTaskEditDraft(task: task, defaultDay: logicalTodayPickerDate)
  }

  public func saveTaskEditDraft(_ draft: MobileTaskEditDraft) async -> Bool {
    guard draft.canSave else { return false }
    return await mutateTaskReturningTask(id: draft.id) {
      try await core.updateTask(draft.coreUpdateDraft)
    }
  }
}
