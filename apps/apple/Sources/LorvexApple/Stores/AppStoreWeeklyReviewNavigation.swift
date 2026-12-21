import Foundation
import LorvexCore

/// Week-to-week navigation for the Reviews workspace's weekly pane. The
/// window anchor is the final day of the viewed week; `nil` is the live
/// trailing week ending today, and forward steps clamp back to it so the
/// pane can never look into the future.
extension AppStore {
  var isViewingCurrentWeek: Bool { weeklyReviewAnchor == nil }

  var weeklyNavigationDate: String {
    dailyReviewStorage.pendingWeek?.endingOn ?? weeklyReviewAnchor ?? logicalTodayDateString
  }

  func stepWeeklyReview(byWeeks delta: Int) async {
    let today = logicalTodayDateString
    guard let shifted = LorvexDateFormatters.ymdUTCAddingDays(weeklyNavigationDate, days: delta * 7) else {
      return
    }
    await loadWeeklyReview(weekOf: shifted >= today ? nil : shifted)
  }

  func jumpWeeklyReviewToCurrentWeek() async {
    await loadWeeklyReview(weekOf: nil)
  }

  /// Jump the weekly pane to the week containing `date` (a `YYYY-MM-DD` day).
  /// A day on or after today resolves to the live trailing week (`nil` anchor)
  /// so the pane can never look into the future. Loads the snapshot and the
  /// matching digest via ``loadWeeklyReview(weekOf:)``.
  func selectReviewWeek(of date: String) async {
    let today = logicalTodayDateString
    await loadWeeklyReview(weekOf: date >= today ? nil : date)
  }

  /// The week review's decision: park a task that keeps getting pushed in
  /// Someday, then reload the viewed week so it leaves the pushed list.
  func parkReviewTaskInSomeday(_ id: LorvexTask.ID, undoManager: UndoManager? = nil) async {
    await perform {
      guard let parked = try await core.parkReviewTaskInSomeday(id: id) else {
        await reloadViewedWeekActivity()
        return
      }
      registerReviewUndo(parked.planChanges, undo: true, manager: undoManager)
      parked.changedTasks.forEach(replaceTask)
      today = parked.snapshot
      await afterSelectedTaskMutation()
      if selection != .reviews { await reloadViewedWeekActivity() }
    }
  }

  /// A task editor can change the activity shown beside the journal entries.
  /// Refresh that activity for the visible week without navigating the window.
  func reloadViewedWeekActivity() async {
    let anchor = weeklyReviewAnchor
    if let snapshot = try? await core.getWeeklyReviewSnapshot(weekOf: anchor),
      weeklyReviewAnchor == anchor
    {
      weeklyReview = snapshot
    }
  }

  func loadWeeklyReview(weekOf anchor: String?) async {
    let request = UUID()
    dailyReviewStorage.pendingWeek = (request, anchor ?? logicalTodayDateString)
    defer {
      if dailyReviewStorage.pendingWeek?.request == request { dailyReviewStorage.pendingWeek = nil }
    }
    do {
      let snapshot = try await core.getWeeklyReviewSnapshot(weekOf: anchor)
      guard dailyReviewStorage.pendingWeek?.request == request, !Task.isCancelled else { return }
      weeklyReview = snapshot
      weeklyReviewAnchor = anchor
      await loadWeekReviewDigest(weekOf: anchor)
    } catch {
      if dailyReviewStorage.pendingWeek?.request == request, !Task.isCancelled {
        await presentUserFacingError(error)
      }
    }
  }
}
