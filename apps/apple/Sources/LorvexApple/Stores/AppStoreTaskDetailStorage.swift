import Foundation
import LorvexCore
import Observation

/// Holds runtime state for the task-detail editing surface: all editable fields
/// for the currently selected task and its checklist draft state.
@MainActor
@Observable
final class AppStoreTaskDetailStorage {
  var loadedTasksByID: [LorvexTask.ID: LorvexTask] = [:]
  /// The title of the task the draft waits on, by its id, as the detail last
  /// read it, so the Waits on row can name a task none of the loaded lists
  /// holds.
  var dependencyTitlesByID: [LorvexTask.ID: String] = [:]
  var taskDetailTitle = ""
  var taskDetailNotes = ""
  var taskDetailPriority: LorvexTask.Priority = .p2
  var taskDetailEstimatedMinutesText = ""
  /// The draft's planned, due, and hide-until days in the storage frame: the
  /// stored day's UTC midnight, as `LorvexTask` holds them. A day picker's
  /// local midnight would name another day once the device's zone changed
  /// under an open draft, so the picker converts at its own edge
  /// (``AppStore/taskDetailPlannedDatePickerDate``).
  var taskDetailPlannedDate: Date?
  /// The last planned day the draft held, kept while the field is off so
  /// turning it back on restores it; nil starts it at the planner's today.
  var taskDetailPlannedDayStash: Date?
  var taskDetailHasPlannedDate = false
  /// The task's time on its planned day, in minutes since midnight.
  var taskDetailPlannedTime: Range<Int>?
  var taskDetailDueDate: Date?
  var taskDetailDueDayStash: Date?
  var taskDetailHasDueDate = false
  var taskDetailAvailableFrom: Date?
  var taskDetailAvailableFromDayStash: Date?
  var taskDetailHasAvailableFrom = false
  /// The zone the inspector's day pickers lay their days out in: this
  /// device's, followed as it changes. Not part of the draft; a test pins it.
  var taskDetailPickerTimeZone: TimeZone = .autoupdatingCurrent
  var taskDetailTagsText = ""
  var taskDetailDependsOnText = ""
  /// A new step isn't an item until Return. Keep its text in this window
  /// for the task it belongs to, even across an inspector close and reopen.
  var newChecklistInputs: [LorvexTask.ID: String] = [:]
  @ObservationIgnored private(set) var session = UUID()
  var taskDetailNewChecklistText: String {
    get { taskDetailDraftTaskID.flatMap { newChecklistInputs[$0] } ?? "" }
    set {
      guard let id = taskDetailDraftTaskID else { return }
      newChecklistInputs[id] = newValue.isEmpty ? nil : newValue
    }
  }
  var taskDetailChecklistDrafts: [TaskChecklistItem.ID: String] = [:]
  var taskDetailReminderDate = AppStoreTaskDetailStorage.defaultReminderDate()
  var taskDetailRecurrenceDraft = TaskRecurrenceEditorDraft()
  var isSavingTaskRecurrence = false
  var taskDetailDraftTaskID: LorvexTask.ID?
  /// The task record the draft's fields were last filled from. The draft counts
  /// as edited when it differs from this record, never from the live task: a
  /// change made elsewhere moves the live task out from under an untouched
  /// draft, which would then read as the user's own edit.
  var taskDetailDraftSource: LorvexTask?

  func reset() {
    session = UUID()
    newChecklistInputs = [:]
    loadedTasksByID = [:]
    dependencyTitlesByID = [:]
    resetDraft()
  }

  /// A handoff can outlive the selection. Freeze the editor before the
  /// next task fills these fields. The loaded record caches stay live.
  func copyDraft() -> AppStoreTaskDetailStorage {
    let copy = AppStoreTaskDetailStorage()
    copy.restoreDraft(from: self)
    return copy
  }

  func resetDraft() {
    let empty = AppStoreTaskDetailStorage()
    empty.taskDetailPickerTimeZone = taskDetailPickerTimeZone
    restoreDraft(from: empty)
  }

  /// Copy, reset and restore use the same field list. Saving is transient.
  func restoreDraft(from other: AppStoreTaskDetailStorage) {
    taskDetailTitle = other.taskDetailTitle
    taskDetailNotes = other.taskDetailNotes
    taskDetailPriority = other.taskDetailPriority
    taskDetailEstimatedMinutesText = other.taskDetailEstimatedMinutesText
    taskDetailPlannedDate = other.taskDetailPlannedDate
    taskDetailPlannedDayStash = other.taskDetailPlannedDayStash
    taskDetailHasPlannedDate = other.taskDetailHasPlannedDate
    taskDetailPlannedTime = other.taskDetailPlannedTime
    taskDetailDueDate = other.taskDetailDueDate
    taskDetailDueDayStash = other.taskDetailDueDayStash
    taskDetailHasDueDate = other.taskDetailHasDueDate
    taskDetailAvailableFrom = other.taskDetailAvailableFrom
    taskDetailAvailableFromDayStash = other.taskDetailAvailableFromDayStash
    taskDetailHasAvailableFrom = other.taskDetailHasAvailableFrom
    taskDetailPickerTimeZone = other.taskDetailPickerTimeZone
    taskDetailTagsText = other.taskDetailTagsText
    taskDetailDependsOnText = other.taskDetailDependsOnText
    taskDetailChecklistDrafts = other.taskDetailChecklistDrafts
    taskDetailReminderDate = other.taskDetailReminderDate
    taskDetailRecurrenceDraft = other.taskDetailRecurrenceDraft
    taskDetailDraftTaskID = other.taskDetailDraftTaskID
    taskDetailDraftSource = other.taskDetailDraftSource
    isSavingTaskRecurrence = false
  }

  /// A sensible future default for the reminder picker — tomorrow at 9am in
  /// the product timezone.
  /// `Date()` (now) let a single "Add" without touching the chip schedule a
  /// reminder already in the past.
  static func defaultReminderDate(
    now: Date = Date(),
    timeZone: TimeZone = .autoupdatingCurrent
  ) -> Date {
    TaskReminderDateTime.defaultDate(now: now, timeZone: timeZone)
  }
}
