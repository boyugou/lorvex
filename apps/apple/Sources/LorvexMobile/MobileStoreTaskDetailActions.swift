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

  func updateChecklistItem(_ item: TaskChecklistItem, text: String) async -> Bool {
    let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else { return false }
    await waitUntilTaskMutationsSettle()
    return await mutateTaskReturningTask(id: item.taskID) {
      try await core.updateTaskChecklistItem(itemID: item.id, text: trimmed)
    }
  }

  public func removeChecklistItem(_ item: TaskChecklistItem) async -> Bool {
    await mutateTaskReturningTask(id: item.taskID) {
      try await core.removeTaskChecklistItem(itemID: item.id)
    }
  }

  /// The controls that add a reminder say themselves why it was refused, so this throws a
  /// ``MobileReminderRefusal`` and raises no alert.
  public func addReminder(taskID: LorvexTask.ID, date: Date) async throws {
    let reminderAt = LorvexDateFormatters.iso8601.string(from: date)
    var failure: (any Error)?
    let isAdded = await mutateTaskReturningTask(id: taskID, onFailure: { failure = $0 }) {
      try await core.addTaskReminder(taskID: taskID, reminderAt: reminderAt)
    }
    if !isAdded { throw MobileReminderRefusal(reason: failure.map(userFacingMessage(for:))) }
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

  /// Saves words typed on the task's own page. The keyboard can leave while a
  /// completion or another field of the task is still being saved, so this
  /// waits its turn and starts from the task as it is then. Words the task
  /// cannot hold are the core's to refuse, which tells the person why.
  func saveTaskWriting(
    _ task: LorvexTask, _ change: (inout MobileTaskEditDraft) -> Void
  ) async -> Bool {
    await waitUntilTaskMutationsSettle()
    var draft = taskEditDraft(for: resolveTask(task.id) ?? task)
    change(&draft)
    let update = draft.coreUpdateDraft
    return await mutateTaskReturningTask(id: task.id) { try await core.updateTask(update) }
  }

  public func saveTaskEditDraft(_ draft: MobileTaskEditDraft) async -> Bool {
    guard draft.canSave else { return false }
    return await mutateTaskReturningTask(id: draft.id) {
      try await core.updateTask(draft.coreUpdateDraft)
    }
  }
}
