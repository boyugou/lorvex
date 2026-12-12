import Foundation
import LorvexCore

/// The schedule's actions on today's times: suggesting times, using or
/// dismissing a suggestion, and clearing the day's times. Using and clearing
/// replace the times of the day's unfinished tasks in one core write
/// (``LorvexDayPlanningServicing/saveDayTimes(date:times:)``).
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
      let timed = try await core.unfinishedTaskTimes(on: date)
      guard isCurrent() else { return }
      let proposal = try await core.proposeDayTimes(date: date)
      guard isCurrent(), date == logicalTodayString else { return }
      proposedDayTimes = proposal
      timesWhenDayTimesWereSuggested = timed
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
    timesWhenDayTimesWereSuggested = [:]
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

  /// Save the suggestion under review as the day's times, for the day as it
  /// stands now: a time set since the suggestion was drawn is kept, and a task
  /// that has left the day's unfinished work is left out
  /// (``DayTimesProposal/timesToStore(timedWhenSuggested:timedNow:unfinishedToday:)``).
  /// A suggestion drawn for a day that has since ended is dropped.
  public func useSuggestedDayTimes() async {
    guard !isSavingDayTimes, let proposal = proposedDayTimes else { return }
    let times: [LorvexTaskTime]
    do {
      guard let current = try await currentDay(for: proposal) else { return }
      times = proposal.timesToStore(
        timedWhenSuggested: timesWhenDayTimesWereSuggested,
        timedNow: try await core.unfinishedTaskTimes(on: proposal.date),
        unfinishedToday: Set((current.tasks + current.inProgressTasks).map(\.id)))
    } catch {
      await presentUserFacingError(error)
      return
    }
    guard proposedDayTimes == proposal else { return }
    await replaceDayTimes(date: proposal.date, with: times)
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

  /// Take the times off today's unfinished tasks. The tasks stay on today.
  public func clearDayTimes() async {
    await replaceDayTimes(date: logicalTodayString, with: [])
  }

  /// Replace the times of `date`'s unfinished tasks with `times`, then reload
  /// Today and refresh every loaded copy of a task whose time changed, so the
  /// calendar and the lists draw the new times. A suggestion under review is
  /// dismissed: the day it was drawn against has changed. The saving flag is
  /// released before the surface fan-out, which may wait on a sync cycle.
  func replaceDayTimes(date: String, with times: [LorvexTaskTime]) async {
    guard !isSavingDayTimes else { return }
    isSavingDayTimes = true
    // Loaded tasks timed on `date` before the save; any the save leaves out
    // lose their time.
    let previouslyTimed = Set(
      (snapshot.today.tasks + calendarScheduledTasks).filter { $0.time(on: date) != nil }.map(\.id))
    guard let timed = await performCanonicalMutation({ try await core.saveDayTimes(date: date, times: times) }) else {
      isSavingDayTimes = false
      return
    }
    dismissSuggestedDayTimes()
    await reconcileAfterCommittedMutation(source: "today.schedule") {
      await adoptToday(try await core.loadToday())
    }
    isSavingDayTimes = false
    for task in timed { replaceKnownTask(task) }
    for id in previouslyTimed.subtracting(timed.map(\.id)) {
      if let task = try? await core.loadTask(id: id) { replaceKnownTask(task) }
    }
    invalidateTaskViews()
    await publishMobileSyncSurfaces()
  }
}
