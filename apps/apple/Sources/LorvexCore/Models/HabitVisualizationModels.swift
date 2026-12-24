import Foundation

/// Pure, deterministic computation for the habit completion heatmap.
///
/// All time inputs are explicit parameters so results are reproducible and
/// testable; callers decide the reference end date and calendar.
public enum HabitHeatmapModel {
  public enum Intensity: Equatable, Hashable, Sendable {
    case absent
    case none
    case partial
    case met
    /// A day with no check-in that the user set the habit aside for: neither
    /// done nor missed.
    case skipped
  }

  public struct Cell: Equatable, Identifiable, Sendable {
    public var date: String
    public var intensity: Intensity
    public var value: Int
    public var slot: Int
    /// Graded fill step for the heatmap ramp: 0 = no activity, 4 = met, 1…3 =
    /// partial days bucketed by completion ratio. Finer than ``intensity`` (which
    /// stays a coarse none/partial/met classification); a graded surface reads
    /// this while a two-tone one can still read ``intensity``.
    public var level: Int

    public var id: Int { slot }

    public init(date: String, intensity: Intensity, value: Int, slot: Int, level: Int = 0) {
      self.date = date
      self.intensity = intensity
      self.value = value
      self.slot = slot
      self.level = level
    }
  }

  public struct Grid: Equatable, Sendable {
    public var columns: [[Cell]]
    public var monthLabels: [String?]

    public static let empty = Grid(columns: [], monthLabels: [])

    public init(columns: [[Cell]], monthLabels: [String?]) {
      self.columns = columns
      self.monthLabels = monthLabels
    }
  }

  /// The heatmap's `weeks` columns, oldest first, ending with the week of
  /// `endDate`. `calendar` lays out the weeks (its first weekday starts a
  /// column) and writes the day keys the completions are matched on. A
  /// column's month label is set where a month of `locale`'s own calendar
  /// begins, on or before `endDate`, and names that month the way `locale`
  /// abbreviates it: Gregorian months in most regions, Hijri months where the
  /// locale's calendar is Islamic, as every other date in the app is shown.
  /// A day in `skips` (`YYYY-MM-DD`) with no check-in is a skipped cell; a
  /// check-in on the day outranks the skip.
  public static func makeGrid(
    completions: [HabitCompletionEntry],
    targetCount: Int,
    weeks: Int,
    endDate: Date,
    calendar: Calendar,
    skips: Set<String> = [],
    locale: Locale = LorvexClockFormat.displayLocale
  ) -> Grid {
    guard weeks > 0 else { return .empty }
    let target = max(1, targetCount)

    var valueByDate: [String: Int] = [:]
    for entry in completions {
      valueByDate[entry.completedDate, default: 0] += entry.value
    }

    let formatter = dayKeyFormatter(calendar: calendar)
    let endDay = calendar.startOfDay(for: endDate)
    guard
      let endWeekStart = calendar.dateInterval(of: .weekOfYear, for: endDay)?.start,
      let gridStart = calendar.date(byAdding: .weekOfYear, value: -(weeks - 1), to: endWeekStart)
    else {
      return .empty
    }

    var columns: [[Cell]] = []
    var monthLabels: [String?] = []
    let monthCalendar = LorvexDateFormatters.displayCalendar(timeZone: calendar.timeZone, locale: locale)

    for week in 0..<weeks {
      guard let weekStart = calendar.date(byAdding: .weekOfYear, value: week, to: gridStart) else {
        continue
      }
      var column: [Cell] = []
      var label: String?
      for dayOffset in 0..<7 {
        let slot = week * 7 + dayOffset
        guard let day = calendar.date(byAdding: .day, value: dayOffset, to: weekStart) else {
          column.append(Cell(date: "", intensity: .absent, value: 0, slot: slot))
          continue
        }
        if day > endDay {
          column.append(Cell(date: "", intensity: .absent, value: 0, slot: slot))
          continue
        }
        let key = formatter.string(from: day)
        let value = valueByDate[key] ?? 0
        let intensity: Intensity
        if value >= target {
          intensity = .met
        } else if value > 0 {
          intensity = .partial
        } else if skips.contains(key) {
          intensity = .skipped
        } else {
          intensity = .none
        }
        column.append(
          Cell(
            date: key, intensity: intensity, value: value, slot: slot,
            level: level(value: value, target: target)))

        if monthCalendar.component(.day, from: day) == 1 {
          label = LorvexDateFormatters.string(
            day, template: "MMM", timeZone: calendar.timeZone, locale: locale)
        }
      }
      columns.append(column)
      monthLabels.append(label)
    }

    return Grid(columns: columns, monthLabels: monthLabels)
  }

