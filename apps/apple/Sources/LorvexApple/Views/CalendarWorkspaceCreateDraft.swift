import Foundation

extension AppStore {
  /// A draft of a new event for a click or a drag on a time grid: the
  /// Calendar workspace's and Today's day rail. `minutes` is the start minute
  /// of the day; `durationMinutes` is the requested length (up to an hour for a click,
  /// the dragged span for a drag, at least 15). `dayCalendar` is the calendar
  /// the grid lays its days out in. A drag to the bottom of the grid ends the
  /// event at midnight, the start of the next day.
  func newCalendarEventDraft(
    date: Date, minutes: Int, durationMinutes: Int = 60, dayCalendar: Calendar
  ) -> CalendarEventDraft {
    CalendarEventDraft(
      timing: .timed(
        on: date, atMinute: minutes, minutes: max(1, durationMinutes),
        timeZone: logicalTimeZone, dayCalendar: dayCalendar))
  }
}
