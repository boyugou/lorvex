import Foundation
import LorvexCore

/// Today's list read at one clock, for every widget and complication: the lead
/// task, when one leads, and the tasks after it.
///
/// The lead follows ``TodayLead``: a task whose saved time contains the clock,
/// else a started task, else the next saved time today; otherwise no task
/// leads and `rest` is Today's whole list. The rest keep Today's order. A
/// running time is the only thing a glance measures: its ring fills and its
/// minutes count down; every other task is a row in the list.
public struct WidgetTodayGlance: Equatable, Sendable {
  public struct Item: Equatable, Sendable, Identifiable {
    public var task: WidgetSnapshot.TodayTask
    /// Minutes since midnight of the task's saved time today, when it has one.
    public var time: Range<Int>?

    public var id: String { task.id }

    public init(task: WidgetSnapshot.TodayTask, time: Range<Int>?) {
      self.task = task
      self.time = time
    }
  }

  public var lead: Item?
  /// Why `lead` leads; nil exactly when `lead` is.
  public var leadKind: TodayLead.Kind?
  public var rest: [Item]
  public var nowMinutes: Int

  public init(lead: Item?, leadKind: TodayLead.Kind? = nil, rest: [Item], nowMinutes: Int) {
    self.lead = lead
    self.leadKind = lead == nil ? nil : leadKind
    self.rest = rest
    self.nowMinutes = nowMinutes
  }

  /// True while the lead's saved time contains the clock.
  public var isLeadRunning: Bool {
    lead?.time?.contains(nowMinutes) ?? false
  }

  /// The ring's fill: how much of the lead's running time has passed; empty
  /// when its time is not running.
  public var progress: Double {
    guard isLeadRunning, let time = lead?.time, !time.isEmpty else { return 0 }
    return Double(nowMinutes - time.lowerBound) / Double(time.count)
  }

  /// Whole minutes left in the lead's running time, or nil.
  public var minutesLeft: Int? {
    guard isLeadRunning, let time = lead?.time else { return nil }
    return time.upperBound - nowMinutes
  }

  /// Every task still to do: the lead and the ones after it.
  public var remainingCount: Int { (lead == nil ? 0 : 1) + rest.count }

  /// Minutes of work left today: what remains of each saved time not yet
  /// over, and each untimed task's estimate. Nil when no task carries either.
  public var workMinutes: Int? {
    let minutes = ([lead].compactMap { $0 } + rest).compactMap { item -> Int? in
      if let time = item.time {
        return time.upperBound > nowMinutes
          ? time.upperBound - max(time.lowerBound, nowMinutes) : nil
      }
      guard item.task.delegationMarker != .withAssistant,
        let estimate = item.task.estimatedMinutes, estimate > 0
      else { return nil }
      return estimate
    }
    return minutes.isEmpty ? nil : minutes.reduce(0, +)
  }

  public static func build(
    tasks: [WidgetSnapshot.TodayTask], nowMinutes: Int
  ) -> WidgetTodayGlance {
    let items = tasks.filter(\.isActionable).map { Item(task: $0, time: time(of: $0)) }
    guard
      let lead = TodayLead.lead(
        in: items, nowMinutes: nowMinutes, canLead: { $0.task.delegationMarker != .withAssistant },
        time: \.time, isStarted: \.task.isStarted)
    else {
      return WidgetTodayGlance(lead: nil, rest: items, nowMinutes: nowMinutes)
    }
    var rest = items
    let leadItem = rest.remove(at: lead.index)
    return WidgetTodayGlance(
      lead: leadItem, leadKind: lead.kind, rest: rest, nowMinutes: nowMinutes)
  }

  /// The task's saved time as minutes since midnight. A time that ends at
  /// midnight is stored as `24:00`.
  public static func time(of task: WidgetSnapshot.TodayTask) -> Range<Int>? {
    guard let start = lorvexMinutesSinceMidnight(task.scheduledStart),
      let end = lorvexEndMinutesSinceMidnight(task.scheduledEnd), end > start
    else { return nil }
    return start..<end
  }

