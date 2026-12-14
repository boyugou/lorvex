import Foundation
import LorvexCore
import Observation

/// Holds runtime state for the habits domain: the loaded habit catalog and a
/// per-habit detail cache (completion history + stats) keyed by habit ID for
/// expanded rows. A habit form's fields are its own ``HabitDraft``.
@MainActor
@Observable
final class AppStoreHabitsStorage {
  var pendingDayEdits: Set<LorvexHabit.ID> = []
  var habits: HabitCatalogSnapshot?
  /// Archived habits, loaded on demand for the restore surface. Empty until the
  /// habits workspace appears (kept separate from the active `habits` catalog).
  var archivedHabits: [LorvexHabit] = []
  /// True once the archived habits have been read. From then on a full refresh
  /// and the habits reload of an inbound sync re-read them too, so a change made
  /// elsewhere reaches the restore section. Until then the list stays unread.
  var archivedHabitsLoaded = false
  var detailsByHabitID: [LorvexHabit.ID: AppStore.HabitDetail] = [:]
  /// The number of the latest detail read started for each habit, from a counter that never
  /// repeats. A read adopts its result only while it is still the latest one for its habit, so a
  /// read that began before a write cannot replace the detail a later read already loaded, and
  /// a reset drops the reads still in flight.
  var latestDetailRead: [LorvexHabit.ID: Int] = [:]
  var detailReadSerial = 0
  /// Real per-habit stats (streak, rate, recent completions) for the cards —
  /// loaded from the core so cards never show estimated/fabricated values.
  var habitStatsByID: [LorvexHabit.ID: HabitStats] = [:]
  /// The habit whose inspector should put the cursor in its name field: set
  /// by a habit card's Edit command, cleared by the inspector once focused.
  var habitNameFocusRequest: LorvexHabit.ID?

  func reset() {
    habits = nil
    archivedHabits = []
    archivedHabitsLoaded = false
    detailsByHabitID = [:]
    latestDetailRead = [:]
    habitStatsByID = [:]
    habitNameFocusRequest = nil
  }
}
