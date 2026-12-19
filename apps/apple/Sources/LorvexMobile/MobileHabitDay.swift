import Foundation
import LorvexCore

typealias MobileHabitDay = HabitCheckInDay

extension HabitCheckInDay {
  /// Today's reading comes from the live catalog. History uses the detail
  /// read already needed by the charts, including partial and excused days.
  /// Never show unavailable history as a run of missed days.
  static func recent(habit: LorvexHabit, today: String, detail: MobileStore.HabitDetail?) -> [Self] {
    let hasHistory = detail?.completions.habitID == habit.id && detail?.stats.habitID == habit.id
    return ((hasHistory ? -6 : 0)...0).compactMap { offset in
      guard let key = LorvexDateFormatters.ymdUTCAddingDays(today, days: offset) else { return nil }
      let count =
        offset == 0
        ? habit.completionsToday
        : detail?.completions.completions.first { $0.completedDate == key }?.value ?? 0
      let skipped = offset == 0 ? habit.isSkipped : detail?.stats.recentSkips.contains(key) == true
      return Self(habit: habit, key: key, today: today, count: count, skipped: skipped)
    }
  }
}
