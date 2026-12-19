import Foundation

// MARK: - Progress / scheduling

/// Whether a habit is tracked as a single yes/no completion per period
/// (``binary``) or as an accumulating numeric count (``accumulative``).
/// The snake_case `rawValue` is the canonical wire form for MCP responses and
/// platform surfaces.
public enum HabitProgressKind: String, Sendable, Equatable, Codable, CaseIterable {
  case binary
  case accumulative
}

public func habitProgressKind(targetCount: Int64) -> HabitProgressKind {
  if max(targetCount, 1) > 1 { return .accumulative }
  return .binary
}

/// True iff a habit with `cadence` is "scheduled" on `date` — i.e. a
/// completion on that day counts toward the period bucket.
///
/// A `weekly` cadence with no pinned weekdays (nil or an empty set) is treated
/// as "every day" so the habit surfaces rather than silently never firing.
public func isHabitScheduledOnDay(_ cadence: HabitCadence, _ date: LorvexDate) -> Bool {
  switch cadence {
  case .daily, .monthly:
    return true
  case let .weekly(days):
    guard let configured = days, !configured.isEmpty else { return true }
    return configured.contains(WeekDay.from(date: date))
  case let .timesPerWeek(count):
    return count > 0
  }
}

/// True iff a habit's *reminders* should fire on `date`.
///
/// Identical to ``isHabitScheduledOnDay(_:_:)`` for every cadence except
/// ``HabitCadence/monthly(dayOfMonth:)``. A monthly habit is "scheduled" every
/// day (a completion on any day counts toward the month's target), but its
/// reminder fires on exactly one day — the configured `dayOfMonth`, clamped to
/// the month's last day, defaulting to the 1st. Reminder scheduling must gate
/// on this rather than ``isHabitScheduledOnDay(_:_:)`` or a monthly reminder
/// would fire every day until the month's target was met.
public func isHabitReminderDay(_ cadence: HabitCadence, _ date: LorvexDate) -> Bool {
  switch cadence {
  case let .monthly(dayOfMonth):
    return date.ymd.day
      == effectiveMonthlyDay(dayOfMonth, year: date.ymd.year, month: date.ymd.month)
  default:
    return isHabitScheduledOnDay(cadence, date)
  }
}

/// The day-of-month a monthly habit's reminder fires on for a given month: the
/// configured `dayOfMonth` (defaulting to 1) clamped down to the month's last
/// day, so a habit set to day 31 fires on Feb 28/29, Apr 30, and so on.
public func effectiveMonthlyDay(_ dayOfMonth: Int?, year: Int, month: Int) -> Int {
  let requested = max(dayOfMonth ?? 1, 1)
  return min(requested, daysInGregorianMonth(year: year, month: month))
}

private func daysInGregorianMonth(year: Int, month: Int) -> Int {
  let cal = IsoDate.calendar
  var comps = DateComponents()
  comps.year = year
  comps.month = month
  comps.day = 1
  guard let date = cal.date(from: comps),
    let range = cal.range(of: .day, in: .month, for: date)
  else { return 31 }
  return range.count
}

/// Completions one period of `cadence` needs: the scheduled slots in the
/// period times the per-day `targetCount` (at least 1). The product saturates
/// at `Int64.max` rather than overflowing, so a habit stored with an extreme
/// target or times-per-week count still plans its reminders.
public func habitRequiredCompletionsPerPeriod(
  _ cadence: HabitCadence, targetCount: Int64
) -> Int64 {
  let targetCount = max(targetCount, 1)
  let scheduledSlots: Int64
  switch cadence {
  case .daily, .monthly:
    scheduledSlots = 1
  case let .weekly(days):
    scheduledSlots = max(Int64(days?.count ?? 1), 1)
  case let .timesPerWeek(count):
    scheduledSlots = max(count, 1)
  }
  let (required, overflowed) = scheduledSlots.multipliedReportingOverflow(by: targetCount)
  return overflowed ? Int64.max : required
}

/// Number of independently met calendar dates required for one streak period.
/// A date reaches this projection only after its stored completion value meets
/// the habit's per-day target, so `targetCount` must not be multiplied into this
/// requirement a second time. Weekly-every-day has seven scheduled dates; a
/// pinned week uses its normalized weekday count; `times_per_week` uses its N.
public func habitRequiredMetDaysPerStreakPeriod(_ cadence: HabitCadence) -> Int64 {
  switch cadence {
  case .daily, .monthly:
    return 1
  case .weekly:
    return Int64(cadence.weekdays?.count ?? WeekDay.allCases.count)
  case let .timesPerWeek(count):
    return max(count, 1)
  }
}

