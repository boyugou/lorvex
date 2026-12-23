import AppIntents
import Foundation
import LorvexCore

struct ReadLorvexHabitCompletionsIntent: LorvexAuthenticatedIntent {
  static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication
  static let title: LocalizedStringResource = LocalizedStringResource(
    "system.habit.completions.read.title", defaultValue: "Read Lorvex Habit Completions", table: "Localizable",
    bundle: SystemL10n.bundle)
  static let description = IntentDescription(
    LocalizedStringResource(
      "system.habit.completions.read.description", defaultValue: "Read Lorvex habit completion history.",
      table: "Localizable", bundle: SystemL10n.bundle))

  @Parameter(
    title: LocalizedStringResource(
      "system.habit.parameter.habit", defaultValue: "Habit", table: "Localizable", bundle: SystemL10n.bundle))
  var habit: LorvexHabitEntity

  @Parameter(
    title: LocalizedStringResource(
      "system.calendar.parameter.from", defaultValue: "From", table: "Localizable", bundle: SystemL10n.bundle),
    kind: .date)
  var from: Date?

  @Parameter(
    title: LocalizedStringResource(
      "system.calendar.parameter.to", defaultValue: "To", table: "Localizable", bundle: SystemL10n.bundle),
    kind: .date)
  var to: Date?

  init() {
    habit = LorvexHabitEntity(id: "", name: "", completionsToday: 0, targetCount: 0)
    from = nil
    to = nil
  }

  init(habit: LorvexHabitEntity, from: Date? = nil, to: Date? = nil) {
    self.habit = habit
    self.from = from
    self.to = to
  }

  /// Returns the days the habit was done, each as the start of that day in
  /// the device's time zone.
  func perform() async throws -> some IntentResult & ReturnsValue<[Date]> & ProvidesDialog {
    let range = IntentDateText.dayRange(from: from, to: to)
    let snapshot = try await LorvexTaskIntentRunner.readHabitCompletions(
      id: habit.id,
      from: range.from,
      to: range.to
    )
    let count = snapshot.completions.count
    return .result(
      value: Self.days(snapshot.completions.map(\.completedDate)),
      dialog: IntentDialog(
        LocalizedStringResource(
          "system.habit.completions.read.dialog_count",
          defaultValue: "\(habit.name) has \(count) completions.",
          table: "Localizable", bundle: SystemL10n.bundle)))
  }

  /// Each `yyyy-MM-dd` day key as midnight of that day in `timeZone`, so
  /// Shortcuts shows the same day the habit was done; keys that do not parse
  /// are left out. The keys are Gregorian, whatever calendar the device shows.
  static func days(_ dayKeys: [String], timeZone: TimeZone = .current) -> [Date] {
    dayKeys.compactMap { PlannedDayBridge.displayDate(forLogicalDay: $0, timeZone: timeZone) }
  }
}
