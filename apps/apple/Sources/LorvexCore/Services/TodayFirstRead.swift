import Foundation

/// What Today shows around its tasks, read with them on an app's first load.
///
/// A load reads Today first and the calendar, the habits, and the finished
/// tasks after slower reads of its own. On the first load that put the tasks on
/// screen alone, and the current task's card, the next event, and the habits
/// then came in one by one and moved the rows under a finger. This is the local
/// database as it stands: the rest of the load asks the system calendar for
/// what changed. A part that cannot be read is nil, and the load that follows
/// reads it again and reports the error.
public struct TodayFirstRead: Sendable {
  /// How many days after today the calendar window of a first load reaches.
  public static let calendarDays = 14

  /// The calendar window, both days included.
  public let from: String
  public let to: String
  public let timeline: CalendarTimelineSnapshot?
  public let scheduledTasks: [LorvexTask]?
  public private(set) var habits: HabitCatalogSnapshot?
  public private(set) var lists: ListCatalogSnapshot?
  public let doneToday: [LorvexTask]?

  /// This read without the parts the store shows from an earlier load, so the load that follows
  /// brings them up to date.
  public func leavingOut(habits: Bool, lists: Bool) -> TodayFirstRead {
    var read = self
    if habits { read.habits = nil }
    if lists { read.lists = nil }
    return read
  }
}

extension LorvexCoreServicing {
  /// - Parameter day: the product day of the Today snapshot these go with.
  public func loadTodayFirstRead(day: String) async -> TodayFirstRead {
    let to = LorvexDateFormatters.ymdUTCAddingDays(day, days: TodayFirstRead.calendarDays) ?? day
    async let timeline = try? loadCalendarTimeline(from: day, to: to)
    async let scheduledTasks = try? getScheduledTasks(from: day, to: to, limit: CalendarGridModel.windowTaskLimit)
    async let habits = try? loadHabits(date: day)
    async let lists = try? loadLists()
    async let doneToday = try? loadCompletedTodayTasks()
    return await TodayFirstRead(
      from: day, to: to, timeline: timeline, scheduledTasks: scheduledTasks, habits: habits, lists: lists,
      doneToday: doneToday)
  }
}
