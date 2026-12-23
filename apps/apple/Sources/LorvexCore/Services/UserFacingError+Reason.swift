import Foundation
import LorvexDomain
import LorvexWorkflow

extension UserFacingError {
  /// A failure a person can cause from the app whose wording the app owns, so
  /// the alert reads in the interface language instead of the core's English
  /// message.
  ///
  /// The core throws each of these as a typed error, and ``init(_:)``
  /// recognizes them by case, never by message text:
  ///
  /// - a ``LorvexCoreError/emptyTitle`` (or the workflow's
  ///   ``ValidationError/empty(_:)`` for `title`) for a task saved without a
  ///   title;
  /// - a ``ValidationError/tooLong(field:max:actual:)`` for a task's title,
  ///   notes (`body`), a tag, or any other text field, and for an event's
  ///   (``CalendarEventOpError/field(_:)``);
  /// - a ``ValidationError/tooMany(field:max:actual:)`` for a task's tags, the
  ///   tasks it waits on, or its checklist;
  /// - a ``CircularDependencyError`` for a task made to wait on one that already
  ///   waits on it;
  /// - a ``LorvexCoreError/conflict(message:entity:)`` whose `entity` names the
  ///   tag or memory being renamed onto another one's name;
  /// - a ``CalendarEventOpError/startTimeSkipped(time:date:timezone:)`` for an
  ///   event starting inside a daylight-saving gap;
  /// - a ``ValidationError/tooEarly(field:date:startField:start:)`` for a
  ///   repeating event moved past the day its repeat ends;
  /// - a ``TaskLifecycleError`` for a status change the task refuses: starting
  ///   a task whose dependencies are not finished, starting a done, canceled,
  ///   or Someday task, completing a canceled task, canceling a done task,
  ///   pausing a task that is not in progress, or reopening, completing, or
  ///   cancelling an occurrence of a repeating task whose next occurrence has
  ///   already moved on;
  /// - a ``RecurrenceScheduleError`` for moving an occurrence of a repeating
  ///   task to a day another occurrence of its series already holds;
  /// - a ``HabitReminderError/timeTaken(habitId:time:)`` for a second habit
  ///   reminder at the same time.
  ///
  /// ``localizedMessage`` reads the LorvexCore catalog, so macOS, iOS, and
  /// every other surface show the same translation. The MCP boundary never sees
  /// a reason: it renders the error's own English description.
  public enum Reason: String, Sendable, Equatable, Codable, CaseIterable {
    /// A task saved without a title.
    case titleRequired
    /// A task title longer than its limit.
    case titleTooLong
    /// Task notes longer than their limit.
    case notesTooLong
    /// A tag longer than its limit.
    case tagTooLong
    /// Any other text a person wrote that is longer than its limit.
    case textTooLong
    /// More tags than a task can carry.
    case tooManyTags
    /// More tasks to wait on than a task can carry.
    case tooManyDependencies
    /// An item added to a checklist that holds as many as it can.
    case checklistFull
    /// A task made to wait on one that already waits on it, directly or
    /// through other tasks.
    case circularDependency
    /// A tag renamed onto the name of another tag.
    case tagNameTaken
    /// A memory created or renamed under the name of another memory.
    case memoryNameTaken
    /// A timed event starting at a time the clocks skip when daylight saving
    /// time begins.
    case calendarTimeSkipped
    /// A repeating event moved to a day after the day its repeat ends.
    case repeatEndsBeforeStart
    /// Starting a task whose dependencies are not all finished.
    case taskStartBlocked
    /// Starting a task that is already done.
    case startingDoneTask
    /// Starting a task that was canceled.
    case startingCanceledTask
    /// Starting a task parked in Someday.
    case startingSomedayTask
    /// Completing a task that was canceled.
    case completingCanceledTask
    /// Canceling a task that is already done.
    case cancelingDoneTask
    /// Pausing a task that is not in progress.
    case pausingUnstartedTask
    /// Reopening an occurrence of a repeating task whose next occurrence has
    /// already moved on.
    case reopeningAdvancedRepeat
    /// Completing an occurrence of a repeating task again after its next
    /// occurrence has already moved on.
    case completingAdvancedRepeat
    /// Cancelling an occurrence of a repeating task after its next occurrence
    /// has already moved on.
    case cancelingAdvancedRepeat
    /// Turning off the repeat on an occurrence of a repeating task, or
    /// cancelling its series, after a later occurrence was completed.
    case endingRepeatWithCompletedOccurrence
    /// Moving an occurrence of a repeating task to a day another occurrence of
    /// the same series already holds.
    case repeatDayTaken
    /// A habit reminder at a time the habit already has one.
    case habitReminderTimeTaken
    /// A record whose combined content is too long to sync.
    case recordTooLongToSync

