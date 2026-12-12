/// Each habit contributes once to the period its check-in ring measures.
/// A skipped day excuses a day target, while a longer plan still has a
/// standing based on its other days. Never combine day and week totals.
public struct HabitCatalogProgress: Equatable, Sendable {
  public struct Bucket: Equatable, Sendable {
    public let period: HabitRhythmStrip.Granularity
    public let completed: Int
    public let total: Int

    public init(period: HabitRhythmStrip.Granularity, completed: Int, total: Int) {
      self.period = period
      self.completed = completed
      self.total = total
    }
  }

  public let buckets: [Bucket]

  public init(habits: [LorvexHabit]) {
    var counts: [HabitRhythmStrip.Granularity: (completed: Int, total: Int)] = [:]
    for habit in habits where !habit.archived && !HabitPeriodProgress.isSetAside(habit) {
      let period = HabitPeriodProgress.period(for: habit)
      var entry = counts[period] ?? (0, 0)
      entry.total += 1
      if HabitPeriodProgress.current(habit: habit).isComplete { entry.completed += 1 }
      counts[period] = entry
    }
    buckets = [HabitRhythmStrip.Granularity.day, .week, .month].compactMap { period in
      guard let entry = counts[period] else { return nil }
      return Bucket(period: period, completed: entry.completed, total: entry.total)
    }
  }
}
