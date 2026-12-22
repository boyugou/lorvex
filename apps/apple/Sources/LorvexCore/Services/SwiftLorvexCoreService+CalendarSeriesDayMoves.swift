import Foundation
import LorvexStore
import LorvexWorkflow

/// The day arithmetic of moving one occurrence of a series: what the move means
/// for the whole series, and where a split cuts it.
extension SwiftLorvexCoreService {
  /// `updates` with the days its occurrence moved to turned into the series'
  /// own: the first day moves by as many days, so no earlier occurrence is
  /// lost. In a week with several days only the moved weekday changes, and the
  /// first day moves with it when it is that weekday.
  static func seriesUpdates(
    movedWith context: CalendarSeriesContext, occurrenceDate: String, updates: ScopedCalendarEventUpdates
  ) -> ScopedCalendarEventUpdates {
    guard let newDay = updates.startDate else { return updates }
    let source = context.source
    let oldDay = source.occurrenceState == .replacement ? source.startDate.asString : occurrenceDate
    let firstDay = context.master.startDate.asString
    let span = calendarDaySpan(from: newDay, to: updates.endDate)
    var updates = updates
    var newFirstDay =
      LorvexDateFormatters.ymdUTCAddingDays(firstDay, days: calendarDayDelta(from: oldDay, to: newDay)) ?? firstDay
    switch updates.recurrence {
    case .unset:
      guard let recurrence = context.master.recurrence,
        CalendarNormalization.weeklyWeekdayCodes(recurrence).count > 1,
        let moved = CalendarNormalization.movingWeekday(in: recurrence, from: oldDay, to: newDay),
        let rule = TaskRecurrenceRule.bridgeRule(from: moved)
      else { break }
      updates.recurrence = .set(rule)
      if CalendarNormalization.weekdayCode(for: firstDay) != CalendarNormalization.weekdayCode(for: oldDay) {
        newFirstDay = firstDay
      }
    case .set(let rule):
      // The form wrote the rule for the occurrence's new day; the series starts
      // on the first of the rule's weekdays.
      if rule.freq == .weekly, let days = rule.byDay, !days.isEmpty {
        newFirstDay =
          (0..<7).compactMap { LorvexDateFormatters.ymdUTCAddingDays(newFirstDay, days: $0) }
          .first { CalendarNormalization.weekdayCode(for: $0).map(days.contains) == true } ?? newFirstDay
      }
    case .clear:
      break
    }
    updates.startDate = newFirstDay
    if updates.endDate != nil {
      updates.endDate = LorvexDateFormatters.ymdUTCAddingDays(newFirstDay, days: span)
    }
    return updates
  }

  /// Where a split at `occurrenceDate` cuts the series when the tail starts on
  /// `newStart`: at the tail's own first day when that is earlier, though never
  /// before an occurrence the first part keeps, so the tail owns all its days.
  static func splitDate(
    of master: CalendarEventRow, at occurrenceDate: String, tailStart newStart: String
  ) throws -> String {
    guard let recurrence = master.recurrence, newStart < occurrenceDate else { return occurrenceDate }
    var cut = occurrenceDate
    while cut > newStart, let previous = LorvexDateFormatters.ymdUTCAddingDays(cut, days: -1),
      previous > master.startDate.asString,
      try !CalendarRecurrence.recursOnDate(
        recurrenceJson: recurrence, baseDateYmd: master.startDate.asString, targetDateYmd: previous)
    {
      cut = previous
    }
    return cut
  }

  static func calendarDaySpan(from start: String, to end: String?) -> Int {
    end.map { max(0, calendarDayDelta(from: start, to: $0)) } ?? 0
  }

  static func calendarDayDelta(from start: String, to end: String) -> Int {
    guard let startDate = LorvexDateFormatters.ymdUTC.date(from: start),
      let endDate = LorvexDateFormatters.ymdUTC.date(from: end)
    else { return 0 }
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = .gmt
    return calendar.dateComponents([.day], from: startDate, to: endDate).day ?? 0
  }
}