  /// Graded fill step for a day's summed completions against the habit's target,
  /// giving the heatmap a GitHub-style five-shade scale rather than a coarse
  /// met/partial split: 0 = no activity, 4 = met (target reached or exceeded),
  /// and 1…3 = partial days bucketed by the completion ratio (`< 1/3`, `< 2/3`,
  /// else). A binary habit (target 1) therefore only ever renders 0 or 4 — a day
  /// is done or not — while an accumulative habit fills the intermediate steps.
  public static func level(value: Int, target: Int) -> Int {
    guard value > 0 else { return 0 }
    let clampedTarget = max(1, target)
    guard value < clampedTarget else { return 4 }
    let ratio = Double(value) / Double(clampedTarget)
    switch ratio {
    case ..<(1.0 / 3.0): return 1
    case ..<(2.0 / 3.0): return 2
    default: return 3
    }
  }

  /// The heatmap's row labels: the very short weekday symbols in `locale`'s
  /// language ("S", "M", … or "日", "一", …), rotated so the first row is
  /// `calendar.firstWeekday`. The grid's calendar carries no locale of its own —
  /// it fixes only the week layout and the date keys — so the language comes
  /// from `locale` while the row order stays the grid's.
  public static func weekdayInitials(calendar: Calendar, locale: Locale = .current) -> [String] {
    var localized = calendar
    localized.locale = locale
    let symbols = localized.veryShortWeekdaySymbols
    let first = calendar.firstWeekday - 1
    guard symbols.count == 7, first >= 0, first < 7 else { return symbols }
    return Array(symbols[first...] + symbols[..<first])
  }

  private static func dayKeyFormatter(calendar: Calendar) -> DateFormatter {
    let formatter = DateFormatter()
    formatter.calendar = Calendar(identifier: .gregorian)
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.timeZone = calendar.timeZone
    formatter.dateFormat = "yyyy-MM-dd"
    return formatter
  }

  /// Where a heatmap draws its month labels, from each week column's label
  /// width (zero where no month begins) and the x its column starts at (nil
  /// for a column the layout does not show), oldest first.
  ///
  /// A label starts at its column and runs over the weeks after it, but never
  /// past `trailingEdge`, the newest column's end: a month that began in the
  /// last weeks shifts back to end there. Walking from the newest month, a
  /// label that would then come within `gap` of the next newer label shown,
  /// or start before `leadingEdge`, is left out (nil), so the most recent
  /// months keep their names and no two names overlap, however long a
  /// language's month names run.
  public static func monthLabelPositions(
    starts: [CGFloat?], widths: [CGFloat], leadingEdge: CGFloat, trailingEdge: CGFloat,
    gap: CGFloat
  ) -> [CGFloat?] {
    var positions = [CGFloat?](repeating: nil, count: min(starts.count, widths.count))
    var nextShownStart = CGFloat.infinity
    for index in positions.indices.reversed() {
      guard let start = starts[index], widths[index] > 0 else { continue }
      let x = min(start, trailingEdge - widths[index])
      guard x >= leadingEdge, x + widths[index] + gap <= nextShownStart else { continue }
      positions[index] = x
      nextShownStart = x
    }
    return positions
  }
}

public enum HabitRhythmStrip {
  public enum Granularity: Equatable, Sendable { case day, week, month }