/// The number of completions a cadence's schedule genuinely *expects* over the
/// inclusive day range `from...to` — the adherence denominator.
///
/// Counts the scheduled occurrences that have actually come DUE inside the
/// window, respecting *which* days each cadence pins, instead of pro-rating a
/// per-period quota linearly across the raw day count. Pro-rating a young
/// non-daily habit against a fractional expectation (a `times_per_week(3)`
/// habit's `3 × 1/7 ≈ 0.43`) lets a single completion saturate the ratio to
/// 100%, or reads a spurious fraction on a pinned habit created on a day it is
/// not scheduled; counting due occurrences avoids both.
///
/// Each due occurrence expects `max(targetCount, 1)` completions. Per cadence:
/// - ``daily`` — every day in the range is due, giving `dayCount × targetCount`
///   (identical to a linear daily pro-rate: daily behavior is unchanged).
/// - ``weekly`` — each day whose weekday the cadence pins is one due occurrence;
///   a `nil`/empty weekday set ("every day") makes every day due. A window that
///   contains no pinned weekday has **zero** due occurrences — the caller reads
///   that as "nothing due yet", not a fraction.
/// - ``monthly`` — the one day-of-month the habit fires on
///   (``effectiveMonthlyDay(_:year:month:)``, clamped to the month's last day) is
///   the due occurrence, matched by ``isHabitReminderDay(_:_:)``. A window before
///   that day has come round has zero; a 30-day window straddling two months can
///   legitimately contain two due occurrences.
/// - ``timesPerWeek`` — the whole ISO week is the period: every ISO week the
///   window touches contributes the full `count` quota, so the current
///   (in-progress) week's quota is in play from its first day. A partially met
///   young week therefore reads a real fraction (1 of 3 → ⅓) rather than a
///   saturated 100%.
///
/// `excused` lists days the user deliberately set aside for the habit. A daily or
/// weekly occurrence that falls on an excused day is not due, so a skipped day is
/// not counted as missed. Monthly and `times_per_week` cadences ignore it: their
/// quota belongs to a period, not to one particular day.
///
/// `from` and `to` are inclusive; a reversed range (`from > to`) yields 0.
public func habitScheduledOccurrencesDue(
  _ cadence: HabitCadence, targetCount: Int64, from: LorvexDate, to: LorvexDate,
  excused: [LorvexDate] = []
) -> Double {
  let perOccurrence = Double(max(targetCount, 1))
  let fromDay = IsoDate.dayNumber(from.ymd)
  let toDay = IsoDate.dayNumber(to.ymd)
  guard fromDay <= toDay else { return 0 }

  switch cadence {
  case let .timesPerWeek(count):
    var weeks: Set<ISOWeekKey> = []
    var day = fromDay
    while day <= toDay {
      weeks.insert(isoWeekKey(LorvexDate(ymd: IsoDate.ymdFromDayNumber(day))))
      day += 1
    }
    return Double(max(count, 1)) * perOccurrence * Double(weeks.count)
  case .daily, .weekly, .monthly:
    var excusedDays: Set<Int> = []
    if case .monthly = cadence {
      // A monthly occurrence belongs to the month, so no single day is excused.
    } else {
      excusedDays = Set(excused.map { IsoDate.dayNumber($0.ymd) })
    }
    var dueDays = 0
    var day = fromDay
    while day <= toDay {
      if !excusedDays.contains(day),
        isHabitReminderDay(cadence, LorvexDate(ymd: IsoDate.ymdFromDayNumber(day)))
      {
        dueDays += 1
      }
      day += 1
    }
    return Double(dueDays) * perOccurrence
  }
}

public func habitUsesWeekBucket(_ cadence: HabitCadence) -> Bool {
  switch cadence {
  case .daily, .monthly: return false
  default: return true
  }
}

// MARK: - Streaks

public enum HabitStreakFrequency: Sendable, Equatable, Hashable {
  case daily
  case weekly
  case monthly

  /// `"daily" → daily`, `"monthly" → monthly`, everything else (including
  /// `"weekly"` and `"times_per_week"`) → ``weekly`` (the week-bucket branch).
  public static func fromWireString(_ value: String) -> HabitStreakFrequency {
    switch value {
    case "daily": return .daily
    case "monthly": return .monthly
    default: return .weekly
    }
  }
}

