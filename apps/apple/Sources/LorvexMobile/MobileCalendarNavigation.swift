import Foundation

/// All three modes can reach every day in Month, including both end months.
/// Offsets use calendar arithmetic, even where the clocks change.
struct MobileCalendarSpan {
  static let months = -120...120
  let days: ClosedRange<Date>
  let dayOffsets: ClosedRange<Int>
  let weekOffsets: ClosedRange<Int>

  init(today: Date, calendar: Calendar) {
    let bounds = MobileCalendarFoldedMonth.days(around: today, months: Self.months, calendar: calendar)
    days = bounds
    let start = calendar.startOfDay(for: today)
    func offset(_ date: Date) -> Int {
      calendar.dateComponents([.day], from: start, to: date).day ?? 0
    }
    dayOffsets = offset(bounds.lowerBound)...offset(bounds.upperBound)
    weekOffsets = MobileCalendarFoldedMonth.weeks(around: today, days: bounds, calendar: calendar)
  }

  func day(_ date: Date) -> Date {
    min(max(date, days.lowerBound), days.upperBound)
  }
}

/// Keep at most the original 361 page identities. A jump can cross years
/// without allocating a tab for each day or losing its destination. Ordinary
/// swipes keep their neighbors until the selection reaches a window edge.
struct MobileCalendarPages {
  private static let radius = 180
  private(set) var center: Int
  var selection: Int {
    didSet {
      if abs(selection - center) >= Self.radius { center = selection }
    }
  }

  init(selection: Int) {
    center = selection
    self.selection = selection
  }

  func range(within limits: ClosedRange<Int>) -> ClosedRange<Int> {
    ((center - Self.radius)...(center + Self.radius)).clamped(to: limits)
  }
}
