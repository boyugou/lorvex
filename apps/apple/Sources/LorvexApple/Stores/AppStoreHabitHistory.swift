import Foundation
import LorvexCore

/// Keep day navigation inside the same 53 weeks as the inspector's detail read.
struct HabitHistoryWindow {
  let first: String
  let dates: ClosedRange<Date>

  init?(today: String) {
    guard let end = LorvexDateFormatters.utcMidnight(ofDayKey: today),
      let key = LorvexDateFormatters.ymdUTCAddingDays(today, days: -370),
      let start = LorvexDateFormatters.utcMidnight(ofDayKey: key)
    else { return nil }
    first = key
    dates = start...end
  }
}

extension AppStore {
  func habitHistoryReading(id: LorvexHabit.ID, key: String) async -> HabitCheckInDay? {
    let today = logicalTodayDateString
    guard let window = HabitHistoryWindow(today: today), key >= window.first, key <= today,
      LorvexDateFormatters.utcMidnight(ofDayKey: key) != nil
    else { return nil }
    do {
      guard let habit = try await core.loadActiveHabit(id: id, date: key),
        !Task.isCancelled, today == logicalTodayDateString
      else { return nil }
      return HabitCheckInDay(
        habit: habit, key: key, today: today, count: habit.completionsToday, skipped: habit.isSkipped)
    } catch {
      if !Task.isCancelled { await presentUserFacingError(error) }
      return nil
    }
  }

  /// Return the new reading (or the actual one if a stale control was tapped).
  /// A historical write must never replace the current catalog with a past one.
  func changeHabitDay(_ day: HabitCheckInDay, by change: HabitCheckInDay.Change) async -> HabitCheckInDay? {
    let id = day.habitID
    guard day.permits(change), let before = habits?.habits.first(where: { $0.id == id && !$0.archived }),
      habitsStorage.pendingDayEdits.insert(id).inserted
    else { return nil }
    defer { habitsStorage.pendingDayEdits.remove(id) }
    let current = await habitHistoryReading(id: id, key: day.id)
    guard current == day else { return current }
    do {
      guard let updated = try await day.apply(change, using: core) else { return nil }
      switch change {
      case .add:
        feedbackProvider.playFeedback(.habitCompleted)
        if day.id == logicalTodayDateString { celebrateMilestoneIfReached(before, updated: updated) }
      case .remove, .unskip: feedbackProvider.playFeedback(.habitReset)
      case .skip: feedbackProvider.playFeedback(.habitSkipped)
      }
      let today = logicalTodayDateString
      if day.id == today {
        habits = updated
      } else {
        await reconcileAfterCommittedMutation(source: "macos.habit.dayEdit.reconcile") {
          let live = try await core.loadHabits(date: today)
          if today == logicalTodayDateString { habits = live }
        }
      }
      await refreshHabitDetailIfLoaded(id: id)
      if let stats = habitDetail(for: id)?.stats {
        habitsStorage.habitStatsByID[id] = stats
      } else if let stats = try? await core.getHabitStats(id: id) {
        habitsStorage.habitStatsByID[id] = stats
      }
      await reloadReviewEvidenceIfShown()
      await republishSurfacesAfterLocalMutation()
      guard let result = updated.habits.first(where: { $0.id == id }) else { return nil }
      return HabitCheckInDay(
        habit: result, key: day.id, today: logicalTodayDateString,
        count: result.completionsToday, skipped: result.isSkipped)
    } catch {
      await presentUserFacingError(error)
      return nil
    }
  }
}
