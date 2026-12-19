import Foundation

/// One day of an agenda of the days ahead — the menu bar panel's Next 7 Days,
/// the day review's look at tomorrow: the day's events and its open scheduled
/// tasks, each in reading order.
public struct LorvexAgendaDay: Identifiable, Equatable, Sendable {
  /// The logical day as `yyyy-MM-dd`.
  public let key: String
  /// All-day events and the days that longer events fill first, then by
  /// start on the day, then by title. An event that began on an earlier day
  /// starts the day at midnight (``CalendarTimelineEvent/clockSpan(on:)``).
  public var events: [CalendarTimelineEvent]
  /// Tasks with a time first, by start, then the rest in the canonical order
  /// they arrived in.
  public var tasks: [LorvexTask]

  public var id: String { key }

  public init(key: String, events: [CalendarTimelineEvent], tasks: [LorvexTask]) {
    self.key = key
    self.events = events
    self.tasks = tasks
  }

  public func groupingDuplicates(_ grouping: CalendarDuplicateGrouping) -> Self {
    Self(key: key, events: grouping.events(events), tasks: tasks)
  }

  /// The same all-day and timed rows that Today will show, followed by the
  /// tasks that still have no time slot. A future agenda has no clock marker.
  public var reviewItems: [LorvexTodayTimelineItem] {
    let times = tasks.times(on: key)
    let scheduled = LorvexTodayTimeline.build(
      day: key, events: events, tasks: tasks, times: times, nowMinutes: nil)
    let untimed = tasks.filter { times[$0.id] == nil }.map { task in
      LorvexTodayTimelineItem(id: "task:\(task.id)", kind: .task(task))
    }
    return scheduled + untimed
  }

  /// The `dayCount` days after `todayKey` that have something on them, in
  /// order.
  ///
  /// An event belongs to every day its `[startDate, endDate]` span covers,
  /// except the end day of a timed event that ends exactly at midnight, which
  /// occupies no time there. A task belongs to the day the calendar draws it
  /// on (``CalendarGridModel/scheduledTaskDayKey(_:)``) while it is still
  /// actionable. Days with nothing on them are left out, so an empty result
  /// means the week ahead is free.
  public static func build(
    todayKey: String, events: [CalendarTimelineEvent], tasks: [LorvexTask], dayCount: Int = 7
  ) -> [LorvexAgendaDay] {
    guard dayCount > 0 else { return [] }
    let tasksByDay = Dictionary(
      grouping: tasks.filter { $0.status.isActionable },
      by: CalendarGridModel.scheduledTaskDayKey)
    return (1...dayCount).compactMap { offset in
      guard let key = LorvexDateFormatters.ymdUTCAddingDays(todayKey, days: offset) else { return nil }
      let clock = CalendarAgendaClock(day: key, events: events)
      let dayEvents = events.filter { $0.occurs(on: key) }.sorted { eventOrder($0, $1, on: key, clock: clock) }
      let scheduled = tasksByDay[key] ?? []
      let times = scheduled.times(on: key)
      // Swift's stable sort keeps untimed tasks and equal starts in the source order.
      let dayTasks = scheduled.sorted {
        (times[$0.id]?.lowerBound ?? Int.max) < (times[$1.id]?.lowerBound ?? Int.max)
      }
      guard !dayEvents.isEmpty || !dayTasks.isEmpty else { return nil }
      return LorvexAgendaDay(key: key, events: dayEvents, tasks: dayTasks)
    }
  }

  private static func eventOrder(
    _ lhs: CalendarTimelineEvent, _ rhs: CalendarTimelineEvent, on day: String, clock: CalendarAgendaClock
  ) -> Bool {
    switch (lhs.clockSpan(on: day)?.start, rhs.clockSpan(on: day)?.start) {
    case (let left?, let right?):
      let a = clock.position(event: lhs, minute: left)
      let b = clock.position(event: rhs, minute: right)
      return a != b ? a < b : lhs.title.localizedStandardCompare(rhs.title) == .orderedAscending
    case (nil, _?): return true
    case (_?, nil): return false
    default: return lhs.title.localizedStandardCompare(rhs.title) == .orderedAscending
    }
  }
}

extension LorvexAgendaDay {
  /// The day after `todayKey` as `core` holds it: its events and its open
  /// scheduled tasks, read for that one day. A day with nothing on it comes
  /// back empty rather than nil, so a caller can say the day is free.
  public static func loadDay(after todayKey: String, from core: any LorvexCoreServicing)
    async throws -> LorvexAgendaDay
  {
    guard let key = LorvexDateFormatters.ymdUTCAddingDays(todayKey, days: 1) else {
      return LorvexAgendaDay(key: todayKey, events: [], tasks: [])
    }
    async let timeline = core.loadCalendarTimeline(from: key, to: key)
    async let tasks = core.loadAgendaTasks(on: key)
    let built = build(todayKey: todayKey, events: try await timeline.events, tasks: try await tasks, dayCount: 1)
    return built.first ?? LorvexAgendaDay(key: key, events: [], tasks: [])
  }

  /// The seven days after `todayKey` as `core` holds them, leaving out the
  /// days with nothing on them; an empty result means the week ahead is free.
  public static func loadWeek(after todayKey: String, from core: any LorvexCoreServicing)
    async throws -> [LorvexAgendaDay]
  {
    guard let first = LorvexDateFormatters.ymdUTCAddingDays(todayKey, days: 1),
      let last = LorvexDateFormatters.ymdUTCAddingDays(todayKey, days: 7)
    else { return [] }
    async let timeline = core.loadCalendarTimeline(from: first, to: last)
    async let tasks = core.loadAgendaTasks(from: first, to: last)
    return build(todayKey: todayKey, events: try await timeline.events, tasks: try await tasks)
  }
}
