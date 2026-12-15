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
  /// Other workspaces only need these parts of Today. Reading the whole
  /// snapshot from every task row makes a new briefing redraw the list.
  private(set) var blockedTaskIDs = Set<LorvexTask.ID>()
  private(set) var hasSuggestions = false
  private(set) var taskTimes: [LorvexTask.ID: Range<Int>] = [:]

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
  /// The rows a completion made on Today keeps in place until they move to
  /// Done together (``TodayCompletionHold``). A new product day ends it.
  var completionHold = TodayCompletionHold()
  /// How long held rows stay after the latest completion, and after every
  /// held write has returned; nil holds no row, so a completion moves its row
  /// to Done as soon as its write returns.
  @ObservationIgnored var completionHoldDuration: Duration? = TodayCompletionHold.standardDuration
  /// When the latest row was held.
  @ObservationIgnored var completionHoldStarted: ContinuousClock.Instant?
  /// The wait that ends the hold once its time is up.
  @ObservationIgnored var completionHoldRelease: Task<Void, Never>?
  /// A wait that ends when each task's completion write returns, held while
  /// the write runs, so a reopen or an undo of that task waits for the write
  /// it follows.
  @ObservationIgnored var completionWrites: [LorvexTask.ID: Task<Void, Never>] = [:]
  /// How many Today pages show this store's day on screen. A completion
  /// holds its row only while one does.
  @ObservationIgnored var todayPagesOnScreen = 0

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
    if blockedTaskIDs != snapshot.blockedTaskIDs { blockedTaskIDs = snapshot.blockedTaskIDs }
    hasSuggestions = !snapshot.suggestions.isEmpty
    if logicalDay != snapshot.logicalDay || today.tasks != snapshot.tasks {
      // Same eligibility and time as LorvexCalmToday, without recomputing
      // the lead, workload and calendar just to render task time labels.
      let day = snapshot.logicalDay ?? AppStore.todayDateString()
      var times: [LorvexTask.ID: Range<Int>] = [:]
      for task in snapshot.tasks where task.status.isActionable {
        if let time = task.time(on: day) { times[task.id] = time }
      }
      if taskTimes != times { taskTimes = times }
    }
    today = snapshot
    if logicalDay != snapshot.logicalDay {
      logicalDay = snapshot.logicalDay
      endCompletionHold()
    }
    if timezone != snapshot.timezone { timezone = snapshot.timezone }
  }

  /// Ends the completion hold at once, without the move to Done animating.
  func endCompletionHold() {
    completionHoldRelease?.cancel()
    completionHoldRelease = nil
    if !completionHold.isEmpty { completionHold = TodayCompletionHold() }
  }

  func reset() {
    adopt(.empty)
    endCompletionHold()
    proposedDayTimes = nil
    selectedTaskIDs.removeAll()
    doneTodayCount = 0
    doneTodayTasks = []
    workdayStartMinutes = nil
    workdayEndMinutes = nil
  }
}
