import Foundation
import LorvexCore

/// The form of a New Habit sheet, or of the habit inspector's Repeat editor:
/// the habit's name, encouragement, appearance, rhythm, milestone goal and
/// reminder times as they are being chosen.
///
/// Each sheet or editor owns its own draft, so a New Habit sheet in one
/// window and a Repeat editor in another never write into each other's
/// fields, and a sheet that saved keeps drawing what it saved while it slides
/// away. The store reads a draft only when it saves one
/// (``AppStore/createHabit(from:)``, ``AppStore/saveHabitRhythm(from:)``).
/// Weekdays are Monday-first raw values (0 = Mon … 6 = Sun) throughout.
@MainActor
@Observable
final class HabitDraft: Identifiable {
  let id = UUID()
  var name = ""
  /// The encouraging line shown on the habit (stored as its `cue`).
  var cue = ""
  /// The check-ins that complete a day, as field text; see
  /// ``parsedTargetCount``.
  var targetCountText = "1"
  /// The optional milestone goal ("celebrate at N"), as field text. Empty
  /// means no goal; see ``parsedMilestoneTarget``.
  var milestoneTargetText = ""
  var cadenceMode: HabitCadenceMode = .daily
  /// The days of a `weekly` habit. Kept non-empty by the picker.
  var weekdays: Set<Int> = [0, 2, 4]
  /// The count of a `timesPerWeek` habit (1…7).
  var timesPerWeek = 3
  /// The day of the month (1…31) a `monthly` habit is due.
  var dayOfMonth = 1
  /// SF Symbol name; nil uses the default glyph.
  var icon: String?
  /// `#RRGGBB` hex; nil uses the per-habit auto hue.
  var color: String?
  /// Reminder times ("HH:mm") to arm when the habit is created, each as an
  /// enabled reminder policy.
  var reminderTimes: [String] = []
  /// The habit whose rhythm the Repeat editor is changing; nil for a new
  /// habit.
  let rhythmHabit: LorvexHabit?
  /// An assistant can give a rhythm by the week or the month a count per day, which the forms do not
  /// offer. The editor of such a habit shows the count in every rhythm, so a save keeps it.
  private let hasCountInEveryRhythm: Bool
  /// How far the draft's save has come. The store creates a habit from a
  /// draft only while it is `.editing`; a failed create returns it there.
  var saveState = DraftSaveState.editing

  /// An empty draft for a new habit: daily, once a day.
  init() {
    rhythmHabit = nil
    hasCountInEveryRhythm = false
  }

  /// A draft holding `habit`'s rhythm (its cadence and per-day count), for
  /// the inspector's Repeat editor. The other fields keep their defaults.
  init(rhythmOf habit: LorvexHabit) {
    rhythmHabit = habit
    hasCountInEveryRhythm = habit.countsPerDayBesideItsPeriod
    targetCountText = "\(habit.targetCount)"
    switch habit.frequencyType {
    case "weekly":
      // A weekly habit with no pinned days is every day.
      if let days = habit.weekdays, !days.isEmpty {
        cadenceMode = .weekly
        weekdays = Set(days)
      }
    case "times_per_week":
      cadenceMode = .timesPerWeek
      timesPerWeek = min(max(habit.perPeriodTarget ?? Int(habit.targetCount), 1), 7)
    case "monthly":
      cadenceMode = .monthly
      dayOfMonth = min(max(habit.dayOfMonth ?? 1, 1), 31)
    default:
      break
    }
  }

  var trimmedName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }

  /// Whether Cancel would lose the name or encouragement of a new habit.
  var holdsWriting: Bool {
    !trimmedName.isEmpty || !cue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
  }

  /// The per-day count, or nil when the field is not a positive integer.
  var parsedTargetCount: Int? {
    guard let value = LorvexNumberInput.integer(from: targetCountText), value > 0 else { return nil }
    return value
  }

  /// Whether the chosen rhythm shows and uses the per-day count. "Times a
  /// week" owns its count in its own stepper, and monthly is one check-in on a
  /// chosen day, unless the habit came with a count of its own.
  var countsPerDay: Bool {
    hasCountInEveryRhythm || (cadenceMode != .timesPerWeek && cadenceMode != .monthly)
  }

  /// Whether an invalid per-day count blocks the save. A rhythm without one
  /// pins it to 1, so a stale invalid value there blocks nothing.
  var targetCountBlocksConfirm: Bool { countsPerDay && parsedTargetCount == nil }

  /// The milestone goal: a positive integer, or nil when the field is empty
  /// or not a positive number (the goal is optional, so either means none).
  var parsedMilestoneTarget: Int? {
    guard let value = LorvexNumberInput.integer(from: milestoneTargetText), value > 0 else { return nil }
    return value
  }

  /// The chosen rhythm as the core takes it: a typed cadence and the per-day
  /// `targetCount`, which is 1 unless the rhythm ``countsPerDay``. An empty
  /// weekday set is every day.
  func cadenceInput() -> (cadence: HabitCadenceInput, targetCount: Int) {
    let target = countsPerDay ? parsedTargetCount ?? 1 : 1
    switch cadenceMode {
    case .weekly:
      let days = weekdays.filter { (0...6).contains($0) }.sorted()
      guard !days.isEmpty else {
        return (HabitCadenceInput(frequencyType: "daily"), target)
      }
      return (HabitCadenceInput(frequencyType: "weekly", weekdays: days), target)
    case .timesPerWeek:
      return (HabitCadenceInput(frequencyType: "times_per_week", perPeriodTarget: min(max(timesPerWeek, 1), 7)), target)
    case .monthly:
      return (HabitCadenceInput(frequencyType: "monthly", dayOfMonth: min(max(dayOfMonth, 1), 31)), target)
    case .daily:
      return (HabitCadenceInput(frequencyType: "daily"), target)
    }
  }
}

/// The cadence a habit form has selected. Distinct from the
/// `HabitCadenceInput.frequencyType` wire string (`"daily"` / `"weekly"` /
/// `"times_per_week"` / `"monthly"`): this is the editor's selection, mapped
/// to the wire string by ``HabitDraft/cadenceInput()``.
enum HabitCadenceMode: String, CaseIterable, Sendable {
  case daily
  case weekly
  case timesPerWeek
  case monthly
}
