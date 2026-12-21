import LorvexCore

extension MobileStore {
  public struct HabitDetail: Equatable, Sendable {
    public var completions: HabitCompletionsSnapshot
    public var stats: HabitStats
    public var reminderPolicies: [HabitReminderPolicy]

    /// Only omit the history panels when the entire daily window is
    /// today's untouched target. A real zero across earlier days matters.
    func isFirstDailyCheckIn(for habit: LorvexHabit) -> Bool {
      guard habit.frequencyType == "daily", habit.id == stats.habitID, habit.id == completions.habitID,
        let adherence = stats.adherence30d, adherence.due == Double(habit.targetCount)
      else { return false }
      return habit.totalCompletions == 0 && habit.completionsToday == 0 && !habit.isSkipped
        && stats.totalCompletions == 0 && stats.recentSkips.isEmpty && completions.completions.isEmpty
    }

    public init(
      completions: HabitCompletionsSnapshot,
      stats: HabitStats,
      reminderPolicies: [HabitReminderPolicy]
    ) {
      self.completions = completions
      self.stats = stats
      self.reminderPolicies = reminderPolicies
    }
  }

  public func habitDetail(for id: LorvexHabit.ID) -> HabitDetail? {
    habitDetailsByID[id]
  }
}
