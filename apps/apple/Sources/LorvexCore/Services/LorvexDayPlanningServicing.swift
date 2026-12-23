import Foundation

/// What one suggestion of a day's times does differently from the stored settings. Times of the day
/// are minutes since midnight.
public struct DayTimesOptions: Sendable, Equatable {
  /// The working hours (`HH:MM`) for this suggestion, each side by itself; nil for the stored one.
  public var workingHoursStart: String?
  public var workingHoursEnd: String?
  /// False suggests as if the calendar were empty.
  public var includesCalendarEvents: Bool
  /// Times that take no task.
  public var keepFree: [Range<Int>]
  /// The part of the day a task belongs in.
  public var taskWindows: [LorvexTask.ID: Range<Int>]

  public init(
    workingHoursStart: String? = nil, workingHoursEnd: String? = nil, includesCalendarEvents: Bool = true,
    keepFree: [Range<Int>] = [], taskWindows: [LorvexTask.ID: Range<Int>] = [:]
  ) {
    self.workingHoursStart = workingHoursStart
    self.workingHoursEnd = workingHoursEnd
    self.includesCalendarEvents = includesCalendarEvents
    self.keepFree = keepFree
    self.taskWindows = taskWindows
  }
}

/// A day's tasks' times.
///
/// Which tasks a day holds is set through the task services (a planned date,
/// deferral). A task's time is part of the task (``LorvexTask/plannedTime``),
/// so a day's times arrive with its tasks; the calls here suggest times, or
/// replace the times of a whole day at once.
public protocol LorvexDayPlanningServicing: Sendable {
  /// Every task with a time on a day from `start` through `end` (inclusive
  /// `yyyy-MM-dd` keys), finished ones included and cancelled or trashed ones
  /// left out, ordered by day, then start.
  func loadTimedTasks(from start: String, through end: String) async throws -> [LorvexTask]

  /// Suggested times for the tasks on `date` (``DayTimesProposal``), with the
  /// stored working hours and the day's calendar. Planning is available for
  /// today and future days in the workspace time zone.
  func proposeDayTimes(date: String) async throws -> DayTimesProposal

  func proposeDayTimes(date: String, options: DayTimesOptions) async throws -> DayTimesProposal

  /// The openings of at least `minimumMinutes` in the working hours of each day
  /// from `start` (today or later) through `end`, six days after `start` when
  /// nil. Calendar events that take time and unfinished tasks with a time
  /// occupy the day. The working hours can be overridden as in a suggestion.
  func loadFreeTime(
    from start: String, through end: String?, minimumMinutes: Int,
    workingHoursStart: String?, workingHoursEnd: String?
  ) async throws -> FreeTimeReport

  /// Move only the remainder whose scheduling inputs still match the preview.
  /// Recheck Today inside the write so intervening edits win.
  func deferUnscheduledTasks(in proposal: DayTimesProposal) async throws -> TaskBatchLifecycleResult

  /// Apply a reviewed change, rechecking it against the live tasks inside the write.
  func commitDayTimes(_ edit: DayTimesEdit) async throws -> DayTimesCommit

  /// Replace the times of `date`'s unfinished tasks with `times`: each listed
  /// task is planned for `date` and takes its time, and every other unfinished
  /// task timed on `date` loses its time and keeps its planned date. Finished
  /// tasks keep their times as the day's record. Every listed task must be
  /// unfinished and appear once. The day must still be today or later when
  /// the write runs. Returns the day's timed tasks in start order.
  func saveDayTimes(date: String, times: [LorvexTaskTime]) async throws -> [LorvexTask]
}
