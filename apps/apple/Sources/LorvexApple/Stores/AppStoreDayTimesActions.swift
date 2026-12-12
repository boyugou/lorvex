import Foundation
import LorvexCore

/// Today's schedule actions on today's times: suggesting times, accepting
/// or dismissing a suggestion, and clearing the day's times. Accepting and
/// clearing replace the times of the day's unfinished tasks in one core write
/// (``LorvexDayPlanningServicing/saveDayTimes(date:times:)``), and ⌘Z puts the
/// times back as they were.
extension AppStore {
  /// Suggested times for today's tasks, held in Today's schedule until the
  /// user accepts or dismisses them. Nothing is stored.
  func suggestDayTimes() async {
    await perform {
      // The core suggests the Today list only for the day it calls today, so
      // the day comes from a snapshot read now, not one loaded before the
      // product day changed.
      today = try await core.loadToday()
      let date = logicalTodayDateString
      let timed = try await core.unfinishedTaskTimes(on: date)
      let proposal = try await core.proposeDayTimes(date: date)
      guard date == logicalTodayDateString else { return }
      todayStorage.timesWhenDayTimesWereSuggested = timed
      lorvexAnimated(LorvexDesign.Motion.quick) { proposedDayTimes = proposal }
    }
  }

  func dismissSuggestedDayTimes() {
    lorvexAnimated(LorvexDesign.Motion.quick) { proposedDayTimes = nil }
  }

  /// Defer the suggestion's tasks that did not fit to tomorrow, so a full
  /// day never ends in a dead-end "Won't fit" row. The rest of the
  /// suggestion stays under review; with nothing placed, it closes.
  func moveUnscheduledSuggestionToTomorrow() async {
    guard let proposal = proposedDayTimes, !proposal.unscheduled.isEmpty else { return }
    do {
      guard try await currentDay(for: proposal) != nil else { return }
    } catch {
      await presentUserFacingError(error)
      return
    }
    guard let result = await performCanonicalMutation({
      try await core.deferUnscheduledTasks(in: proposal)
    }) else { return }
    if !result.changedIDs.isEmpty { feedbackProvider.playFeedback(.taskDeferred) }
    publishBatchToday(result.snapshot, taskCount: result.changedIDs.count)
    if proposedDayTimes == proposal {
      lorvexAnimated(LorvexDesign.Motion.quick) {
        if proposal.placements.isEmpty || result.snapshot.logicalDay != proposal.date {
          proposedDayTimes = nil
        } else {
          proposedDayTimes?.unscheduled = []
        }
      }
    }
    await reconcileAfterCommittedMutation(source: "today.schedule") {
      try await finishBatchMutation(on: .today)
    }
  }

  /// Save the suggestion under review as the day's times, for the day as it
  /// stands now: a time set since the suggestion was drawn is kept, and a task
  /// that has left the day's unfinished work is left out
  /// (``DayTimesProposal/timesToStore(timedWhenSuggested:timedNow:unfinishedToday:)``).
  /// A suggestion drawn for a day that has since ended is dropped.
  func acceptSuggestedDayTimes(undoManager: UndoManager?) async {
    guard let proposal = proposedDayTimes else { return }
    let times: [LorvexTaskTime]
    do {
      guard let current = try await currentDay(for: proposal) else { return }
      times = proposal.timesToStore(
        timedWhenSuggested: todayStorage.timesWhenDayTimesWereSuggested,
        timedNow: try await core.unfinishedTaskTimes(on: proposal.date),
        unfinishedToday: Set((current.tasks + current.inProgressTasks).map(\.id)))
    } catch {
      await presentUserFacingError(error)
      return
    }
    guard proposedDayTimes == proposal else { return }
    await replaceDayTimes(
      date: proposal.date, with: times, undoManager: undoManager,
      actionName: TodayCalmCopy.undoSuggestedTimes)
  }

  /// Check the day under review against a fresh workspace snapshot. A
  /// suspended app can receive a tap before its midnight refresh runs.
  private func currentDay(for proposal: DayTimesProposal) async throws -> TodaySnapshot? {
    let updated = try await core.loadToday()
    guard proposedDayTimes == proposal else { return nil }
    guard updated.logicalDay == proposal.date else {
      dismissSuggestedDayTimes()
      today = updated
      return nil
    }
    return updated
  }

  /// Take the times off today's unfinished tasks. The tasks stay on today.
  func clearDayTimes(undoManager: UndoManager?) async {
    await replaceDayTimes(
      date: logicalTodayDateString, with: [], undoManager: undoManager,
      actionName: TodayCalmCopy.clearTimes)
  }

  /// Replace the times of `date`'s unfinished tasks with `times`, and register
  /// the times they had as the undo. The undo re-enters here with the two
  /// swapped, so redo works too. A suggestion under review is dismissed: the
  /// day it was drawn against has changed.
  func replaceDayTimes(
    date: String, with times: [LorvexTaskTime], undoManager: UndoManager?, actionName: String
  ) async {
    await perform {
      let previous = try await core.loadTimedTasks(from: date, through: date)
        .filter(\.status.isActionable)
        .compactMap { task in task.time(on: date).map { LorvexTaskTime(taskID: task.id, time: $0) } }
      _ = try await core.saveDayTimes(date: date, times: times)
      let updatedToday = try await core.loadToday()
      lorvexAnimated(LorvexDesign.Motion.quick) {
        proposedDayTimes = nil
        today = updatedToday
      }
      if let undoManager {
        undoManager.registerUndo(withTarget: self) { store in
          Task { @MainActor in
            await store.replaceDayTimes(
              date: date, with: previous, undoManager: undoManager, actionName: actionName)
          }
        }
        undoManager.setActionName(actionName)
      }
      try await refreshCurrentCalendarTimeline()
      await republishSurfacesAfterLocalMutation()
    }
  }
}
