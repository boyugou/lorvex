import Foundation
import GRDB
import LorvexDomain
import LorvexRuntime
import LorvexStore
import LorvexSync
import LorvexWorkflow

/// Habit streak and completion-rate statistics over the pure-Swift core.
///
/// `getHabitStats` reads the completion history for a habit and derives current
/// and longest streaks via `LorvexDomain`'s `computeHabitCurrentStreak` /
/// `computeHabitLongestStreak`, plus today's value, total completions, and the
/// trailing-30-day completion rate. A day counts as "completed" when its
/// `habit_completions.value >= target_count`.
/// `completionRate30d` is completed units over the cadence's scheduled
/// occurrences due in the trailing window, including backdated check-ins.
///
/// Days the user skipped a daily or weekly habit are excused: they neither add to
/// nor end a streak and are not counted as due in the rate (see
/// ``habitExcusedDates(_:habitId:cadence:from:through:)``).
extension SwiftLorvexCoreService {

  public func getHabitStats(id: LorvexHabit.ID) async throws -> HabitStats {
    try read { db in
      guard
        let habitRow = try Row.fetchOne(
          db,
          sql: "SELECT name, frequency_type, per_period_target, day_of_month, target_count, "
            + "milestone_target, created_at FROM habits WHERE id = ?",
          arguments: [id])
      else { throw LorvexCoreError.notFound(entity: .habit, id: id) }

      let name: String = habitRow["name"]
      let frequencyType: String = habitRow["frequency_type"]
      let targetCount = habitRow["target_count"] as Int64
      let milestoneTarget = (habitRow["milestone_target"] as Int64?).map { Int($0) }
      let weekdays = try Self.loadHabitWeekdayInts(db, habitId: id)
      let cadence = try SwiftLorvexHabitDeserializers.cadence(
        frequencyType: frequencyType, weekdays: weekdays,
        perPeriodTarget: habitRow["per_period_target"] as Int64,
        dayOfMonth: (habitRow["day_of_month"] as Int64?).map { Int($0) })

      let todayStr = try WorkflowTimezone.todayYmdForConn(db)
      let dateStrings = try Self.habitMetCompletionDates(
        db, habitId: id, cadence: cadence, targetCount: targetCount, through: todayStr)
      let dates = dateStrings.compactMap { Self.lorvexDate($0) }
      let today =
        Self.lorvexDate(todayStr)
        ?? LorvexDate(ymd: IsoDate.YMD(year: 1970, month: 1, day: 1))
      let excused = try Self.habitExcusedDates(
        db, habitId: id, cadence: cadence, through: todayStr
      ).compactMap { Self.lorvexDate($0) }
      let streakFreq = HabitStreakFrequency.fromWireString(frequencyType)
      let requiredPerPeriod = habitRequiredMetDaysPerStreakPeriod(cadence)
      let current = computeHabitCurrentStreak(
        dates: dates, today: today, frequency: streakFreq, targetCount: requiredPerPeriod,
        excused: excused)
      let best = computeHabitLongestStreak(
        dates: dates, frequency: streakFreq, targetCount: requiredPerPeriod, excused: excused)

      let totalCompletions =
        try Int.fetchOne(
          db, sql: "SELECT COALESCE(SUM(value), 0) FROM habit_completions WHERE habit_id = ?",
          arguments: [id]) ?? 0
      // Widen the existing today read only for rows that display daily counts.
      var dailyCounts: [String: Int] = [:]
      let completionsToday: Int
      if case .daily = cadence, targetCount > 1,
        let first = LorvexDateFormatters.ymdUTCAddingDays(todayStr, days: -6)
      {
        let rows = try Row.fetchCursor(
          db,
          sql: """
            SELECT completed_date, value FROM habit_completions
            WHERE habit_id = ? AND completed_date BETWEEN ? AND ? AND value > 0
            """,
          arguments: [id, first, todayStr])
        while let row = try rows.next() {
          let date: String = row["completed_date"]
          dailyCounts[date] = row["value"]
        }
        completionsToday = dailyCounts[todayStr] ?? 0
      } else {
        completionsToday = try Self.habitValueOnDate(db, habitId: id, date: todayStr)
      }
      let adherence = try Self.habitAdherence(
        db, habitId: id, createdAt: habitRow["created_at"], cadence: cadence,
        targetCount: targetCount, through: todayStr)
      // Completed days covering the current and previous five whole calendar
      // months, ascending, for the card's activity strip. A fixed day count is
      // insufficient: on a long-month boundary it can drop March 1 while the
      // six-cell monthly strip still displays March.
      let recentCutoff = Self.habitVisualizationHistoryCutoff(today: todayStr)
      let recentCompletions = dateStrings.filter { $0 >= recentCutoff && $0 <= todayStr }.sorted()
      // Skipped days reach back a year, as far as the longest history grid.
      let recentSkips = try Self.habitSkipDates(
        db, habitId: id,
        from: LorvexDateFormatters.ymdUTCAddingDays(todayStr, days: -371) ?? recentCutoff,
        through: todayStr)

      // The milestone metric reading is the streak length for streak cadences,
      // the total completion count for cumulative cadences — the same split
      // `get_habits` surfaces.
      let metric = habitMilestoneMetric(for: cadence)
      let metricValue = metric == .count ? totalCompletions : Int(current)
      let standing = habitMilestoneStanding(
        value: metricValue, target: milestoneTarget, metric: metric)

      return HabitStats(
        habitID: id,
        name: name,
        currentStreak: Int(current),
        bestStreak: Int(best),
        totalCompletions: totalCompletions,
        completionsToday: completionsToday,
        completionRate30d: adherence.rate,
        progressKind: habitProgressKind(targetCount: targetCount).rawValue,
        recentCompletions: recentCompletions,
        recentDailyCounts: dailyCounts,
        recentSkips: recentSkips,
        milestoneTarget: milestoneTarget,
        metric: HabitMilestoneProjection.metricString(for: metric),
        nextMilestone: standing.nextMilestone,
        progressToNext: standing.progressToNext,
        adherence30d: adherence)
    }
  }