  public static func granularity(forFrequencyType frequencyType: String) -> Granularity {
    switch frequencyType {
    case "monthly": return .month
    case "weekly", "times_per_week": return .week
    default: return .day
    }
  }

  public struct Cell: Equatable, Sendable {
    /// A week counts met days against its adjusted quota. Other periods are binary.
    public let progress: HabitPeriodProgress.Value
    public var filled: Bool { progress.isComplete }
    public var isPartial: Bool { !filled && progress.completed > 0 }
    public let isCurrent: Bool
    /// Whether the cell is a day the user set the habit aside for. Only a
    /// daily strip's cells are single days, so only they can be skipped.
    public let isSkipped: Bool

    public init(filled: Bool, isCurrent: Bool, isSkipped: Bool = false) {
      self.init(progress: .init(completed: filled ? 1 : 0, required: 1), isCurrent: isCurrent, isSkipped: isSkipped)
    }

    fileprivate init(progress: HabitPeriodProgress.Value, isCurrent: Bool, isSkipped: Bool = false) {
      self.progress = progress
      self.isCurrent = isCurrent
      self.isSkipped = isSkipped
    }
  }

  /// The strip's cells, oldest first: the last 7 days, 8 weeks, or 6 months,
  /// each filled when its met days reach the habit's per-period target.
  /// Periods are Gregorian days, ISO weeks, and months in `timeZone`, the
  /// calendar the completion keys are written in. A day of a daily strip that
  /// is in `skips` (`YYYY-MM-DD`) and not filled is a skipped cell.
  public static func cells(
    completions: Set<String>,
    dailyCounts: [String: Int] = [:],
    skips: Set<String> = [],
    habit: LorvexHabit,
    today: Date,
    timeZone: TimeZone = .current
  ) -> [Cell] {
    let calendar = habitCalendar(timeZone)
    let granularity = granularity(forFrequencyType: habit.frequencyType)
    let count = periodCount(granularity)
    return (0..<count).map { index in
      let periodsAgo = count - 1 - index
      let current = periodsAgo == 0
      switch granularity {
      case .day:
        guard let day = calendar.date(byAdding: .day, value: -periodsAgo, to: today) else {
          return Cell(filled: false, isCurrent: current)
        }
        let key = ymd(day, calendar)
        let required = max(1, habit.targetCount)
        let value = dailyCounts[key] ?? (completions.contains(key) ? required : 0)
        return Cell(
          progress: .init(completed: value, required: required), isCurrent: current,
          isSkipped: value == 0 && skips.contains(key))
      case .week:
        guard let monday = weekStart(periodsAgo, today: today, calendar: calendar) else {
          return Cell(filled: false, isCurrent: current)
        }
        // Walk just this week's seven civil dates. DateInterval.contains
        // includes its end, so it also counts the following Monday at midnight.
        let scheduled = habit.frequencyType == "weekly"
        let weekdays = habit.weekdays ?? []
        var met = 0
        var excused = 0
        for offset in 0..<7 {
          if scheduled && !weekdays.isEmpty && !weekdays.contains(offset) { continue }
          guard let day = calendar.date(byAdding: .day, value: offset, to: monday) else { continue }
          let key = ymd(day, calendar)
          if completions.contains(key) {
            met += 1
          } else if scheduled && skips.contains(key) {
            excused += 1
          }
        }
        let required = requiredMetDaysPerPeriod(habit: habit, excused: excused)
        return Cell(progress: .init(completed: met, required: required), isCurrent: current)
      case .month:
        guard let month = calendar.date(byAdding: .month, value: -periodsAgo, to: today) else {
          return Cell(filled: false, isCurrent: current)
        }
        // Day keys are canonical YYYY-MM-DD and already meet the daily target.
        let prefix = ymd(month, calendar).dropLast(2)
        return Cell(filled: completions.contains { $0.hasPrefix(prefix) }, isCurrent: current)
      }
    }
  }

