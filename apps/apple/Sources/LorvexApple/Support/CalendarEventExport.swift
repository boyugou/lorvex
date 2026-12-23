import Foundation
import LorvexCore
import LorvexDomain

struct CalendarEventExport: Equatable, Sendable {
  var title: String
  var startDate: Date
  var endDate: Date
  var isAllDay: Bool
  var timeZone: TimeZone?
  var location: String?
  var notes: String?
  var recurrence: String?
}

extension CalendarEventExport {
  /// `event` as Apple Calendar stores it. The event's day and clock fields are
  /// Gregorian, whatever calendar the device shows dates in, and are read in the
  /// event's own time zone, or in `deviceTimeZone` when it has none.
  init?(event: CalendarTimelineEvent, notes: String?, deviceTimeZone: TimeZone = .current) {
    let projection = event.allDay ? nil : event.projection
    let timeZone = event.allDay ? nil : event.timezone.flatMap(TimeZone.init(identifier:))
    let calendar = LorvexDateFormatters.gregorianCalendar(timeZone: timeZone ?? deviceTimeZone)
    guard
      let startDate = projection?.start ?? Self.date(from: event.startDate, time: event.startTime, calendar: calendar)
    else { return nil }

    let resolvedEndDate: Date
    if let projection {
      // EventKit requires an end date. Use the default span only when Lorvex has no end.
      resolvedEndDate = projection.end ?? startDate.addingTimeInterval(30 * 60)
    } else if event.allDay {
      // Lorvex stores the last occupied day; EventKit's all-day end is that
      // day at 23:59:59. A nil end remains a one-day event.
      let inclusiveEnd =
        event.endDate.flatMap { Self.date(from: $0, time: nil, calendar: calendar) }
        ?? startDate
      resolvedEndDate = AllDayEventSpan.eventKitEnd(
        start: startDate, inclusiveEnd: inclusiveEnd, calendar: calendar)
    } else if let endTime = event.endTime,
      let parsedEnd = Self.date(from: event.endDate ?? event.startDate, time: endTime, calendar: calendar)
    {
      // For legacy input, an earlier clock with no end day crosses midnight.
      // A clock equal to the start represents a point on that day.
      if event.endDate == nil, parsedEnd < startDate {
        guard let tomorrow = calendar.date(byAdding: .day, value: 1, to: parsedEnd) else { return nil }
        resolvedEndDate = tomorrow
      } else {
        resolvedEndDate = parsedEnd
      }
    } else {
      resolvedEndDate = startDate.addingTimeInterval(30 * 60)
    }

    guard resolvedEndDate >= startDate else { return nil }

    self.title = event.title
    self.startDate = startDate
    self.endDate = resolvedEndDate
    self.isAllDay = event.allDay
    self.timeZone = timeZone
    self.location = event.location.trimmedNilIfEmpty
    self.notes = notes.trimmedNilIfEmpty
    self.recurrence = event.recurrenceRule
  }

  private static func date(from ymd: String, time: String?, calendar: Calendar) -> Date? {
    let parts = ymd.split(separator: "-").compactMap { Int($0) }
    guard parts.count == 3 else { return nil }
    let timeParts = (time ?? "00:00").split(separator: ":").compactMap { Int($0) }
    guard timeParts.count >= 2 else { return nil }

    var components = DateComponents()
    components.calendar = calendar
    components.timeZone = calendar.timeZone
    components.year = parts[0]
    components.month = parts[1]
    components.day = parts[2]
    components.hour = timeParts[0]
    components.minute = timeParts[1]
    return components.date
  }
}