  /// Canonical streak input: one scheduled date per day whose completion value
  /// reached the habit's per-day target, bounded by the caller's
  /// configured-timezone today. The bound keeps clock-skewed, imported, or
  /// deliberately future rows from creating either a current or historical
  /// streak before that day arrives; cadence filtering prevents an off-schedule
  /// pinned-weekday completion from satisfying the week.
  static func habitMetCompletionDates(
    _ db: Database, habitId: String, cadence: HabitCadence,
    targetCount: Int64, through today: String
  ) throws -> [String] {
    let candidates = try String.fetchAll(
      db,
      sql: """
        SELECT completed_date FROM habit_completions
        WHERE habit_id = ? AND value >= ? AND completed_date <= ?
        """,
      arguments: [habitId, targetCount, today])
    return candidates.filter { raw in
      guard let date = lorvexDate(raw) else { return false }
      return isHabitScheduledOnDay(cadence, date)
    }
  }

  /// The dates in `from...through` the user skipped a habit, ascending, whatever
  /// its cadence. A day that also holds a check-in is left out: the check-in
  /// outranks the skip, so the day reads as kept.
  static func habitSkipDates(
    _ db: Database, habitId: String, from: String, through: String
  ) throws -> [String] {
    try String.fetchAll(
      db,
      sql: """
        SELECT s.skipped_date FROM habit_skips s
        WHERE s.habit_id = ?1 AND s.skipped_date >= ?2 AND s.skipped_date <= ?3
          AND NOT EXISTS (
            SELECT 1 FROM habit_completions c
            WHERE c.habit_id = s.habit_id AND c.completed_date = s.skipped_date
              AND c.value > 0)
        ORDER BY s.skipped_date ASC
        """,
      arguments: [habitId, from, through])
  }

