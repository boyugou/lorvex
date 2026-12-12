import Foundation
import LorvexCore
import Observation

/// Holds runtime state for Today: the day's list, suggested times under review,
/// the row selection, what is done today, and the working hours.
@MainActor
@Observable
final class AppStoreTodayStorage {
  var today: TodaySnapshot = .empty
  /// Suggested times the user is reviewing, until they accept or dismiss them.
  var proposedDayTimes: DayTimesProposal?
  /// The times the day's unfinished tasks had when ``proposedDayTimes`` was
  /// drawn, so accepting it can tell a time set since from one it replaces.
  var timesWhenDayTimesWereSuggested: [LorvexTask.ID: Range<Int>] = [:]
  var selectedTaskIDs = Set<LorvexTask.ID>()
  /// Tasks completed on the product day, for Today's facts line.
  var doneTodayCount = 0
  /// The tasks behind ``doneTodayCount``, newest completion first, for Today's
  /// Done section and the finished times on the schedule.
  var doneTodayTasks: [LorvexTask] = []
  /// The working-hours window in minutes since midnight, for Today's overbooked
  /// decision and the Plan week's per-day load. Both are `nil` until the
  /// preference loads.
  var workdayStartMinutes: Int?
  var workdayEndMinutes: Int?
  /// Where the window showing Today draws the day's schedule. A fact about
  /// the window's width rather than the day's data, so ``reset()`` keeps it.
  var schedulePlacement: TodaySchedulePlacement = .inColumn

  func reset() {
    today = .empty
    proposedDayTimes = nil
    timesWhenDayTimesWereSuggested.removeAll()
    selectedTaskIDs.removeAll()
    doneTodayCount = 0
    doneTodayTasks = []
    workdayStartMinutes = nil
    workdayEndMinutes = nil
  }
}