    /// The reason `error` carries, or `nil` when it is none of the typed
    /// failures above.
    public init?(_ error: Error) {
      if case let CalendarEventOpError.field(refusal) = error {
        self.init(refusal)
        return
      }
      if case LorvexCoreError.emptyTitle = error {
        self = .titleRequired
        return
      }
      if case ValidationError.empty("title") = error {
        self = .titleRequired
        return
      }
      if case let ValidationError.tooLong(field, _, _) = error {
        switch field {
        case "title": self = .titleTooLong
        case "body": self = .notesTooLong
        case "tag", "tags": self = .tagTooLong
        default: self = .textTooLong
        }
        return
      }
      if case let ValidationError.tooMany(field, _, _) = error {
        switch field {
        case "tags": self = .tooManyTags
        case "depends_on", "depends_on_add": self = .tooManyDependencies
        case "task_checklist_items": self = .checklistFull
        default: return nil
        }
        return
      }
      if error is CircularDependencyError {
        self = .circularDependency
        return
      }
      if case ValidationError.tooEarly("recurrence.UNTIL", _, _, _) = error {
        self = .repeatEndsBeforeStart
        return
      }
      if case let LorvexCoreError.conflict(_, entity?) = error {
        switch entity {
        case .tag: self = .tagNameTaken
        case .memory: self = .memoryNameTaken
        case .list, .habit, .calendarEvent, .calendarSeries: return nil
        }
        return
      }
      if case CalendarEventOpError.startTimeSkipped = error {
        self = .calendarTimeSkipped
        return
      }
      if let lifecycle = error as? TaskLifecycleError {
        switch lifecycle {
        case .startBlockedByDependencies: self = .taskStartBlocked
        case .startRequiresOpenTask(.completed): self = .startingDoneTask
        case .startRequiresOpenTask(.cancelled): self = .startingCanceledTask
        case .startRequiresOpenTask(.someday): self = .startingSomedayTask
        case .startRequiresOpenTask(.open), .startRequiresOpenTask(.inProgress): return nil
        case .finishedTaskTransition(_, from: .cancelled, to: .completed):
          self = .completingCanceledTask
        case .finishedTaskTransition(_, from: .completed, to: .cancelled):
          self = .cancelingDoneTask
        case .finishedTaskTransition: return nil
        case .pauseRequiresStartedTask: self = .pausingUnstartedTask
        case .reopenBlockedByAdvancedSuccessor, .reopenBlockedByOtherGeneration,
          .reopenBlockedByLaterOccurrence:
          self = .reopeningAdvancedRepeat
        case .completeBlockedByAdvancedSuccessor: self = .completingAdvancedRepeat
        case .cancelBlockedByAdvancedSuccessor: self = .cancelingAdvancedRepeat
        case .seriesEndBlockedByCompletedOccurrence:
          self = .endingRepeatWithCompletedOccurrence
        }
        return
      }
      if case RecurrenceScheduleError.occurrenceDateTaken = error {
        self = .repeatDayTaken
        return
      }
      if case HabitReminderError.timeTaken = error {
        self = .habitReminderTimeTaken
        return
      }
      if case let LorvexCoreError.validation(field, _) = error, field == LorvexCoreError.syncPayloadField {
        self = .recordTooLongToSync
        return
      }
      return nil
    }

