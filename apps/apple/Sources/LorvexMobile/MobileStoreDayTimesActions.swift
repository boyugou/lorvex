import Foundation
import LorvexCore

/// The schedule's preview, acceptance and clearing actions. The core
/// reconciles reviewed tasks and records the inverse in the same write.
extension MobileStore {
  /// Suggested times for today's tasks, held in the schedule until the user
  /// uses or dismisses them. Nothing is stored.
  public func suggestDayTimes() async {
    guard !isSuggestingDayTimes, !isSavingDayTimes else { return }
    let request = UUID()
    dayTimesSuggestionID = request
    defer {
      if dayTimesSuggestionID == request { dayTimesSuggestionID = nil }
    }
    func isCurrent() -> Bool {
      dayTimesSuggestionID == request && !Task.isCancelled
    }
    do {
      // The core suggests the Today list only for the day it calls today, so
      // the day comes from a snapshot read now, not one loaded before the
      // product day changed.
      let today = try await core.loadToday()
      guard isCurrent() else { return }
      await adoptToday(today)
      guard isCurrent() else { return }
      let date = logicalTodayString
      let proposal = try await core.proposeDayTimes(date: date)
      guard isCurrent(), date == logicalTodayString else { return }
      if undoOffer?.isSchedule == true { dismissUndoOffer() }
      proposedDayTimes = proposal
    } catch {
      guard isCurrent() else { return }
      await presentUserFacingError(error)
    }
  }

  public func dismissSuggestedDayTimes() {
    dayTimesSuggestionID = nil
    clearDayTimesProposal()
  }

  /// Clear a displayed proposal without cancelling a request for new times.
  func clearDayTimesProposal() {
    proposedDayTimes = nil
  }

  /// Defer the suggestion's tasks that did not fit to tomorrow, so a full
  /// day never ends in a dead-end "Won't fit" row. The rest of the
  /// suggestion stays under review; with nothing placed, it closes.
  public func moveUnscheduledSuggestionToTomorrow() async {
    guard !isSavingDayTimes, let proposal = proposedDayTimes, !proposal.unscheduled.isEmpty else { return }
    isSavingDayTimes = true
    defer { isSavingDayTimes = false }
    do {
      guard try await currentDay(for: proposal) != nil else { return }
    } catch {
      await presentUserFacingError(error)
      return
    }
    let committed = await mutateTaskReturningToday(affectedIDs: proposal.unscheduled.map(\.id)) {
      let result = try await core.deferUnscheduledTasks(in: proposal)
      if !result.changedIDs.isEmpty { feedbackProvider.playFeedback(.taskDeferred) }
      return result.snapshot
    }
    guard committed, proposedDayTimes == proposal else { return }
    if proposal.placements.isEmpty || logicalTodayString != proposal.date {
      clearDayTimesProposal()
    } else {
      proposedDayTimes?.unscheduled = []
    }
  }

  public func useSuggestedDayTimes() async {
    guard !isSavingDayTimes, let proposal = proposedDayTimes else { return }
    do {
      guard try await currentDay(for: proposal) != nil else { return }
    } catch {
      await presentUserFacingError(error)
      return
    }
    await commitSchedule(.accept(proposal), date: proposal.date)
  }

  /// Check the day under review against a fresh workspace snapshot. A
  /// suspended app can receive a tap before its midnight refresh runs.
  private func currentDay(for proposal: DayTimesProposal) async throws -> TodaySnapshot? {
    let updated = try await core.loadToday()
    guard proposedDayTimes == proposal else { return nil }
    guard updated.logicalDay == proposal.date else {
      dismissSuggestedDayTimes()
      await adoptToday(updated)
      return nil
    }
    return updated
  }

  public func clearDayTimes() async {
    let date = logicalTodayString
    await commitSchedule(.clear(date: date), date: date)
  }

  private func commitSchedule(_ edit: DayTimesEdit, date: String) async {
    guard !isSavingDayTimes else { return }
    isSavingDayTimes = true
    let previouslyTimed = Set(
      (snapshot.today.tasks + calendarScheduledTasks).filter { $0.time(on: date) != nil }.map(\.id))
    guard let result = await performCanonicalMutation({ try await core.commitDayTimes(edit) }) else {
      isSavingDayTimes = false
      return
    }
    dismissSuggestedDayTimes()
    let updated = result.timedTasks + result.clearedTasks
    for task in updated { replaceKnownTask(task) }
    await reconcileAfterCommittedMutation(source: "today.schedule") {
      await adoptToday(try await core.loadToday())
    }
    isSavingDayTimes = false
    if let undo = result.undo {
      let message: String?
      switch edit {
      case .accept: message = MobileUndoCopy.timesSaved
      case .clear: message = MobileUndoCopy.timesCleared
      case .restore: message = nil
      }
      if let message {
        offerUndo(message, isSchedule: true) { [weak self] in
          await self?.commitSchedule(.restore(undo), date: date)
        }
      }
    }
    // Tasks another writer moved outside this day's window won't be in
    // the receipt. Refresh just those cached copies.
    for id in previouslyTimed.subtracting(updated.map(\.id)) {
      if let task = try? await core.loadTask(id: id) { replaceKnownTask(task) }
    }
    invalidateTaskViews()
    await publishMobileSyncSurfaces()
  }
}
