import Foundation
import LorvexCore

/// The destinations shown by Plan Task in Calendar. The first column and
/// the spillover days must match the grid, including across year boundaries.
struct CalendarPlanPage {
  let period: CalendarVisiblePeriod
  let calendar: Calendar
  let today: Date

  var weeks: [[Date]] {
    let range: (start: Date, dayCount: Int)
    switch period.mode {
    case .day: return [[period.start]]
    case .week: range = (period.start, 7)
    case .month:
      range = CalendarMonthGridModel.gridRange(forMonthContaining: period.start, calendar: calendar)
    }
    return stride(from: 0, to: range.dayCount, by: 7).map { first in
      (first..<(first + 7)).compactMap { calendar.date(byAdding: .day, value: $0, to: range.start) }
    }
  }

  /// A shortcut already on the top level belongs beside its date. Keep
  /// shortcuts one click away in Month, where dates are nested under weeks.
  func shortcut(for date: Date) -> TaskPlanDayChoice? {
    guard period.mode != .month else { return nil }
    let distance = calendar.dateComponents(
      [.day], from: calendar.startOfDay(for: today), to: calendar.startOfDay(for: date)
    ).day
    return TaskPlanDayChoice.allCases.first { $0.daysFromToday == distance }
  }

  func title(for date: Date) -> String {
    let template = calendar.isDate(date, equalTo: today, toGranularity: .year) ? "EMMMd" : "yEMMMd"
    let label = LorvexDateFormatters.string(
      date, template: template, timeZone: calendar.timeZone, locale: LorvexClockFormat.displayLocale, position: .leading
    )
    guard let shortcut = shortcut(for: date) else { return label }
    return "\(shortcut.title) · \(label)"
  }

  func weekTitle(from start: Date, to end: Date) -> String {
    LorvexDateFormatters.range(
      from: start, to: end, template: "MMMd", timeZone: calendar.timeZone,
      locale: LorvexClockFormat.displayLocale, position: .leading)
  }
}
