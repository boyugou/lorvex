import LorvexDomain
import LorvexStore

/// Where an event ends after a change that does not name its end day.
extension SwiftLorvexCoreService {
  struct CalendarEventEnd: Equatable {
    /// Days from the start day to the end day.
    var days: Int
    /// The end time as `HH:mm`; nil for an all-day event or an open end.
    var time: String?
  }

  /// The end a change of `row`'s times leaves it with.
  ///
  /// With no end time named, the event keeps its length, as it does in the
  /// app's editors when its start moves. With an end time named, an event
  /// shorter than a day ends on the day it starts when that time comes after
  /// the start, so daytime hours given to a night event do not make it last
  /// into the next day. A longer event keeps its number of days, and so does
  /// any event when `keepsDays` is true.
  ///
  /// `startTime` is the start time the event gets. `endTime` is nil when the
  /// change does not name one, and blank when it removes the end time.
  static func calendarEventEnd(
    of row: CalendarEventRow, startTime: String?, endTime: String?, allDay: Bool, keepsDays: Bool
  ) -> CalendarEventEnd {
    let minutesPerDay = 24 * 60
    let span = calendarDaySpan(from: row.startDate.asString, to: row.endDate?.asString)
    if allDay { return CalendarEventEnd(days: span, time: nil) }
    let start = startTime.flatMap(minutesOfDay)
    var length: Int?
    if let oldStart = row.startTime, let oldEnd = row.endTime {
      let minutes = span * minutesPerDay + oldEnd.minutesOfDay - oldStart.minutesOfDay
      // The clocks of an event inside a repeated hour can run backwards.
      length = minutes >= 0 ? minutes : nil
    }
    guard let endTime else {
      guard let start, let length else {
        return CalendarEventEnd(days: span, time: row.endTime?.asString)
      }
      let end = start + length
      return CalendarEventEnd(
        days: end / minutesPerDay, time: TimeOfDay.fromMinutesSaturating(end % minutesPerDay).asString)
    }
    guard let named = endTime.trimmedNilIfEmpty else { return CalendarEventEnd(days: 0, time: nil) }
    if !keepsDays, let length, length < minutesPerDay, let start, let end = minutesOfDay(named), end >= start {
      return CalendarEventEnd(days: 0, time: named)
    }
    return CalendarEventEnd(days: span, time: named)
  }

  /// The `end_date` and `end_time` an update of the whole event writes. An end
  /// day the caller names stands, and an update that names no time leaves both.
  static func calendarEventEndPatches(
    of row: CalendarEventRow, startDate: String?, endDate: String?, startTime: String?, endTime: String?,
    allDay: Bool?
  ) -> (endDate: Patch<String>, endTime: Patch<String>) {
    guard endDate == nil, startDate != nil || startTime != nil || endTime != nil else {
      return (patchString(endDate), patchString(endTime))
    }
    let end = calendarEventEnd(
      of: row, startTime: startTime ?? row.startTime?.asString, endTime: endTime,
      allDay: allDay ?? row.allDay, keepsDays: false)
    let startDay = startDate ?? row.startDate.asString
    // An event that keeps to one day and stores no end day goes on storing none.
    let endDay =
      end.days > 0 ? shiftedEndDate(from: startDay, daySpan: end.days) : row.endDate.map { _ in startDay }
    let keepsEndTime = endTime != nil || end.time == nil || end.time == row.endTime?.asString
    return (patchString(endDay), keepsEndTime ? patchString(endTime) : patchString(end.time))
  }

  static func shiftedEndDate(from start: String, daySpan: Int) -> String? {
    guard daySpan > 0 else { return nil }
    return LorvexDateFormatters.ymdUTCAddingDays(start, days: daySpan)
  }

  private static func minutesOfDay(_ clock: String) -> Int? {
    guard case .success(let time) = TimeOfDay.parse(clock) else { return nil }
    return time.minutesOfDay
  }
}
