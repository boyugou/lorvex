import Foundation
import LorvexCore

/// A date in the product calendar. UTC converts the stored day key to its
/// calendar components without shifting the date into the device's time zone.
struct MobileHabitDay: Identifiable, Equatable, Sendable {
  enum Change { case add, remove, skip, unskip }

  let habitID: LorvexHabit.ID
  let id: String
  let date: Date
  let isToday: Bool
  let count: Int
  let target: Int
  let skipped: Bool
  let periodAlreadyMet: Bool

  var isMet: Bool { count >= target }
  var canAdd: Bool { !isMet && !periodAlreadyMet }
  var allowsSkip: Bool { count == 0 && !periodAlreadyMet }

  /// Today's reading comes from the live catalog. History uses the detail
  /// read already needed by the charts, including partial and excused days.
  /// Never show unavailable history as a run of missed days.
  static func recent(habit: LorvexHabit, today: String, detail: MobileStore.HabitDetail?) -> [Self] {
    let hasHistory = detail?.completions.habitID == habit.id && detail?.stats.habitID == habit.id
    return ((hasHistory ? -6 : 0)...0).compactMap { offset in
      guard let key = LorvexDateFormatters.ymdUTCAddingDays(today, days: offset),
        let date = LorvexDateFormatters.utcMidnight(ofDayKey: key)
      else { return nil }
      let count = offset == 0 ? habit.completionsToday
        : detail?.completions.completions.first { $0.completedDate == key }?.value ?? 0
      let skipped = offset == 0 ? habit.isSkipped : detail?.stats.recentSkips.contains(key) == true
      return Self(
        habitID: habit.id, id: key, date: date, isToday: offset == 0, count: count,
        target: max(1, habit.targetCount), skipped: count == 0 && skipped,
        periodAlreadyMet: offset == 0 && !habit.offersCompleteToday && !habit.offersResetToday)
    }
  }
}
