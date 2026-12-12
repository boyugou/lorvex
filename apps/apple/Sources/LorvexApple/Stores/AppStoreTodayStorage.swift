import Foundation
import LorvexCore
import Observation

/// Holds runtime state for Today: the day's list, suggested times under review,
/// the row selection, what is done today, and the working hours.
@MainActor
@Observable
final class AppStoreTodayStorage {
  /// The day's snapshot as the views show it; ``adopt(_:)`` is its only
  /// writer. Its `localChangeSequence` is the sequence of the snapshot that
  /// last changed what Today shows, not the database's current one.
  private(set) var today: TodaySnapshot = .empty
  /// The product day and time zone of ``today``, each observed on its own: a
  /// view that reads only the day or the zone is redrawn when that changes
  /// and not on every change to the day's tasks.
  private(set) var logicalDay: String?
  private(set) var timezone: String?
  /// Suggested times the user is reviewing, until they accept or dismiss them.
  var proposedDayTimes: DayTimesProposal?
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

  /// Replaces ``today`` when `snapshot` shows something different. A snapshot
  /// that differs from the one held only in `localChangeSequence` is not
  /// adopted. The sequence counts every committed write in the database,
  /// whatever the write changed, and the store reads Today again after each
  /// one, so adopting it would redraw every view that reads Today after each
  /// write anywhere, and twice after a change to the day itself.
  func adopt(_ snapshot: TodaySnapshot) {
    var held = today
    held.localChangeSequence = snapshot.localChangeSequence
    guard held != snapshot else { return }
    today = snapshot
    if logicalDay != snapshot.logicalDay { logicalDay = snapshot.logicalDay }
    if timezone != snapshot.timezone { timezone = snapshot.timezone }
  }

  func reset() {
    adopt(.empty)
    proposedDayTimes = nil
    selectedTaskIDs.removeAll()
    doneTodayCount = 0
    doneTodayTasks = []
    workdayStartMinutes = nil
    workdayEndMinutes = nil
  }
}
