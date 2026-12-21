import Foundation

/// One entry a month-grid day cell can show: a calendar event, a task planned
/// or due on the day without a time, or a task at its time on the day, in the
/// day's display order (see ``CalendarMonthGridDay/entries``).
public enum CalendarMonthGridEntry: Identifiable, Equatable, Sendable {
  case event(CalendarTimelineEvent)
  case task(LorvexTask)
  /// A task and its time on the day in minutes since midnight.
  case timedTask(LorvexTask, time: Range<Int>)

  public var id: String {
    switch self {
    case .event(let event): "event#\(event.id)"
    case .task(let task): "task#\(task.id)"
    case .timedTask(let task, _): "timed#\(task.id)"
    }
  }
}

/// One day cell's content in the month grid: every event and every planned,
/// due, or timed task that falls on this date, plus whether the date belongs
/// to the anchor month (leading/trailing days from adjacent months render
/// dimmed but still show their own content).
public struct CalendarMonthGridDay: Identifiable, Equatable, Sendable {
  public let date: Date
  /// `yyyy-MM-dd` key matching `CalendarTimelineEvent.startDate`.
  public let dayKey: String
  public let isCurrentMonth: Bool
  /// The day's events in the order a reader scans a day, full-day context
  /// before the clock-ordered agenda: the events that fill the day first (all
  /// day, or a day in between of a longer timed event), by title, then the
  /// rest by the minute each takes its place at on the day
  /// (``CalendarTimelineEvent/monthCellMinute(on:)``). Unbounded; callers cap
  /// the visible count with ``CalendarMonthGridModel/chips(for:maxVisible:)``.
  public let events: [CalendarTimelineEvent]
  /// Tasks planned or due on the day without a time on it.
  public let scheduledTasks: [LorvexTask]
  /// Tasks with a time on this day, in start order.
  public let timedTasks: [LorvexTask]
  public var id: String { dayKey }

  public init(
    date: Date,
    dayKey: String,
    isCurrentMonth: Bool,
    events: [CalendarTimelineEvent],
    scheduledTasks: [LorvexTask],
    timedTasks: [LorvexTask] = []
  ) {
    self.date = date
    self.dayKey = dayKey
    self.isCurrentMonth = isCurrentMonth
    self.events = events
    self.scheduledTasks = scheduledTasks
    self.timedTasks = timedTasks
  }

  /// The day's entries in reading order: the events that fill the day (all
  /// day, or a day in between of a longer timed event), then the tasks planned
  /// or due on the day without a time, then timed events and timed tasks
  /// together by the minute each takes its place at on the day (title on a
  /// tie). A timed event takes its place at its start on the day it starts and
  /// at midnight on a later day it ends, so an overnight flight leads the
  /// morning it lands on. The untimed tasks sit with the all-day events, as
  /// they do in the week grid's all-day strip, so a busy day's meetings never
  /// push the day's tasks into its "+N" overflow.
  public var entries: [CalendarMonthGridEntry] {
    let fillsDay = events.filter { $0.monthCellMinute(on: dayKey) == nil }.map(CalendarMonthGridEntry.event)
    let timed: [(minute: Int, title: String, entry: CalendarMonthGridEntry)] =
      events.compactMap { event in
        event.monthCellMinute(on: dayKey).map { ($0, event.title, CalendarMonthGridEntry.event(event)) }
      }
      + timedTasks.compactMap { task in
        task.plannedTime.map { time in
          (time.lowerBound, task.title, CalendarMonthGridEntry.timedTask(task, time: time))
        }
      }
    let ordered = timed.sorted { lhs, rhs in
      if lhs.minute != rhs.minute { return lhs.minute < rhs.minute }
      return lhs.title.localizedStandardCompare(rhs.title) == .orderedAscending
    }
    return fillsDay + scheduledTasks.map(CalendarMonthGridEntry.task) + ordered.map(\.entry)
  }
}

extension CalendarTimelineEvent {
  /// The minute this event takes its place at on `day`'s clock, which orders a
  /// month cell's timed entries: its start on the day it starts, and midnight
  /// on a later day it ends, where it runs from the start of the day. Nil when
  /// the event fills the day, all day or on a day in between of a longer timed
  /// event, so it reads with the all-day entries. An unreadable start sorts
  /// before every time.
  func monthCellMinute(on day: String) -> Int? {
    if allDay { return nil }
    switch dayPart(on: day) {
    case .whole, .firstDay: return CalendarGridModel.parseMinutes(startTime) ?? -1
    case .middleDay: return nil
    case .lastDay: return 0
    }
  }
}