/// The streak that is alive as of `today`, over `dates` (one entry per day whose
/// completion met the habit's target). `targetCount` is the number of met days a
/// week needs for the weekly branch and the monthly requirement for the monthly
/// branch.
///
/// `excused` lists the days the user deliberately set aside while the habit was
/// scheduled. An excused day never lengthens a streak and never ends one:
/// - daily: the day is left out of the calendar, so the days on either side of it
///   count as consecutive;
/// - weekly: a week needs that many fewer met days, and a week whose every
///   required day is excused neither adds to the streak nor ends it;
/// - monthly: ignored, since a monthly requirement belongs to the month.
public func computeHabitCurrentStreak(
  dates: [LorvexDate], today: LorvexDate,
  frequency: HabitStreakFrequency, targetCount: Int64,
  excused: [LorvexDate] = []
) -> Int64 {
  switch frequency {
  case .daily:
    let sorted = dates.sorted(by: >)
    return dailyCurrentStreak(sorted, today: today, excused: excusedDayNumbers(excused))
  case .weekly:
    return weeklyCurrentStreak(dates, today: today, targetCount: targetCount, excused: excused)
  case .monthly:
    return monthlyCurrentStreak(dates, today: today, targetCount: targetCount)
  }
}

/// The longest streak anywhere in `dates`, with `excused` days treated as in
/// ``computeHabitCurrentStreak(dates:today:frequency:targetCount:excused:)``.
public func computeHabitLongestStreak(
  dates: [LorvexDate], frequency: HabitStreakFrequency, targetCount: Int64,
  excused: [LorvexDate] = []
) -> Int64 {
  let sorted = dates.sorted(by: <)
  switch frequency {
  case .daily: return dailyLongestStreak(sorted, excused: excusedDayNumbers(excused))
  case .weekly: return weeklyLongestStreak(sorted, targetCount: targetCount, excused: excused)
  case .monthly: return monthlyLongestStreak(sorted, targetCount: targetCount)
  }
}

private func excusedDayNumbers(_ excused: [LorvexDate]) -> Set<Int> {
  Set(excused.map { IsoDate.dayNumber($0.ymd) })
}

/// Whether some day strictly between `older` and `newer` is not excused, so the
/// two days are not adjacent once excused days are left out of the calendar.
private func hasUnexcusedDay(
  between older: LorvexDate, and newer: LorvexDate, excused: Set<Int>
) -> Bool {
  var day = IsoDate.dayNumber(older.ymd) + 1
  let end = IsoDate.dayNumber(newer.ymd)
  while day < end {
    if !excused.contains(day) { return true }
    day += 1
  }
  return false
}

/// `newer` follows `older` by at least a day and every day between them is
/// excused.
private func daysAreLinked(
  _ older: LorvexDate, _ newer: LorvexDate, excused: Set<Int>
) -> Bool {
  guard daysBetween(from: older, to: newer) >= 1 else { return false }
  return !hasUnexcusedDay(between: older, and: newer, excused: excused)
}

private func dailyCurrentStreak(
  _ datesDesc: [LorvexDate], today: LorvexDate, excused: Set<Int>
) -> Int64 {
  guard !datesDesc.isEmpty else { return 0 }
  if daysBetween(from: datesDesc[0], to: today) > 1,
    hasUnexcusedDay(between: datesDesc[0], and: today, excused: excused)
  {
    return 0
  }
  var streak: Int64 = 1
  var i = 1
  while i < datesDesc.count {
    if daysAreLinked(datesDesc[i], datesDesc[i - 1], excused: excused) {
      streak += 1
    } else {
      break
    }
    i += 1
  }
  return streak
}

private func dailyLongestStreak(_ datesAsc: [LorvexDate], excused: Set<Int>) -> Int64 {
  guard !datesAsc.isEmpty else { return 0 }
  var longest: Int64 = 1
  var current: Int64 = 1
  for i in 1..<datesAsc.count {
    if daysAreLinked(datesAsc[i - 1], datesAsc[i], excused: excused) {
      current += 1
      longest = max(longest, current)
    } else {
      current = 1
    }
  }
  return longest
}

/// How one ISO week stands against the streak requirement once its excused days
/// are taken off what it needs.
private enum WeekOutcome {
  case met
  /// Every required day of the week was excused: it neither adds nor ends.
  case bridged
  case missed
}

