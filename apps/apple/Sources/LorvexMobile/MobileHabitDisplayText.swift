import Foundation
import LorvexCore

/// Display strings for the mobile habit surfaces, routed through `MobileL10n`
/// so lookups reach the LorvexMobile catalog: how a habit repeats, and the
/// milestone vocabulary. Mirrors the macOS `HabitDisplayText` so both
/// platforms label the same rhythm and standing identically.
enum MobileHabitDisplayText {
  /// How a habit repeats, as the habit detail's facts line reads it: "Daily",
  /// "6 times a day", "Mon, Wed, Fri", "Mon, Wed, Fri · 2 times a day", "3
  /// times a week", "3 times a week · 2 times a day", "Monthly on day 15", or "Custom". A weekly habit on all
  /// seven days, or on none, reads as daily. Weekdays are stored Monday-first
  /// (0 = Mon … 6 = Sun) and listed from the first day of the user's week.
  /// Mirrors the macOS `HabitDisplayText.repeatSummary`.
  static func repeatSummary(_ habit: LorvexHabit) -> String {
    let count = max(habit.targetCount, 1)
    switch habit.frequencyType {
    case "times_per_week":
      let rhythm = String(
        localized: "habit_detail.repeat.times_per_week",
        defaultValue: "\(habit.perPeriodTarget ?? count) times a week",
        table: "Localizable", bundle: MobileL10n.bundle)
      return habit.perPeriodTarget == nil ? rhythm : summary(rhythm, count: count)
    case "monthly":
      return summary(
        String(
          localized: "habit_detail.repeat.monthly",
          defaultValue: "Monthly on day \(habit.dayOfMonth ?? 1)",
          table: "Localizable", bundle: MobileL10n.bundle), count: count)
    case "weekly":
      if let days = weekdaySummary(habit.weekdays) { return summary(days, count: count) }
      return dailySummary(count: count)
    case "custom":
      return String(
        localized: "habits.frequency.custom", defaultValue: "Custom", table: "Localizable",
        bundle: MobileL10n.bundle)
    default:
      return dailySummary(count: count)
    }
  }

  /// A rhythm with the check-ins that complete one of its days, when it takes more than one.
  private static func summary(_ rhythm: String, count: Int) -> String {
    guard count > 1 else { return rhythm }
    return String(
      localized: "habit_detail.repeat.days_count",
      defaultValue: "\(rhythm) · \(count) times a day",
      table: "Localizable", bundle: MobileL10n.bundle)
  }

  private static func dailySummary(count: Int) -> String {
    guard count > 1 else {
      return String(
        localized: "habits.frequency.daily", defaultValue: "Daily", table: "Localizable",
        bundle: MobileL10n.bundle)
    }
    return String(
      localized: "habit_detail.repeat.daily_count", defaultValue: "\(count) times a day",
      table: "Localizable", bundle: MobileL10n.bundle)
  }

  /// A weekday set (Monday-first 0=Mon … 6=Sun) named as a task's repeat names
  /// its weekdays ("Mon, Wed, Fri", from the first day of the user's week);
  /// `nil` when the set is empty, absent, or all seven days.
  private static func weekdaySummary(_ weekdays: [Int]?) -> String? {
    guard let indices = weekdays.map({ Set($0.filter { (0...6).contains($0) }) }), !indices.isEmpty,
      indices.count < 7
    else {
      return nil
    }
    return LorvexRecurrenceWeekdays.summary(mondayFirst: Array(indices))
  }

