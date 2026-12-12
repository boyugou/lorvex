import Foundation
import LorvexCore

/// The schedule's preview, acceptance and clearing actions. The core
/// reconciles reviewed tasks and records the inverse in the same write.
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
      let proposal = try await core.proposeDayTimes(date: date)
      guard date == logicalTodayDateString else { return }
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

  func acceptSuggestedDayTimes(undoManager: UndoManager?) async {
    guard let proposal = proposedDayTimes else { return }
    do {
      guard try await currentDay(for: proposal) != nil else { return }
    } catch {
      await presentUserFacingError(error)
      return
    }
    await changeSchedule(.accept(proposal), undoManager: undoManager, actionName: TodayCalmCopy.undoSuggestedTimes)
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

  func clearDayTimes(undoManager: UndoManager?) async {
    await changeSchedule(
      .clear(date: logicalTodayDateString), undoManager: undoManager, actionName: TodayCalmCopy.clearTimes)
  }

  private func changeSchedule(_ edit: DayTimesEdit, undoManager: UndoManager?, actionName: String) async {
    let preview = proposedDayTimes
    guard let result = await performCanonicalMutation({ try await core.commitDayTimes(edit) }) else { return }
    if preview == proposedDayTimes { dismissSuggestedDayTimes() }
    if let manager = undoManager, let undo = result.undo {
      registerScheduleUndo(manager, name: actionName, inverse: { undo })
    }
    await refreshSchedule(result)
  }

  /// Register the opposite operation synchronously while UndoManager is
  /// undoing. A rapid redo awaits the actual inverse of the write, so it
  /// can't restore tasks skipped because of newer edits.
  private func registerScheduleUndo(
    _ manager: UndoManager, name: String, inverse: @escaping @MainActor () async -> DayTimesUndo?
  ) {
    manager.registerUndo(withTarget: self) { [weak manager] store in
      MainActor.assumeIsolated {
        let pending = Task { @MainActor () -> DayTimesUndo? in
          guard let undo = await inverse(),
            let result = await store.performCanonicalMutation({
              try await store.core.commitDayTimes(.restore(undo))
            })
          else { return nil }
          await store.refreshSchedule(result)
          return result.undo
        }
        if let manager {
          store.registerScheduleUndo(manager, name: name, inverse: { await pending.value })
        }
      }
    }
    manager.setActionName(name)
  }

  private func refreshSchedule(_ result: DayTimesCommit) async {
    for task in result.timedTasks + result.clearedTasks { replaceTask(task) }
    await reconcileAfterCommittedMutation(source: "today.schedule") {
      let updated = try await core.loadToday()
      lorvexAnimated(LorvexDesign.Motion.quick) { today = updated }
    }
    await reconcileAfterCommittedMutation(source: "today.schedule") {
      try await refreshCurrentCalendarTimeline()
    }
    await republishSurfacesAfterLocalMutation()
  }
}