  /// Narrow weekday names ("M", "T", "W") under a daily habit's seven cells,
  /// oldest first, ending on the day `today` falls on in `timeZone`, so the
  /// strip reads as this week rather than seven anonymous marks. Empty for a
  /// weekly or monthly strip.
  public static func dayLabels(
    habit: LorvexHabit, today: Date, timeZone: TimeZone = .current, spoken: Bool = false
  ) -> [String] {
    guard granularity(forFrequencyType: habit.frequencyType) == .day else { return [] }
    let calendar = habitCalendar(timeZone)
    var style = spoken ? Date.FormatStyle().weekday(.wide).month(.wide).day() : Date.FormatStyle().weekday(.narrow)
    style.timeZone = timeZone
    return (0..<7).reversed().compactMap { daysAgo in
      calendar.date(byAdding: .day, value: -daysAgo, to: today)?.formatted(style)
    }
  }

  private static func periodCount(_ granularity: Granularity) -> Int {
    switch granularity {
    case .day: 7
    case .week: 8
    case .month: 6
    }
  }

  public struct Column: Equatable, Sendable {
    public let date: Date
    public let top: String
    public let bottom: String
  }

  /// Column headings share the product-day anchor used by both history grids.
  public static func columns(habit: LorvexHabit, today: Date, abbreviatedWeekdays: Bool = true) -> [Column] {
    let dates = HabitRhythmStrip.periodStarts(habit: habit, today: today, timeZone: .gmt)
    let period = HabitRhythmStrip.granularity(forFrequencyType: habit.frequencyType)
    var top = Date.FormatStyle()
    var bottom = Date.FormatStyle()
    switch period {
    case .day:
      top = top.weekday(abbreviatedWeekdays ? .abbreviated : .narrow)
      bottom = bottom.day()
    case .week:
      top = top.month(.abbreviated)
      bottom = bottom.day()
    case .month:
      top = top.year()
      bottom = bottom.month(.abbreviated)
    }
    top.timeZone = .gmt
    bottom.timeZone = .gmt
    top.calendar = Calendar(identifier: .gregorian)
    bottom.calendar = top.calendar
    return dates.map { Column(date: $0, top: $0.formatted(top), bottom: $0.formatted(bottom)) }
  }

  /// Column dates for the same periods as the activity marks. A week
  /// always begins on Monday, even if the device calendar starts on Sunday.
  public static func periodStarts(
    habit: LorvexHabit, today: Date, timeZone: TimeZone = .current
  ) -> [Date] {
    let calendar = habitCalendar(timeZone)
    let granularity = granularity(forFrequencyType: habit.frequencyType)
    return (0..<periodCount(granularity)).reversed().compactMap { ago in
      switch granularity {
      case .day: calendar.date(byAdding: .day, value: -ago, to: calendar.startOfDay(for: today))
      case .week: weekStart(ago, today: today, calendar: calendar)
      case .month:
        calendar.dateInterval(of: .month, for: today).flatMap {
          calendar.date(byAdding: .month, value: -ago, to: $0.start)
        }
      }
    }
  }

  /// Full period names for tooltips and VoiceOver, one per cell. The dates
  /// follow the same product time zone and ISO boundaries as the check-ins.
  public static func periodLabels(
    habit: LorvexHabit, today: Date, timeZone: TimeZone = .current
  ) -> [String] {
    let granularity = granularity(forFrequencyType: habit.frequencyType)
    if granularity == .day {
      return dayLabels(habit: habit, today: today, timeZone: timeZone, spoken: true)
    }
    let calendar = habitCalendar(timeZone)
    var month = Date.FormatStyle().month(.wide).year()
    month.timeZone = timeZone
    var week = Date.IntervalFormatStyle.interval.month(.abbreviated).day().year()
    week.timeZone = timeZone
    return periodStarts(habit: habit, today: today, timeZone: timeZone).map { start in
      if granularity == .month { return start.formatted(month) }
      guard let sunday = calendar.date(byAdding: .day, value: 6, to: start) else { return "" }
      return week.format(start..<sunday)
    }
  }