  /// A milestone-metric value as a labeled phrase, per metric and cadence:
  /// "12-day streak" / "3-week streak" / "6-month streak" for the streak
  /// cadences, "18 completions" for the cumulative cadences. A zero reading,
  /// which a habit with a milestone goal shows before its first streak or
  /// completion, reads "No streak yet" / "No completions yet". The same phrase
  /// names a rung ("Next milestone: 14-day streak"), and a rung is never zero.
  /// `metric` is the `HabitMilestoneInfo.metric` wire string (`"streak"` /
  /// `"count"`); `frequencyType` selects the streak unit.
  static func milestoneValueLabel(metric: String, value: Int, frequencyType: String) -> String {
    guard metric == "streak" else {
      if value == 0 {
        return String(
          localized: "habits.milestone.value.count_none", defaultValue: "No completions yet",
          table: "Localizable", bundle: MobileL10n.bundle)
      }
      return String(
        localized: "habits.milestone.value.count", defaultValue: "\(value) completions",
        table: "Localizable", bundle: MobileL10n.bundle)
    }
    if value == 0 {
      return String(
        localized: "habits.milestone.value.streak_none", defaultValue: "No streak yet",
        table: "Localizable", bundle: MobileL10n.bundle)
    }
    switch frequencyType {
    case "monthly":
      return String(
        localized: "habits.milestone.value.streak_months", defaultValue: "\(value)-month streak",
        table: "Localizable", bundle: MobileL10n.bundle)
    case "weekly", "times_per_week", "custom":
      return String(
        localized: "habits.milestone.value.streak_weeks", defaultValue: "\(value)-week streak",
        table: "Localizable", bundle: MobileL10n.bundle)
    default:
      return String(
        localized: "habits.milestone.value.streak_days", defaultValue: "\(value)-day streak",
        table: "Localizable", bundle: MobileL10n.bundle)
    }
  }

  /// The next milestone as a short phrase in the reading's own unit, for a
  /// habit row that shows the reading beside it: "Next at 14 days", "Next at 4
  /// weeks", "Next at 3 months", "Next at 50 completions". The unit keeps the
  /// number from reading as a bare count. `next` is
  /// `HabitMilestoneInfo.nextMilestone`; `metric` and `frequencyType` select
  /// the unit as in ``milestoneValueLabel(metric:value:frequencyType:)``.
  static func milestoneNextLabel(metric: String, next: Int, frequencyType: String) -> String {
    guard metric == "streak" else {
      return String(
        localized: "habits.milestone.next.count", defaultValue: "Next at \(next) completions",
        table: "Localizable", bundle: MobileL10n.bundle)
    }
    switch frequencyType {
    case "monthly":
      return String(
        localized: "habits.milestone.next.months", defaultValue: "Next at \(next) months",
        table: "Localizable", bundle: MobileL10n.bundle)
    case "weekly", "times_per_week", "custom":
      return String(
        localized: "habits.milestone.next.weeks", defaultValue: "Next at \(next) weeks",
        table: "Localizable", bundle: MobileL10n.bundle)
    default:
      return String(
        localized: "habits.milestone.next.days", defaultValue: "Next at \(next) days",
        table: "Localizable", bundle: MobileL10n.bundle)
    }
  }

  /// The celebratory one-line subtitle for a reached milestone: the crossed
  /// value labeled per metric plus the habit name, e.g. "7-day streak · Morning
  /// meditation". `milestone` is the crossed value.
  static func milestoneReachedSubtitle(
    milestone: Int, metric: String, frequencyType: String, habitName: String
  ) -> String {
    let phrase = milestoneValueLabel(metric: metric, value: milestone, frequencyType: frequencyType)
    return String(
      format: String(
        localized: "habits.milestone.reached_subtitle", defaultValue: "%1$@ · %2$@", table: "Localizable",
        bundle: MobileL10n.bundle),
      phrase, habitName)
  }

  /// Cadence-aware hint for the optional milestone-goal field, as the Mac words
  /// it: a streak length in days for a daily habit, in weeks for one on chosen
  /// weekdays (its streak counts weeks), and a completion count for the
  /// cumulative cadences (times-a-week / monthly). Each notes that the habit
  /// does not stop at the goal — a milestone is a celebration, not an end.
  static func milestoneGoalHint(frequencyType: String) -> String {
    switch frequencyType {
    case "times_per_week", "monthly":
      return String(
        localized: "habits.sheet.field.milestone_goal_hint_count",
        defaultValue: "Total completions, like 50. The habit keeps going.", table: "Localizable",
        bundle: MobileL10n.bundle)
    case "weekly":
      return String(
        localized: "habits.sheet.field.milestone_goal_hint_streak_weeks",
        defaultValue: "Streak length in weeks, like 8. The habit keeps going.", table: "Localizable",
        bundle: MobileL10n.bundle)
    default:
      return String(
        localized: "habits.sheet.field.milestone_goal_hint_streak",
        defaultValue: "Streak length in days, like 30. The habit keeps going.", table: "Localizable",
        bundle: MobileL10n.bundle)
    }
  }
}