/// Pure month-grid layout assembly: takes a month anchor plus the events and
/// scheduled tasks visible in its grid range and produces the weeks × 7 day
/// cells a month view renders. Free of SwiftUI so it stays cheap, testable,
/// and shared the way ``CalendarGridModel`` is shared between the macOS week
/// grid and the iPhone day/3-day view.
///
/// Layout rules:
/// - The grid always starts on the first day of the week (per
///   `calendar.firstWeekday`) containing the 1st of the month, and spans
///   whole weeks through the month's last day — 4 to 6 rows depending on how
///   the month's length and first weekday align, or at least a caller's
///   minimum. Leading/trailing days from the adjacent months fill the
///   remaining cells (`isCurrentMonth == false`).
/// - An event occupies every day cell its `[startDate, endDate]` span
///   intersects within the grid range, regardless of `allDay` — unlike the
///   week/day timeline, the month grid has no intra-day axis to clip a timed
///   event to, so it is one entry on each day it touches, placed by the time
///   it takes on that day (``CalendarMonthGridDay/entries``).
/// - A task with a time renders as a timed chip on its planned day, the way the
///   week grid draws it; a task without one renders as a plain chip on its
///   planned day (falling back to its due day). A cancelled task is not drawn,
///   and a task passed twice is drawn once.
public enum CalendarMonthGridModel {
  /// The first moment (start of day) of the month containing `date`.
  public static func startOfMonth(containing date: Date, calendar: Calendar) -> Date {
    let components = calendar.dateComponents([.year, .month], from: date)
    return calendar.date(from: components) ?? calendar.startOfDay(for: date)
  }

  /// The grid's first visible day and how many days it spans (always a
  /// multiple of 7) to cover the month containing `date` in whole weeks, and
  /// at least `minimumWeeks` weeks: a grid that keeps six rows for every month
  /// (`minimumWeeks: 6`) fills the rows a shorter month leaves with days of
  /// the next month.
  public static func gridRange(
    forMonthContaining date: Date, calendar: Calendar, minimumWeeks: Int = 0
  ) -> (start: Date, dayCount: Int) {
    let monthStart = startOfMonth(containing: date, calendar: calendar)
    let gridStart = CalendarGridModel.startOfWeek(containing: monthStart, calendar: calendar)
    guard let monthDayRange = calendar.range(of: .day, in: .month, for: monthStart) else {
      return (gridStart, max(6, minimumWeeks) * 7)
    }
    let leadingDays = calendar.dateComponents([.day], from: gridStart, to: monthStart).day ?? 0
    let totalDays = leadingDays + monthDayRange.count
    let weeks = Int(ceil(Double(totalDays) / 7.0))
    return (gridStart, max(weeks, minimumWeeks, 1) * 7)
  }

  /// Builds the full weeks × 7 day-cell grid for the month containing
  /// `monthAnchor`, at least `minimumWeeks` weeks long (see
  /// ``gridRange(forMonthContaining:calendar:minimumWeeks:)``). `dayKeyFor`
  /// formats a Date to the `yyyy-MM-dd` key used by event
  /// `startDate`/`endDate`. Task storage days use the shared planned-first UTC
  /// key from ``CalendarGridModel/scheduledTaskDayKey(_:)``.
  public static func buildDays(
    monthAnchor: Date,
    calendar: Calendar,
    events: [CalendarTimelineEvent],
    tasks: [LorvexTask],
    minimumWeeks: Int = 0,
    dayKeyFor: (Date) -> String
  ) -> [CalendarMonthGridDay] {
    let monthStart = startOfMonth(containing: monthAnchor, calendar: calendar)
    let (gridStart, dayCount) = gridRange(
      forMonthContaining: monthAnchor, calendar: calendar, minimumWeeks: minimumWeeks)
    return buildGrid(
      from: gridStart, dayCount: dayCount, monthStart: monthStart, calendar: calendar,
      events: events, tasks: tasks, dayKeyFor: dayKeyFor)
  }

