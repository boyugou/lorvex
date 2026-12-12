import Foundation
import LorvexCore
import Observation

/// Holds runtime state for the calendar domain: the loaded timeline snapshot,
/// the tasks drawn in its window, and what the workspace has selected. The
/// event form's draft fields live in ``AppStoreCalendarDraftStorage``.
@MainActor
@Observable
final class AppStoreCalendarStorage {
  var timelinePresentation: CalendarTimelinePresentation?
  /// The loaded window's tasks, planned (or, unplanned, due) in it; a task
  /// with a time is drawn on the time axis of its planned day.
  var calendarScheduledTasks: [LorvexTask]?
  let unplanned = CalendarUnplannedTaskList()
  /// Monotonic generation stamp for in-flight timeline loads. A load captures it
  /// at entry and only commits its results if it is still the latest, so two
  /// overlapping loads (week navigation, the EventKit observer, the today
  /// refetch) can't pair one window's events with another window's tasks.
  var timelineLoadToken = 0
  var requestedWindow: CalendarTimelineWindow?
  /// The calendar event whose detail inspector is open in the workspace's right
  /// panel. Nil hides the panel. Cleared when the event leaves the visible
  /// timeline (navigation, deletion, or a filter change).
  var selectedCalendarEventID: String?
  /// The event ``selectedCalendarEventID`` was chosen from, kept so a selection
  /// made from a search result can move onto the loaded occurrence it stands
  /// for (``AppStore/adoptSelectedCalendarOccurrence()``). Meaningful only
  /// while its id equals ``selectedCalendarEventID``.
  var selectedCalendarEventReference: CalendarTimelineEvent?
  /// The day the Calendar workspace shows next (``AppStore/calendarPendingDayKey``).
  var calendarPendingDayKey: String?

  func reset() {
    timelineLoadToken &+= 1
    requestedWindow = nil
    timelinePresentation = nil
    calendarScheduledTasks = nil
    unplanned.reset()
    selectedCalendarEventID = nil
    selectedCalendarEventReference = nil
    calendarPendingDayKey = nil
  }
}
