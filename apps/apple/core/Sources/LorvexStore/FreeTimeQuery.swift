import Foundation
import GRDB
import LorvexDomain

/// The open parts of each day's working window: what is left after the calendar
/// events that take time and the unfinished tasks with a saved time. Events
/// occupy the ranges ``DayScheduleProposal`` plans around, so this and a
/// suggestion for one of the days agree.
public enum FreeTimeQuery {
  public struct Day: Sendable, Equatable {
    /// `YYYY-MM-DD`.
    public let date: String
    /// Disjoint, in start order, in minutes since midnight.
    public let free: [Range<Int64>]
    /// Titles of the events that last the whole day. They take no time, and one
    /// can still mean a day off.
    public let allDayEvents: [String]
  }

  public struct Result: Sendable, Equatable {
    public let workingHours: DayScheduleProposal.WorkingHours
    public let days: [Day]
  }

  /// `days` are consecutive `YYYY-MM-DD` keys in `anchorTimezone`. Openings
  /// shorter than `minimumMinutes` are left out. `notBefore` is the earliest
  /// time to offer on `today`. `workingHoursStart`/`workingHoursEnd` override
  /// the stored working hours, each on its own.
  public static func read(
    _ db: Database, days: [String], minimumMinutes: Int64, today: String, notBefore: TimeOfDay?,
    anchorTimezone: String, accessMode: CalendarAiAccessMode,
    workingHoursStart: String? = nil, workingHoursEnd: String? = nil
  ) throws -> Result {
    let hours = try DayScheduleProposal.workingHours(
      db, start: workingHoursStart, end: workingHoursEnd)
    guard let first = days.first, let last = days.last else {
      return Result(workingHours: hours, days: [])
    }
    let allDay = try CalendarTimelineQueries.getCalendarTimeline(
      db, from: first, to: last, accessMode: accessMode, anchorTimezone: anchorTimezone
    ).filter(\.allDay)
    var taken = try savedTaskTimes(db, from: first, through: last)
    let opening = Int64(hours.start.minutesOfDay)
    let closing = Int64(hours.end.minutesOfDay)
    return Result(
      workingHours: hours,
      days: try days.map { day in
        let events = try CalendarTimelineQueries.getDayBlockingRanges(
          db, date: day, anchorTimezone: anchorTimezone, accessMode: accessMode)
        let start = max(opening, day == today ? Int64(notBefore?.minutesOfDay ?? 0) : 0)
        let occupied =
          events.map { $0.startMinutes..<max($0.startMinutes, $0.endMinutes) }
          + (taken.removeValue(forKey: day) ?? [])
        return Day(
          date: day,
          free: openings(from: start, until: closing, around: occupied)
            .filter { $0.upperBound - $0.lowerBound >= minimumMinutes },
          allDayEvents: allDay.filter {
            $0.startDate.asString <= day && day <= ($0.endDate ?? $0.startDate).asString
          }.map(\.title))
      })
  }

  /// `[start, end)` less `occupied`, whose ranges may overlap and be in any order.
  static func openings(
    from start: Int64, until end: Int64, around occupied: [Range<Int64>]
  ) -> [Range<Int64>] {
    var free: [Range<Int64>] = []
    var cursor = start
    for range in occupied.sorted(by: { $0.lowerBound < $1.lowerBound })
    where range.upperBound > cursor {
      let stop = min(range.lowerBound, end)
      if stop > cursor { free.append(cursor..<stop) }
      cursor = range.upperBound
    }
    if cursor < end { free.append(cursor..<end) }
    return free
  }

  private static func savedTaskTimes(
    _ db: Database, from first: String, through last: String
  ) throws -> [String: [Range<Int64>]] {
    let rows = try Row.fetchAll(
      db,
      sql: """
        SELECT planned_date, planned_start_minutes, planned_end_minutes FROM tasks
        WHERE planned_start_minutes < planned_end_minutes
          AND planned_date >= ? AND planned_date <= ?
          AND archived_at IS NULL AND status IN (?, ?)
        """,
      arguments: [first, last, StatusName.open, StatusName.inProgress])
    return Dictionary(grouping: rows) { $0["planned_date"] as String }
      .mapValues { $0.map { ($0["planned_start_minutes"] as Int64)..<($0["planned_end_minutes"] as Int64) } }
  }
}