  /// Minutes since midnight at `date` in the day's timezone, or in `base`'s
  /// zone when the snapshot names none or one the system does not know.
  public static func minutes(
    at date: Date, timezoneName: String?, calendar base: Calendar = .autoupdatingCurrent
  ) -> Int {
    let calendar = Self.calendar(base, timezoneName: timezoneName)
    let parts = calendar.dateComponents([.hour, .minute], from: date)
    return (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
  }

  /// The instants on the same day after `date` and not after `until` at which a glance built
  /// from `tasks` and `events` changes: every saved time's start and end
  /// still ahead (the lead can change at each), plus a tick every
  /// `tickMinutes` inside each time so a running ring keeps filling, and each
  /// event's start and end still ahead, where its time turns to "Until" and
  /// where it leaves. Also includes a clock change that can alter the glance
  /// between saved times. Sorted, unique, at most `limit` dates.
  public static func changeDates(
    tasks: [WidgetSnapshot.TodayTask],
    events: [WidgetSnapshot.TodayEvent] = [],
    from date: Date,
    until: Date,
    timezoneName: String?,
    calendar base: Calendar = .autoupdatingCurrent,
    tickMinutes: Int = 10,
    limit: Int = 40
  ) -> [Date] {
    guard until > date, tickMinutes > 0, limit > 0 else { return [] }
    let calendar = Self.calendar(base, timezoneName: timezoneName)
    guard let day = calendar.dateInterval(of: .day, for: date) else { return [] }
    let zone = calendar.timeZone
    let transition = zone.nextDaylightSavingTimeTransition(after: day.start)
      .flatMap { $0 < day.end ? $0 : nil }
    // On a clock-change day even a wall time before the current clock may
    // occur again. Resolve both occurrences, then filter by actual instant.
    let floor = transition == nil ? minutes(at: date, timezoneName: nil, calendar: calendar) : -1
    var marks = Set<Int>()
    for task in tasks where task.isActionable {
      guard let time = time(of: task) else { continue }
      for minute in stride(from: time.lowerBound, to: time.upperBound, by: tickMinutes) where minute > floor {
        marks.insert(minute)
      }
      if time.upperBound > floor { marks.insert(time.upperBound) }
    }
    for event in events {
      for minute in [event.startMinutes, event.endMinutes].compactMap({ $0 })
      where minute > floor {
        marks.insert(minute)
      }
    }
    guard !marks.isEmpty else { return [] }

    let startOffset = zone.secondsFromGMT(for: day.start)
    let startClock = calendar.dateComponents([.hour, .minute, .second], from: day.start)
    let startClockSeconds =
      (startClock.hour ?? 0) * 3600
      + (startClock.minute ?? 0) * 60 + (startClock.second ?? 0)
    let midnightAtStartOffset = day.start.addingTimeInterval(-Double(startClockSeconds))
    // Resolve each clock mark under the offsets in effect on this day. A
    // skipped mark has no matching offset and a repeated mark can match both.
    let offsets = transition.map { [startOffset, zone.secondsFromGMT(for: $0)] } ?? [startOffset]
    var dates = Set<Date>()
    if let transition { dates.insert(transition) }
    for minute in marks where minute < 24 * 60 {
      for offset in offsets {
        let instant = midnightAtStartOffset.addingTimeInterval(Double(minute * 60 + startOffset - offset))
        if zone.secondsFromGMT(for: instant) == offset {
          dates.insert(instant)
        }
      }
    }
    // Midnight is a reload point. The entries before it still describe today.
    return Array(dates.filter { $0 > date && $0 <= until && $0 < day.end }.sorted().prefix(limit))
  }

  private static func calendar(_ base: Calendar, timezoneName: String?) -> Calendar {
    var calendar = base
    if let timezoneName, let zone = TimeZone(identifier: timezoneName) {
      calendar.timeZone = zone
    }
    return calendar
  }
}