    /// The sentence an alert shows for this reason, in the interface language.
    public var localizedMessage: String {
      switch self {
      case .titleRequired:
        String(
          localized: "error.reason.title_required",
          defaultValue: "A task needs a title. Add one and try again.",
          table: "Localizable", bundle: CoreL10n.bundle)
      case .titleTooLong:
        String(
          localized: "error.reason.title_too_long",
          defaultValue: "This title is too long. Shorten it and try again.",
          table: "Localizable", bundle: CoreL10n.bundle)
      case .notesTooLong:
        String(
          localized: "error.reason.notes_too_long",
          defaultValue: "These notes are too long. Shorten them and try again.",
          table: "Localizable", bundle: CoreL10n.bundle)
      case .tagTooLong:
        String(
          localized: "error.reason.tag_too_long",
          defaultValue: "A tag is too long. Shorten it and try again.",
          table: "Localizable", bundle: CoreL10n.bundle)
      case .textTooLong:
        String(
          localized: "error.reason.text_too_long",
          defaultValue: "This text is too long. Shorten it and try again.",
          table: "Localizable", bundle: CoreL10n.bundle)
      case .tooManyTags:
        String(
          localized: "error.reason.too_many_tags",
          defaultValue: "This task has too many tags. Remove some and try again.",
          table: "Localizable", bundle: CoreL10n.bundle)
      case .tooManyDependencies:
        String(
          localized: "error.reason.too_many_dependencies",
          defaultValue: "This task waits on too many tasks. Remove some and try again.",
          table: "Localizable", bundle: CoreL10n.bundle)
      case .checklistFull:
        String(
          localized: "error.reason.checklist_full",
          defaultValue: "This checklist is full. Remove an item before adding another.",
          table: "Localizable", bundle: CoreL10n.bundle)
      case .circularDependency:
        String(
          localized: "error.reason.circular_dependency",
          defaultValue:
            "That task is already waiting on this one, so they can’t wait on each other. Choose another task.",
          table: "Localizable", bundle: CoreL10n.bundle)
      case .repeatEndsBeforeStart:
        String(
          localized: "error.reason.repeat_ends_before_start",
          defaultValue:
            "The repeat ends before that day. Choose an earlier day, or change the repeat first.",
          table: "Localizable", bundle: CoreL10n.bundle)
      case .tagNameTaken:
        String(
          localized: "error.reason.tag_name_taken",
          defaultValue: "A tag with this name already exists. Choose another name.",
          table: "Localizable", bundle: CoreL10n.bundle)
      case .memoryNameTaken:
        String(
          localized: "error.reason.memory_name_taken",
          defaultValue: "A memory with this name already exists. Choose another name.",
          table: "Localizable", bundle: CoreL10n.bundle)
      case .calendarTimeSkipped:
        String(
          localized: "error.reason.calendar_time_skipped",
          defaultValue:
            "This time doesn’t exist on that day because the clocks move forward for daylight saving time. Pick an earlier or later time.",
          table: "Localizable", bundle: CoreL10n.bundle)
      case .taskStartBlocked:
        String(
          localized: "error.reason.task_start_blocked",
          defaultValue: "This task depends on tasks that aren’t done yet. Finish or cancel them first.",
          table: "Localizable", bundle: CoreL10n.bundle)
      case .startingDoneTask:
        String(
          localized: "error.reason.starting_done_task",
          defaultValue: "This task is already done. Reopen it before starting it.",
          table: "Localizable", bundle: CoreL10n.bundle)
      case .startingCanceledTask:
        String(
          localized: "error.reason.starting_canceled_task",
          defaultValue: "This task was cancelled. Reopen it before starting it.",
          table: "Localizable", bundle: CoreL10n.bundle)
      case .startingSomedayTask:
        String(
          localized: "error.reason.starting_someday_task",
          defaultValue: "This task is in Someday. Reopen it before starting it.",
          table: "Localizable", bundle: CoreL10n.bundle)
      case .completingCanceledTask:
        String(
          localized: "error.reason.completing_canceled_task",
          defaultValue: "This task was cancelled. Reopen it before completing it.",
          table: "Localizable", bundle: CoreL10n.bundle)
      case .cancelingDoneTask:
        String(
          localized: "error.reason.canceling_done_task",
          defaultValue: "This task is already done. Reopen it before you cancel it.",
          table: "Localizable", bundle: CoreL10n.bundle)
      case .pausingUnstartedTask:
        String(
          localized: "error.reason.pausing_unstarted_task",
          defaultValue: "Only a task in progress can be paused.",
          table: "Localizable", bundle: CoreL10n.bundle)
      case .reopeningAdvancedRepeat:
        String(
          localized: "error.reason.reopening_advanced_repeat",
          defaultValue:
            "This repeating task has already moved on to its next occurrence, so it can’t be reopened.",
          table: "Localizable", bundle: CoreL10n.bundle)
      case .completingAdvancedRepeat:
        String(
          localized: "error.reason.completing_advanced_repeat",
          defaultValue:
            "This repeating task has already moved on to its next occurrence, so it can’t be completed again.",
          table: "Localizable", bundle: CoreL10n.bundle)
      case .cancelingAdvancedRepeat:
        String(
          localized: "error.reason.canceling_advanced_repeat",
          defaultValue:
            "This repeating task has already moved on to its next occurrence, so it can’t be cancelled.",
          table: "Localizable", bundle: CoreL10n.bundle)
      case .endingRepeatWithCompletedOccurrence:
        String(
          localized: "error.reason.ending_completed_repeat",
          defaultValue:
            "A later occurrence of this repeating task is already completed. Turn off the repeat on the latest occurrence instead.",
          table: "Localizable", bundle: CoreL10n.bundle)
      case .repeatDayTaken:
        String(
          localized: "error.reason.repeat_day_taken",
          defaultValue:
            "Another occurrence of this repeating task already falls on that day. Choose a different day.",
          table: "Localizable", bundle: CoreL10n.bundle)
      case .habitReminderTimeTaken:
        String(
          localized: "error.reason.habit_reminder_time_taken",
          defaultValue: "This habit already has a reminder at that time. Choose another time.",
          table: "Localizable", bundle: CoreL10n.bundle)
      case .recordTooLongToSync:
        String(
          localized: "error.reason.record_too_long_to_sync",
          defaultValue: "This item is too long to sync. Shorten its longest text and try again.",
          table: "Localizable", bundle: CoreL10n.bundle)
      }
    }
  }
}
