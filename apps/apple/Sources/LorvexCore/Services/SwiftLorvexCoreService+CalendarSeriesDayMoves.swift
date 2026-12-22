import Foundation
import LorvexDomain
import LorvexStore
import LorvexSync
import LorvexWorkflow

/// The day arithmetic of moving one occurrence of a series: what the move means
/// for the whole series, and where a split cuts it.
extension SwiftLorvexCoreService {
  /// `updates` with the days its occurrence moved to turned into the series'
  /// own. The first day and the end date move by as many days, so no earlier
  /// occurrence and not the last one is lost. In a week with several days only
  /// the moved weekday changes, and the series starts on the first day that is
  /// left.
  static func seriesUpdates(
    movedWith context: CalendarSeriesContext, occurrenceDate: String, updates: ScopedCalendarEventUpdates
  ) throws -> ScopedCalendarEventUpdates {
    guard let newDay = updates.startDate, let recurrence = context.master.recurrence else { return updates }
    let source = context.source
    let oldDay = source.occurrenceState == .replacement ? source.startDate.asString : occurrenceDate
    let days = calendarDayDelta(from: oldDay, to: newDay)
    let firstDay = context.master.startDate.asString
    let span = calendarDaySpan(from: newDay, to: updates.endDate)
    let stayingWeekdays = weekdaysStaying(in: recurrence, whenMoving: oldDay)
    let master = TaskRecurrenceRule.bridgeRule(from: recurrence)
    var updates = updates
    var newFirstDay = movedFirstDay(firstDay, by: days, of: oldDay, staying: stayingWeekdays)
    switch updates.recurrence {
    case .unset:
      let followed =
        try stayingWeekdays.isEmpty
        ? CalendarNormalization.reanchoredRecurrence(recurrence, oldStart: firstDay, newStart: newFirstDay)
        : CalendarNormalization.movingWeekday(in: recurrence, from: oldDay, to: newDay) ?? recurrence
      let moved = movingLastDay(in: followed, by: days, staying: stayingWeekdays)
      if moved != recurrence, let rule = TaskRecurrenceRule.bridgeRule(from: moved, requiringKnownFields: true) {
        updates.recurrence = .set(rule)
      }
    case .set(var rule):
      // The form wrote the rule for the occurrence's new day; the series starts
      // on the first of the rule's weekdays. An end date the form left alone
      // moves with the series.
      if rule.freq == .weekly, let codes = rule.byDay, !codes.isEmpty {
        newFirstDay = weekFrom(newFirstDay).first { codes.contains($0.code) }?.day ?? newFirstDay
      }
      if let lastDay = rule.until, lastDay == master?.until {
        rule.until = movedLastDay(lastDay, by: days, staying: stayingWeekdays)
        updates.recurrence = .set(rule)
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

  /// The weekdays of a weekly rule that stay when the occurrence on `day`
  /// moves; empty when the whole series moves with it.
  static func weekdaysStaying(in recurrence: String, whenMoving day: String) -> Set<String> {
    var codes = CalendarNormalization.weeklyWeekdayCodes(recurrence)
    guard let code = CalendarNormalization.weekdayCode(for: day), codes.remove(code) != nil else { return [] }
    return codes
  }

  /// The first day of a series whose occurrences on the weekday of `oldDay`
  /// move by `days` and whose `staying` weekdays do not.
  private static func movedFirstDay(
    _ firstDay: String, by days: Int, of oldDay: String, staying: Set<String>
  ) -> String {
    let shifted = { LorvexDateFormatters.ymdUTCAddingDays($0, days: days) ?? $0 }
    guard !staying.isEmpty, let movedCode = CalendarNormalization.weekdayCode(for: oldDay) else {
      return shifted(firstDay)
    }
    return weekFrom(firstDay).compactMap { day, code in
      code == movedCode ? shifted(day) : staying.contains(code) ? day : nil
    }.min() ?? shifted(firstDay)
  }

  /// `day` and the six days after it, each with its weekday code.
  private static func weekFrom(_ day: String) -> [(day: String, code: String)] {
    (0..<7).compactMap { offset in
      guard let day = LorvexDateFormatters.ymdUTCAddingDays(day, days: offset),
        let code = CalendarNormalization.weekdayCode(for: day)
      else { return nil }
      return (day, code)
    }
  }

  /// `recurrence` with its end date moved by ``movedLastDay(_:by:staying:)``.
  static func movingLastDay(in recurrence: String, by days: Int, staying: Set<String>) -> String {
    guard let parsed = JSONValue.parse(recurrence), case .object(var rule) = parsed,
      case .string(let lastDay)? = rule["UNTIL"]
    else { return recurrence }
    rule["UNTIL"] = .string(movedLastDay(lastDay, by: days, staying: staying))
    return (try? SyncCanonicalize.canonicalizeJSON(.object(rule))) ?? recurrence
  }

  /// The end date of a series that moved by `days`. An end date that stayed
  /// would cut off the last occurrence, or let one more in. It does stay when
  /// moving it would do that to one of the weekdays that did not move.
  static func movedLastDay(_ lastDay: String, by days: Int, staying: Set<String>) -> String {
    guard let moved = LorvexDateFormatters.ymdUTCAddingDays(lastDay, days: days) else { return lastDay }
    let passed = (1..<(abs(days) + 1)).compactMap {
      LorvexDateFormatters.ymdUTCAddingDays(min(lastDay, moved), days: $0)
    }
    let passesStaying = passed.contains { CalendarNormalization.weekdayCode(for: $0).map(staying.contains) == true }
    return passesStaying ? lastDay : moved
  }

  /// The rule of a tail whose first occurrence moved, with the series' end date
  /// moved too. An end date the edit itself set stays as set.
  static func tailRecurrence(
    _ recurrence: String?, of master: CalendarEventRow, movedFrom oldDay: String, to newDay: String
  ) -> String? {
    guard let recurrence, let original = master.recurrence, oldDay != newDay,
      let lastDay = TaskRecurrenceRule.bridgeRule(from: original)?.until,
      TaskRecurrenceRule.bridgeRule(from: recurrence)?.until == lastDay
    else { return recurrence }
    return movingLastDay(
      in: recurrence, by: calendarDayDelta(from: oldDay, to: newDay),
      staying: weekdaysStaying(in: original, whenMoving: oldDay))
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