private func weekOutcome(count: Int64, excused: Int64, target: Int64) -> WeekOutcome {
  let required = max(target - excused, 0)
  if count > 0 && count >= required { return .met }
  return required == 0 ? .bridged : .missed
}

private func excusedWeekCounts(_ excused: [LorvexDate]) -> [ISOWeekKey: Int64] {
  var counts: [ISOWeekKey: Int64] = [:]
  for day in Set(excused.map { IsoDate.dayNumber($0.ymd) }) {
    counts[isoWeekKey(LorvexDate(ymd: IsoDate.ymdFromDayNumber(day))), default: 0] += 1
  }
  return counts
}

private func weeklyCurrentStreak(
  _ dates: [LorvexDate], today: LorvexDate, targetCount: Int64, excused: [LorvexDate]
) -> Int64 {
  guard !dates.isEmpty else { return 0 }
  var weekCounts: [ISOWeekKey: Int64] = [:]
  for d in dates {
    let k = isoWeekKey(d)
    weekCounts[k, default: 0] += 1
  }
  let excusedWeeks = excusedWeekCounts(excused)
  let target = max(targetCount, 1)
  let todayWeek = isoWeekKey(today)
  let currentOutcome = weekOutcome(
    count: weekCounts[todayWeek] ?? 0, excused: excusedWeeks[todayWeek] ?? 0, target: target)
  var streak: Int64 = currentOutcome == .met ? 1 : 0

  var cursor = addDays(isoWeekStart(year: todayWeek.year, week: todayWeek.week), -1)
  var weeksWalked = 0
  while weeksWalked < 10_000 {
    let week = isoWeekKey(cursor)
    switch weekOutcome(
      count: weekCounts[week] ?? 0, excused: excusedWeeks[week] ?? 0, target: target)
    {
    case .missed: return streak
    case .met: streak += 1
    case .bridged: break
    }
    cursor = addDays(isoWeekStart(year: week.year, week: week.week), -1)
    weeksWalked += 1
  }
  return streak
}

private func weeklyLongestStreak(
  _ datesAsc: [LorvexDate], targetCount: Int64, excused: [LorvexDate]
) -> Int64 {
  guard !datesAsc.isEmpty else { return 0 }
  var weekCounts: [ISOWeekKey: Int64] = [:]
  for d in datesAsc {
    let k = isoWeekKey(d)
    weekCounts[k, default: 0] += 1
  }
  let excusedWeeks = excusedWeekCounts(excused)
  let target = max(targetCount, 1)
  var longest: Int64 = 0
  var current: Int64 = 0
  var prevKey: ISOWeekKey? = nil

  // Iterate in ascending order over every week that has a met day or an excused day.
  let orderedKeys = Set(weekCounts.keys).union(excusedWeeks.keys).sorted { (lhs, rhs) in
    if lhs.year != rhs.year { return lhs.year < rhs.year }
    return lhs.week < rhs.week
  }
  for key in orderedKeys {
    let isConsecutive: Bool
    if let prev = prevKey {
      let prevStart = isoWeekStart(year: prev.year, week: prev.week)
      let thisStart = isoWeekStart(year: key.year, week: key.week)
      isConsecutive = daysBetween(from: prevStart, to: thisStart) == 7
    } else {
      isConsecutive = false
    }
    if !isConsecutive { current = 0 }
    switch weekOutcome(
      count: weekCounts[key] ?? 0, excused: excusedWeeks[key] ?? 0, target: target)
    {
    case .met:
      current += 1
      longest = max(longest, current)
    case .bridged:
      break
    case .missed:
      current = 0
    }
    prevKey = key
  }
  return longest
}

private func monthlyCurrentStreak(
  _ dates: [LorvexDate], today: LorvexDate, targetCount: Int64
) -> Int64 {
  guard !dates.isEmpty else { return 0 }
  var monthCounts: [MonthKey: Int64] = [:]
  for d in dates {
    monthCounts[MonthKey(year: d.ymd.year, month: d.ymd.month), default: 0] += 1
  }
  let target = max(targetCount, 1)
  let todayKey = MonthKey(year: today.ymd.year, month: today.ymd.month)
  let currentMonthCount = monthCounts[todayKey] ?? 0
  var streak: Int64 = currentMonthCount >= target ? 1 : 0
  var cursor = prevMonth(todayKey)
  while true {
    let count = monthCounts[cursor] ?? 0
    if count < target { break }
    streak += 1
    cursor = prevMonth(cursor)
    if streak > 10_000 { break }
  }
  return streak
}

