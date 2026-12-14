import LorvexCore

extension AppStore {
  var habits: HabitCatalogSnapshot? {
    get { habitsStorage.habits }
    set { habitsStorage.habits = newValue }
  }

  /// The active habits in synced `position` order, as the core returns them.
  var orderedHabits: [LorvexHabit] {
    habits?.habits ?? []
  }











  /// The habit whose inspector should put the cursor in its name field: set
  /// by a habit card's Edit command, cleared by the inspector once focused.
  var habitNameFocusRequest: LorvexHabit.ID? {
    get { habitsStorage.habitNameFocusRequest }
    set { habitsStorage.habitNameFocusRequest = newValue }
  }


  /// Cached completion history + stats for a single habit, used by the habit
  /// heatmap. Composed from the `getHabitCompletions` and `getHabitStats`
  /// servicing reads.
  struct HabitDetail: Equatable, Sendable {
    var completions: HabitCompletionsSnapshot
    var stats: HabitStats
    /// Reminder policies for the habit; drives the detail's reminder chips.
    var reminderPolicies: [HabitReminderPolicy] = []
  }

  /// Detail (completion history + stats) for `id`, or `nil` until loaded via
  /// `loadHabitDetail(id:)`.
  func habitDetail(for id: LorvexHabit.ID) -> HabitDetail? {
    habitsStorage.detailsByHabitID[id]
  }
}
