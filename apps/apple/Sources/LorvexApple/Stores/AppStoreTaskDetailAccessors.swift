import Foundation
import LorvexCore

extension AppStore {
  var taskDetailTitle: String {
    get { taskDetailStorage.taskDetailTitle }
    set { taskDetailStorage.taskDetailTitle = newValue }
  }

  var taskDetailNotes: String {
    get { taskDetailStorage.taskDetailNotes }
    set { taskDetailStorage.taskDetailNotes = newValue }
  }

  var taskDetailPriority: LorvexTask.Priority {
    get { taskDetailStorage.taskDetailPriority }
    set { taskDetailStorage.taskDetailPriority = newValue }
  }

  var taskDetailEstimatedMinutesText: String {
    get { taskDetailStorage.taskDetailEstimatedMinutesText }
    set { taskDetailStorage.taskDetailEstimatedMinutesText = newValue }
  }

  var taskDetailPlannedDate: Date? {
    get { taskDetailStorage.taskDetailPlannedDate }
    set {
      taskDetailStorage.taskDetailPlannedDate = newValue
      if let newValue {
        taskDetailStorage.taskDetailPlannedDayStash = newValue
      }
    }
  }

  var taskDetailHasPlannedDate: Bool {
    get { taskDetailStorage.taskDetailHasPlannedDate }
    set { taskDetailStorage.taskDetailHasPlannedDate = newValue }
  }

  var taskDetailPlannedTime: Range<Int>? {
    get { taskDetailStorage.taskDetailPlannedTime }
    set { taskDetailStorage.taskDetailPlannedTime = newValue }
  }

  var taskDetailDueDate: Date? {
    get { taskDetailStorage.taskDetailDueDate }
    set {
      taskDetailStorage.taskDetailDueDate = newValue
      if let newValue {
        taskDetailStorage.taskDetailDueDayStash = newValue
      }
    }
  }

  var taskDetailHasDueDate: Bool {
    get { taskDetailStorage.taskDetailHasDueDate }
    set { taskDetailStorage.taskDetailHasDueDate = newValue }
  }

  var taskDetailAvailableFrom: Date? {
    get { taskDetailStorage.taskDetailAvailableFrom }
    set {
      taskDetailStorage.taskDetailAvailableFrom = newValue
      if let newValue {
        taskDetailStorage.taskDetailAvailableFromDayStash = newValue
      }
    }
  }

  var taskDetailHasAvailableFrom: Bool {
    get { taskDetailStorage.taskDetailHasAvailableFrom }
    set { taskDetailStorage.taskDetailHasAvailableFrom = newValue }
  }

  var taskDetailTagsText: String {
    get { taskDetailStorage.taskDetailTagsText }
    set { taskDetailStorage.taskDetailTagsText = newValue }
  }

  var taskDetailDependsOnText: String {
    get { taskDetailStorage.taskDetailDependsOnText }
    set { taskDetailStorage.taskDetailDependsOnText = newValue }
  }

  /// During a handoff the outgoing draft still owns its text. Before the
  /// editor first loads, a selection alone is enough to accept input.
  var taskDetailNewChecklistText: String {
    get {
      guard let id = taskDetailDraftTaskID ?? selectedTaskID else { return "" }
      return self[checklistInput: id]
    }
    set {
      guard let id = taskDetailDraftTaskID ?? selectedTaskID else { return }
      self[checklistInput: id] = newValue
    }
  }

  subscript(checklistInput id: LorvexTask.ID) -> String {
    get { taskDetailStorage.newChecklistInputs[id] ?? "" }
    set { taskDetailStorage.newChecklistInputs[id] = newValue.isEmpty ? nil : newValue }
  }

  var taskDetailChecklistDrafts: [TaskChecklistItem.ID: String] {
    get { taskDetailStorage.taskDetailChecklistDrafts }
    set { taskDetailStorage.taskDetailChecklistDrafts = newValue }
  }

  var taskDetailReminderDate: Date {
    get { taskDetailStorage.taskDetailReminderDate }
    set { taskDetailStorage.taskDetailReminderDate = newValue }
  }

  var taskDetailHasRecurrence: Bool {
    get { taskDetailStorage.taskDetailRecurrenceDraft.isEnabled }
    set { taskDetailStorage.taskDetailRecurrenceDraft.isEnabled = newValue }
  }

  var taskDetailRecurrenceFrequency: TaskRecurrenceRule.Frequency {
    get { taskDetailStorage.taskDetailRecurrenceDraft.frequency }
    set { taskDetailStorage.taskDetailRecurrenceDraft.frequency = newValue }
  }

  var taskDetailRecurrenceIntervalText: String {
    get { taskDetailStorage.taskDetailRecurrenceDraft.intervalText }
    set { taskDetailStorage.taskDetailRecurrenceDraft.intervalText = newValue }
  }

  var taskDetailRecurrenceByDay: Set<String> {
    get { Set(taskDetailStorage.taskDetailRecurrenceDraft.weeklyDays.map(\.rawValue)) }
    set {
      taskDetailStorage.taskDetailRecurrenceDraft.weeklyDays =
        Set(newValue.compactMap(TaskRecurrenceWeekday.init(rawValue:)))
    }
  }

  var taskDetailRecurrenceAnchor: TaskRecurrenceRule.Anchor {
    get { taskDetailStorage.taskDetailRecurrenceDraft.anchor }
    set { taskDetailStorage.taskDetailRecurrenceDraft.anchor = newValue }
  }

  /// The stored day the selected task's repeat counts from
  /// (``LorvexTask/recurrenceAnchorDay(logicalDay:)``), which names the day a
  /// weekly repeat without chosen weekdays falls on.
  var taskDetailRecurrenceAnchorDay: Date? {
    selectedTask?.recurrenceAnchorDay(logicalDay: logicalTodayDateString)
  }

  var taskDetailRecurrenceDraft: TaskRecurrenceEditorDraft {
    get { taskDetailStorage.taskDetailRecurrenceDraft }
    set { taskDetailStorage.taskDetailRecurrenceDraft = newValue }
  }

  var isSavingTaskRecurrence: Bool {
    get { taskDetailStorage.isSavingTaskRecurrence }
    set { taskDetailStorage.isSavingTaskRecurrence = newValue }
  }

  var taskDetailDraftTaskID: LorvexTask.ID? {
    get { taskDetailStorage.taskDetailDraftTaskID }
    set { taskDetailStorage.taskDetailDraftTaskID = newValue }
  }
}