  /// The skipped dates that excuse a streak or the adherence rate: those of
  /// ``habitSkipDates(_:habitId:from:through:)`` on which a daily or weekly habit
  /// was scheduled. A monthly or times-per-week habit excuses nothing, since its
  /// quota belongs to a period and a skip only sets the habit aside for the day.
  /// `from` nil reaches back to the habit's first skip.
  static func habitExcusedDates(
    _ db: Database, habitId: String, cadence: HabitCadence,
    from: String? = nil, through today: String
  ) throws -> [String] {
    switch cadence {
    case .daily, .weekly: break
    case .monthly, .timesPerWeek: return []
    }
    return try habitSkipDates(
      db, habitId: habitId, from: from ?? "0000-01-01", through: today
    ).filter { raw in
      guard let date = lorvexDate(raw) else { return false }
      return isHabitScheduledOnDay(cadence, date)
    }
  }

  /// Whether the habit has a skip row for `date`.
  static func habitIsSkipped(_ db: Database, habitId: String, date: String) throws -> Bool {
    try Int.fetchOne(
      db,
      sql: "SELECT 1 FROM habit_skips WHERE habit_id = ? AND skipped_date = ?",
      arguments: [habitId, date]) != nil
  }

  static func habitVisualizationHistoryCutoff(today: String) -> String {
    guard let ymd = IsoDate.parse(today) else { return today }
    var year = ymd.year
    var month = ymd.month - 5
    if month <= 0 {
      year -= 1
      month += 12
    }
    return IsoDate.YMD(year: year, month: month, day: 1).canonicalString
  }

  /// End the inclusive window at the snapshot's own civil date. A history
  /// lookup must give the same answer regardless of the date it runs on.
  /// A backfilled check-in can precede creation. Count that earlier activity
  /// without changing the creation timestamp or charging for untracked days
  /// before it. Only scheduled, positive check-ins can extend the window.
  static func habitAdherence(
    _ db: Database, habitId: String, createdAt: String?, cadence: HabitCadence,
    targetCount: Int64, through end: String
  ) throws -> HabitAdherence {
    guard let last = lorvexDate(end) else { return HabitAdherence(completed: 0, expected: 0) }
    var cutoffDay = IsoDate.dayNumber(last.ymd) - 29
    if case .timesPerWeek = cadence {
      // The week the window opens in is charged its whole quota, so the
      // check-ins from its first days count as well.
      cutoffDay -= WeekDay.from(date: LorvexDate(ymd: IsoDate.ymdFromDayNumber(cutoffDay))).rawValue
    }
    let cutoff = IsoDate.ymdFromDayNumber(cutoffDay).canonicalString
    var start = cutoff
    if let createdAt, let timestamp = SyncTimestamp.parse(createdAt) {
      let created = try WorkflowTimezone.ymdForConn(db, instant: timestamp.date)
      start = max(cutoff, min(created, end))
    }

    // One row per civil date in the window. Give partial credit up to
    // the daily goal. A higher historical count stays in the lifetime total
    // after the goal changes but cannot pay for a different missed day.
    let rows = try Row.fetchCursor(
      db,
      sql: """
        SELECT completed_date, value FROM habit_completions
        WHERE habit_id = ? AND completed_date BETWEEN ? AND ? AND value > 0
        """,
      arguments: [habitId, cutoff, end])
    var completed = 0.0
    while let row = try rows.next() {
      let key: String = row["completed_date"]
      guard let day = lorvexDate(key), isHabitScheduledOnDay(cadence, day) else { continue }
      start = min(start, key)
      let value: Int64 = row["value"]
      completed += Double(min(value, max(1, targetCount)))
    }
    let excused = try habitExcusedDates(
      db, habitId: habitId, cadence: cadence, from: start, through: end
    ).compactMap { lorvexDate($0) }
    let expected = habitScheduledOccurrencesDue(
      cadence, targetCount: targetCount, from: lorvexDate(start) ?? last, to: last, excused: excused)
    return HabitAdherence(completed: completed, expected: expected)
  }

  static func lorvexDate(_ ymd: String) -> LorvexDate? {
    if case .success(let d) = LorvexDate.parse(ymd) { return d }
    return nil
  }
}
