import Foundation
import LorvexCore

extension MobileStore {
  /// The logical today as the start of that day in `calendar`'s time zone:
  /// the day every calendar mode marks and returns to with Today. It follows
  /// the product day, so after midnight and before the day boundary it is
  /// still the day before.
  func calendarToday(in calendar: Calendar) -> Date {
    PlannedDayBridge.displayDate(forLogicalDay: logicalTodayString, timeZone: calendar.timeZone)
      ?? calendar.startOfDay(for: now())
  }

  /// The day requested by a mode switch or a link, as the start of that day
  /// in `calendar`'s time zone.
  func calendarPendingDay(in calendar: Calendar) -> Date? {
    calendarPendingDayKey.flatMap {
      PlannedDayBridge.displayDate(forLogicalDay: $0, timeZone: calendar.timeZone)
    }
  }

  func consumeCalendarPendingDay(in calendar: Calendar) -> Date? {
    let day = calendarPendingDay(in: calendar)
    calendarPendingDayKey = nil
    return day
  }
}