  private static func weekStart(_ weeksAgo: Int, today: Date, calendar: Calendar) -> Date? {
    var iso = calendar
    iso.firstWeekday = 2
    iso.minimumDaysInFirstWeek = 4
    guard let anchor = iso.date(byAdding: .weekOfYear, value: -weeksAgo, to: today) else { return nil }
    return iso.dateInterval(of: .weekOfYear, for: anchor)?.start
  }

  private static func ymd(_ date: Date, _ calendar: Calendar) -> String {
    let comps = calendar.dateComponents([.year, .month, .day], from: date)
    return String(format: "%04d-%02d-%02d", comps.year ?? 0, comps.month ?? 0, comps.day ?? 0)
  }
}

public enum HabitPeriodProgress {
  public struct Value: Equatable, Sendable {
    public let completed: Int
    public let required: Int
    public var isComplete: Bool { completed >= max(required, 1) }

    public init(completed: Int, required: Int) {
      self.completed = completed
      self.required = required
    }
  }

  /// The period ``current(habit:)`` counts over: the day for a habit with a per-day target above one, whatever its
  /// cadence, otherwise the cadence's own day, week, or month.
  public static func period(for habit: LorvexHabit) -> HabitRhythmStrip.Granularity {
    if max(habit.targetCount, 1) > 1 { return .day }
    return HabitRhythmStrip.granularity(forFrequencyType: habit.frequencyType)
  }

  /// Whether today was set aside for `habit` and the dial for its period has
  /// nothing to count: the period is the day, and a skipped day holds no
  /// check-in (a check-in lifts the skip). A week's or a month's dial keeps its
  /// count, since the days around today still add to it.
  public static func isSetAside(_ habit: LorvexHabit) -> Bool {
    habit.isSkipped && period(for: habit) == .day
  }

  /// The met days of the period the habit was loaded for, against its target,
  /// read from the habit alone: the core projects `completionsToday`,
  /// `periodMetDays`, and `periodExcusedDays` in the same read, for the same
  /// day, so the count never lags or leads the day's check-ins the way a count
  /// built from separately loaded history can. Weeks are ISO weeks and months
  /// Gregorian months.
  ///
  /// Each skipped day the week's schedule made due lowers a weekly habit's
  /// requirement by one, to a floor of one, the way the streak math excuses it.
  /// No other cadence's count changes: a times-per-week or monthly quota belongs
  /// to its period, and a skip only sets the habit aside for the day.
  public static func current(habit: LorvexHabit) -> Value {
    let target = max(habit.targetCount, 1)
    switch period(for: habit) {
    case .day:
      return Value(completed: max(habit.completionsToday, 0), required: target)
    case .week:
      return Value(
        completed: max(habit.periodMetDays, 0),
        required: requiredMetDaysPerPeriod(habit: habit, excused: habit.periodExcusedDays))
    case .month:
      return Value(completed: max(habit.periodMetDays, 0), required: target)
    }
  }
}

/// The number of independently met dates that completes one displayed cadence
/// period. `recentCompletions` already contains only dates whose per-day
/// `target_count` was reached, so that target must not be multiplied again.
private func requiredMetDaysPerPeriod(habit: LorvexHabit, excused: Int) -> Int {
  switch habit.frequencyType {
  case "weekly":
    let weekdays = Set(habit.weekdays ?? [])
    return max((weekdays.isEmpty ? 7 : weekdays.count) - excused, 1)
  case "times_per_week":
    return max(habit.perPeriodTarget ?? 1, 1)
  default:
    return 1
  }
}

/// The Gregorian calendar in `timeZone`, the calendar habit completion keys
/// (`YYYY-MM-DD`) are written in, whatever calendar the user's region uses.
private func habitCalendar(_ timeZone: TimeZone) -> Calendar {
  var calendar = Calendar(identifier: .gregorian)
  calendar.timeZone = timeZone
  return calendar
}