private func monthlyLongestStreak(
  _ datesAsc: [LorvexDate], targetCount: Int64
) -> Int64 {
  guard !datesAsc.isEmpty else { return 0 }
  var monthCounts: [MonthKey: Int64] = [:]
  for d in datesAsc {
    monthCounts[MonthKey(year: d.ymd.year, month: d.ymd.month), default: 0] += 1
  }
  let target = max(targetCount, 1)
  var longest: Int64 = 0
  var current: Int64 = 0
  var prevKey: MonthKey? = nil
  let orderedKeys = monthCounts.keys.sorted { (lhs, rhs) in
    if lhs.year != rhs.year { return lhs.year < rhs.year }
    return lhs.month < rhs.month
  }
  for key in orderedKeys {
    let count = monthCounts[key]!
    let isConsecutive: Bool
    if let prev = prevKey {
      isConsecutive = nextMonth(prev) == key
    } else {
      isConsecutive = false
    }
    if count >= target {
      current = isConsecutive ? current + 1 : 1
      longest = max(longest, current)
    } else {
      current = 0
    }
    prevKey = key
  }
  return longest
}

private struct MonthKey: Hashable {
  let year: Int
  let month: Int
}

private func prevMonth(_ k: MonthKey) -> MonthKey {
  if k.month == 1 { return MonthKey(year: k.year - 1, month: 12) }
  return MonthKey(year: k.year, month: k.month - 1)
}

private func nextMonth(_ k: MonthKey) -> MonthKey {
  if k.month == 12 { return MonthKey(year: k.year + 1, month: 1) }
  return MonthKey(year: k.year, month: k.month + 1)
}

// MARK: - ISO week helpers

private struct ISOWeekKey: Hashable {
  let year: Int
  let week: Int
}

private func gregorianCalendarUTC() -> Foundation.Calendar {
  var cal = Foundation.Calendar(identifier: .iso8601)
  cal.timeZone = TimeZone(identifier: "UTC")!
  cal.locale = Locale(identifier: "en_US_POSIX")
  cal.firstWeekday = 2  // Monday
  cal.minimumDaysInFirstWeek = 4  // ISO 8601
  return cal
}

private func dateFromLorvex(_ d: LorvexDate) -> Date {
  let cal = gregorianCalendarUTC()
  var comps = DateComponents()
  comps.year = d.ymd.year
  comps.month = d.ymd.month
  comps.day = d.ymd.day
  return cal.date(from: comps) ?? Date(timeIntervalSince1970: 0)
}

private func lorvexFromDate(_ date: Date) -> LorvexDate {
  let cal = gregorianCalendarUTC()
  let comps = cal.dateComponents([.year, .month, .day], from: date)
  let ymd = IsoDate.YMD(
    year: comps.year ?? 1970,
    month: comps.month ?? 1,
    day: comps.day ?? 1)
  return LorvexDate(ymd: ymd)
}

private func daysBetween(from: LorvexDate, to: LorvexDate) -> Int {
  let cal = gregorianCalendarUTC()
  let a = dateFromLorvex(from)
  let b = dateFromLorvex(to)
  let comps = cal.dateComponents([.day], from: a, to: b)
  return comps.day ?? 0
}

private func addDays(_ d: LorvexDate, _ delta: Int) -> LorvexDate {
  let cal = gregorianCalendarUTC()
  let date =
    cal.date(byAdding: .day, value: delta, to: dateFromLorvex(d))
    ?? dateFromLorvex(d)
  return lorvexFromDate(date)
}

private func isoWeekKey(_ d: LorvexDate) -> ISOWeekKey {
  let cal = gregorianCalendarUTC()
  let date = dateFromLorvex(d)
  let year = cal.component(.yearForWeekOfYear, from: date)
  let week = cal.component(.weekOfYear, from: date)
  return ISOWeekKey(year: year, week: week)
}

private func isoWeekStart(year: Int, week: Int) -> LorvexDate {
  let cal = gregorianCalendarUTC()
  var comps = DateComponents()
  comps.yearForWeekOfYear = year
  comps.weekOfYear = week
  comps.weekday = 2  // Monday (Foundation: Sunday = 1)
  if let date = cal.date(from: comps) {
    return lorvexFromDate(date)
  }
  return LorvexDate(ymd: IsoDate.YMD(year: year, month: 1, day: 1))
}