  /// A folded month shows a single week. All seven days are peers, even
  /// across a month boundary. Share the grid's event and task attribution.
  public static func buildWeek(
    containing day: Date, calendar: Calendar, events: [CalendarTimelineEvent],
    tasks: [LorvexTask], dayKeyFor: (Date) -> String
  ) -> [CalendarMonthGridDay] {
    buildGrid(
      from: CalendarGridModel.startOfWeek(containing: day, calendar: calendar),
      dayCount: 7, monthStart: nil, calendar: calendar,
      events: events, tasks: tasks, dayKeyFor: dayKeyFor)
  }

  private static func buildGrid(
    from gridStart: Date, dayCount: Int, monthStart: Date?, calendar: Calendar,
    events: [CalendarTimelineEvent], tasks: [LorvexTask], dayKeyFor: (Date) -> String
  ) -> [CalendarMonthGridDay] {
    let dayDates: [Date] = (0..<dayCount).compactMap {
      calendar.date(byAdding: .day, value: $0, to: gridStart)
    }
    let dayKeys = dayDates.map(dayKeyFor)
    let keySet = Set(dayKeys)

    var eventsByKey: [String: [CalendarTimelineEvent]] = [:]
    for event in events {
      for key in dayKeys where event.occurs(on: key) {
        eventsByKey[key, default: []].append(event)
      }
    }

    var timedByKey: [String: [LorvexTask]] = [:]
    var tasksByKey: [String: [LorvexTask]] = [:]
    var seenTaskIDs = Set<LorvexTask.ID>()
    for task in tasks where task.status != .cancelled && seenTaskIDs.insert(task.id).inserted {
      if let plannedDate = task.plannedDate, task.plannedTime != nil {
        let key = LorvexDateFormatters.ymdUTC.string(from: plannedDate)
        if keySet.contains(key) { timedByKey[key, default: []].append(task) }
        continue
      }
      guard let key = CalendarGridModel.scheduledTaskDayKey(task), keySet.contains(key) else { continue }
      tasksByKey[key, default: []].append(task)
    }

    return zip(dayDates, dayKeys).map { date, key in
      let dayEvents = (eventsByKey[key] ?? []).sorted(by: orderedBefore(on: key))
      let dayTimed = (timedByKey[key] ?? []).sorted {
        ($0.plannedTime?.lowerBound ?? 0) < ($1.plannedTime?.lowerBound ?? 0)
      }
      return CalendarMonthGridDay(
        date: date,
        dayKey: key,
        isCurrentMonth: monthStart.map { calendar.isDate(date, equalTo: $0, toGranularity: .month) } ?? true,
        events: dayEvents,
        scheduledTasks: tasksByKey[key] ?? [],
        timedTasks: dayTimed
      )
    }
  }

  /// Splits a day's events + tasks into the chips a bounded cell can show and
  /// the remainder folded into a "+N" overflow count. When the day overflows,
  /// one visible slot is reserved for the "+N" chip itself, matching the week
  /// grid's all-day-strip overflow convention.
  public static func chips(
    for day: CalendarMonthGridDay, maxVisible: Int
  ) -> (visible: [CalendarMonthGridEntry], overflowCount: Int) {
    chips(for: day.entries, maxVisible: maxVisible)
  }

  public static func chips(
    for all: [CalendarMonthGridEntry], maxVisible: Int
  ) -> (visible: [CalendarMonthGridEntry], overflowCount: Int) {
    guard all.count > maxVisible else { return (all, 0) }
    let cap = max(maxVisible - 1, 0)
    return (Array(all.prefix(cap)), all.count - cap)
  }

  /// The order of `day`'s events: those that fill the day first (by title),
  /// then the rest by the minute each takes its place at on the day (by title
  /// on a tie) — full-day context before the clock-ordered agenda.
  private static func orderedBefore(on day: String) -> (CalendarTimelineEvent, CalendarTimelineEvent) -> Bool {
    { lhs, rhs in
      let lhsMinute = lhs.monthCellMinute(on: day) ?? Int.min
      let rhsMinute = rhs.monthCellMinute(on: day) ?? Int.min
      if lhsMinute != rhsMinute { return lhsMinute < rhsMinute }
      return lhs.title.localizedStandardCompare(rhs.title) == .orderedAscending
    }
  }
}
