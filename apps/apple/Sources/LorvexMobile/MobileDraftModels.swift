import Foundation
import LorvexCore

public struct MobileCaptureDraft: Equatable, Sendable {
  public var keepsOriginalTitle = false
  public var title: String {
    didSet {
      guard title != oldValue else { return }
      exampleTitle = nil
      if title.isEmpty { keepsOriginalTitle = false }
      savedCorrections = .init()
      if usesNotes || corrections != .init() {
        let count = CaptureTitleParser.titles(from: title).count
        // Deleting the body still leaves a single title with its chosen day and list.
        if count <= 1 { usesNotes = false }
        if count != 1 && !usesNotes { corrections = .init() }
      }
    }
  }
  public var notes: String
  // A correction to the first line must never apply to every task in a batch.
  // Keep it while comparing modes on unchanged text.
  private var savedCorrections = LorvexCaptureCorrections()
  private var usesNotes = false
  var asOneTask: Bool {
    get { usesNotes }
    set {
      guard newValue != usesNotes else { return }
      usesNotes = newValue
      swap(&corrections, &savedCorrections)
    }
  }
  var corrections = LorvexCaptureCorrections()
  /// The list selected in the sheet, or nil for the workspace default. A list named in a
  /// parsed title applies to that line.
  var defaultListID: LorvexList.ID?
  /// UTC midnight for the chosen calendar day. A retained draft keeps the
  /// same day even if the planner crosses midnight while it is open.
  var defaultPlannedDate: Date?
  var defaultDueDate: Date?
  // An untouched Today shortcut should be as easy to dismiss as the
  // blank Inbox sheet. A day explicitly chosen by the user is an edit.
  private var suggestedDay: Date?

  // Compare with the exact string offered at presentation, even if the
  // language changes. A user typing identical words is still writing a draft.
  private var exampleTitle: String?

  static var example: Self {
    let line = String(
      localized: "tasks.empty.example", defaultValue: "Read tomorrow 20 min",
      table: "Localizable", bundle: MobileL10n.bundle)
    return Self(example: line)
  }

  private init(example: String) {
    self.init(title: example)
    exampleTitle = example
  }

  var isUntouchedExample: Bool {
    guard let exampleTitle else { return false }
    return self == Self(example: exampleTitle)
  }

  var requiresDiscardConfirmation: Bool { hasContent && !isUntouchedExample }

  var isEmptyTodayCapture: Bool { suggestedDay != nil && !hasContent }

  init(forToday day: Date) {
    self.init()
    suggestedDay = day
    defaultPlannedDate = day
  }

  public init(title: String = "", notes: String = "") {
    self.title = title
    self.notes = notes
  }

  public var trimmedTitle: String {
    title.trimmingCharacters(in: .whitespacesAndNewlines)
  }

  public var canSubmit: Bool {
    !trimmedTitle.isEmpty
  }

  var hasContent: Bool {
    canSubmit || notes.trimmedNilIfEmpty != nil
      || defaultDueDate != nil || (defaultPlannedDate != nil && defaultPlannedDate != suggestedDay)
  }

  public var parsedTitles: [String] {
    plan.titles
  }

  /// Derive both the preview and the write without replacing either editor's text.
  var plan: MobileCapturePlan {
    let lines = CaptureTitleParser.titles(from: title)
    guard asOneTask, lines.count > 1 else {
      return MobileCapturePlan(titles: lines, body: nil, notes: notes)
    }
    let source = title.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
    let content = source.indices.filter { !source[$0].allSatisfy(\.isWhitespace) }
    guard content.count > 1, let last = content.last else {
      return MobileCapturePlan(titles: lines, body: nil, notes: notes)
    }
    let body = String(title[source[content[1]].startIndex..<source[last].endIndex])
    let combined = notes.trimmedNilIfEmpty == nil ? body : body + "\n\n" + notes
    return MobileCapturePlan(titles: [lines[0]], body: body, notes: combined)
  }
}

struct MobileCapturePlan {
  let titles: [String]
  let body: String?
  let notes: String

  var offersChoice: Bool { titles.count > 1 || body != nil }
}

public struct MobileListDraft: Equatable, Sendable {
  public var name: String
  public var description: String
  /// Lorvex hex color (e.g. "#34C759"); nil falls back to the accent.
  public var color: String?
  /// SF Symbol name; nil falls back to a folder.
  public var icon: String?
  /// The draft as ``init(list:)`` filled it; nil for a draft of a new list.
  /// Saving an edit writes only the fields that differ from it, so a field
  /// another writer changed while the sheet was open keeps that change. With
  /// no baseline every field is written.
  private(set) var baseline: Baseline?

  /// The edited list's stored name and its draft fields as the editor opened
  /// with them, text trimmed.
  struct Baseline: Equatable, Sendable {
    let storedName: String
    let name: String
    let description: String
    let color: String?
    let icon: String?
  }

  public init(
    name: String = "", description: String = "", color: String? = nil, icon: String? = nil
  ) {
    self.name = name
    self.description = description
    self.color = color
    self.icon = icon
  }

  /// A draft of `list` as its editor shows it, starting from the list's shown
  /// name (``LorvexList/displayName``).
  public init(list: LorvexList) {
    self.name = list.displayName
    self.description = list.description ?? ""
    self.color = list.color
    self.icon = list.icon
    self.baseline = Baseline(
      storedName: list.name, name: trimmedName, description: trimmedDescription, color: color,
      icon: icon)
  }

  public var trimmedName: String {
    name.trimmingCharacters(in: .whitespacesAndNewlines)
  }

  public var trimmedDescription: String {
    description.trimmingCharacters(in: .whitespacesAndNewlines)
  }

  public var canSubmit: Bool {
    !trimmedName.isEmpty
  }

  /// Whether the draft holds an edit that dismissing its sheet would lose: a
  /// field that differs, text trimmed, from the draft as the sheet opened,
  /// which is the edited list's ``baseline`` or, for a new list, an empty
  /// draft.
  public var hasUnsavedChanges: Bool {
    let opened =
      baseline ?? Baseline(storedName: "", name: "", description: "", color: nil, icon: nil)
    return trimmedName != opened.name || trimmedDescription != opened.description
      || color != opened.color || icon != opened.icon
  }

  /// Cancel leaves a changed icon or color in one tap and asks before losing a
  /// changed name or description.
  var requiresDiscardConfirmation: Bool {
    trimmedName != baseline?.name ?? "" || trimmedDescription != baseline?.description ?? ""
  }
}

/// The top-level rhythm segment shown in the habit cadence editor. Projects the
/// four wire cadences onto three segments: `weekly` covers both weekday-pinned
/// ("weekly") and count-per-week ("times_per_week") styles, disambiguated by
/// ``MobileHabitWeeklyStyle``.
public enum MobileHabitCadenceMode: String, CaseIterable, Sendable {
  case daily
  case weekly
  case monthly
}

/// The weekly sub-style: pin to specific weekdays, or a target count of any days
/// per week.
public enum MobileHabitWeeklyStyle: String, CaseIterable, Sendable {
  case specificDays
  case timesPerWeek
}

public struct MobileHabitDraft: Equatable, Sendable {
  public var name: String
  /// The product concept is an *encouragement* — a motivating line, not a
  /// when-to-do cue. Stored in the Apple schema's `cue` column (cross-surface
  /// contract); only the Apple-facing label + intent are "encouragement".
  public var cue: String
  public var targetCountText: String
  /// The optional milestone goal as typed text: a positive integer sets the
  /// goal, an empty / non-positive field means "no goal" (an optional personal
  /// target the habit continues past). Parsed by ``milestoneTarget``.
  public var milestoneTargetText: String
  public var color: String?
  public var icon: String?
  // Cadence editor state. `cadenceInput` assembles these into the typed
  // `HabitCadenceInput` the core's create/update habit calls take; `init(habit:)`
  // maps a stored habit's flat cadence fields back onto them.
  public var cadenceMode: MobileHabitCadenceMode
  public var weeklyStyle: MobileHabitWeeklyStyle
  /// Selected weekdays for the weekly-specific-days cadence, Monday-first
  /// (0=Mon … 6=Sun).
  public var weekdays: Set<Int>
  public var timesPerWeek: Int
  public var dayOfMonth: Int
  /// An assistant can give a rhythm by the week or the month a count per day, which the forms do not
  /// offer. The editor of such a habit shows the count in every rhythm, so a save keeps it.
  private var hasCountInEveryRhythm = false
  /// What the draft saved as when ``init(habit:)`` filled it; nil for a draft
  /// of a new habit. Saving an edit writes only the fields that differ from it,
  /// so a field another writer changed while the sheet was open keeps that
  /// change. With no baseline every field is written.
  private(set) var baseline: Baseline?

  /// The values a save would have written from the draft as the editor opened:
  /// the trimmed text, the appearance, the resolved per-day count, the
  /// assembled cadence, and the milestone goal.
  struct Baseline: Equatable, Sendable {
    let name: String
    let cue: String
    let color: String?
    let icon: String?
    let targetCount: Int?
    let cadence: HabitCadenceInput
    let milestoneTarget: Int?
  }

  public init(
    name: String = "", cue: String = "", targetCountText: String = LorvexNumberInput.text(for: 1),
    milestoneTargetText: String = "", color: String? = nil, icon: String? = nil,
    cadenceMode: MobileHabitCadenceMode = .daily,
    weeklyStyle: MobileHabitWeeklyStyle = .specificDays,
    weekdays: Set<Int> = [0, 1, 2, 3, 4, 5, 6],
    timesPerWeek: Int = 3,
    dayOfMonth: Int = 1
  ) {
    self.name = name
    self.cue = cue
    self.targetCountText = targetCountText
    self.milestoneTargetText = milestoneTargetText
    self.color = color
    self.icon = icon
    self.cadenceMode = cadenceMode
    self.weeklyStyle = weeklyStyle
    self.weekdays = weekdays
    self.timesPerWeek = timesPerWeek
    self.dayOfMonth = dayOfMonth
  }

  public init(habit: LorvexHabit) {
    self.name = habit.name
    self.cue = habit.cue ?? ""
    self.targetCountText = LorvexNumberInput.text(for: habit.targetCount)
    self.hasCountInEveryRhythm = habit.countsPerDayBesideItsPeriod
    self.milestoneTargetText = habit.milestoneTarget.map { LorvexNumberInput.text(for: $0) } ?? ""
    self.color = habit.color
    self.icon = habit.icon
    // Map the stored cadence back onto the editor. A weekly habit with no pinned
    // weekdays is a weekly-every-day, which reads as Daily; an unrecognized type
    // falls back to Daily.
    switch habit.frequencyType {
    case "weekly":
      let days = Set(habit.weekdays ?? [])
      if days.isEmpty {
        self.cadenceMode = .daily
        self.weeklyStyle = .specificDays
        self.weekdays = [0, 1, 2, 3, 4, 5, 6]
      } else {
        self.cadenceMode = .weekly
        self.weeklyStyle = .specificDays
        self.weekdays = days
      }
      self.timesPerWeek = 3
      self.dayOfMonth = 1
    case "times_per_week":
      self.cadenceMode = .weekly
      self.weeklyStyle = .timesPerWeek
      self.weekdays = [0, 1, 2, 3, 4, 5, 6]
      self.timesPerWeek = max(1, min(7, habit.perPeriodTarget ?? 3))
      self.dayOfMonth = 1
    case "monthly":
      self.cadenceMode = .monthly
      self.weeklyStyle = .specificDays
      self.weekdays = [0, 1, 2, 3, 4, 5, 6]
      self.timesPerWeek = 3
      self.dayOfMonth = max(1, min(31, habit.dayOfMonth ?? 1))
    default:
      self.cadenceMode = .daily
      self.weeklyStyle = .specificDays
      self.weekdays = [0, 1, 2, 3, 4, 5, 6]
      self.timesPerWeek = 3
      self.dayOfMonth = 1
    }
    self.baseline = savedValues
  }

  /// The values a save of the draft as it stands would write, in the shape of
  /// its ``baseline``.
  private var savedValues: Baseline {
    Baseline(
      name: trimmedName, cue: trimmedCue, color: color, icon: icon,
      targetCount: resolvedTargetCount, cadence: cadenceInput, milestoneTarget: milestoneTarget)
  }

  /// Whether the draft holds an edit that dismissing its sheet would lose: a
  /// save would write values other than the draft's as the sheet opened, which
  /// are the edited habit's ``baseline`` or, for a new habit, an empty
  /// draft's. A control whose value a save ignores, such as the weekdays
  /// while the cadence is daily, changes nothing.
  public var hasUnsavedChanges: Bool {
    savedValues != (baseline ?? MobileHabitDraft().savedValues)
  }

  /// Cancel leaves a changed rhythm, goal or appearance in one tap and asks
  /// before losing a changed name or encouragement.
  var requiresDiscardConfirmation: Bool {
    trimmedName != (baseline?.name ?? "") || trimmedCue != (baseline?.cue ?? "")
  }

  /// The wire `frequency_type` the current editor selections resolve to — used
  /// to key the milestone-goal hint (streak vs. count) to the chosen cadence.
  public var frequencyType: String {
    switch cadenceMode {
    case .daily: return "daily"
    case .weekly: return weeklyStyle == .timesPerWeek ? "times_per_week" : "weekly"
    case .monthly: return "monthly"
    }
  }

  /// Whether a per-day target field applies. The count-per-week and monthly
  /// cadences carry their goal in the cadence itself (a fixed one-per-day
  /// target), so the per-day field is hidden and the saved target is forced to 1,
  /// unless the habit came with a count of its own.
  public var showsPerDayTarget: Bool {
    hasCountInEveryRhythm || frequencyType == "daily" || frequencyType == "weekly"
  }

  /// The `target_count` to persist: the typed per-day goal where the form shows
  /// it, or 1.
  public var resolvedTargetCount: Int? {
    guard showsPerDayTarget else { return 1 }
    return targetCount
  }

  /// The typed cadence to persist, assembled from the editor selections. An
  /// empty weekly weekday set is normalized to every-day by the core.
  public var cadenceInput: HabitCadenceInput {
    switch cadenceMode {
    case .daily:
      return .daily
    case .weekly:
      switch weeklyStyle {
      case .specificDays:
        return HabitCadenceInput(
          frequencyType: "weekly",
          weekdays: weekdays.isEmpty ? nil : weekdays.sorted())
      case .timesPerWeek:
        return HabitCadenceInput(
          frequencyType: "times_per_week", perPeriodTarget: max(1, min(7, timesPerWeek)))
      }
    case .monthly:
      return HabitCadenceInput(frequencyType: "monthly", dayOfMonth: max(1, min(31, dayOfMonth)))
    }
  }

  public var trimmedName: String {
    name.trimmingCharacters(in: .whitespacesAndNewlines)
  }

  public var trimmedCue: String {
    cue.trimmingCharacters(in: .whitespacesAndNewlines)
  }

  public var targetCount: Int? {
    LorvexNumberInput.integer(from: targetCountText)
  }

  /// The per-day check-in count the goal stepper edits: ``targetCount`` read
  /// as at least 1 (1 when the text holds no number). Setting it writes the
  /// count back to `targetCountText` in the user's digits, never below 1.
  public var perDayTarget: Int {
    get { max(targetCount ?? 1, 1) }
    set { targetCountText = LorvexNumberInput.text(for: max(newValue, 1)) }
  }

  /// The parsed milestone goal: a positive integer, or nil when the field is
  /// empty or not a positive number (an optional personal goal, so a blank or
  /// invalid field simply means "no goal").
  public var milestoneTarget: Int? {
    guard let value = LorvexNumberInput.integer(from: milestoneTargetText), value > 0 else { return nil }
    return value
  }

  public var canSubmit: Bool {
    guard let count = resolvedTargetCount, count > 0 else { return false }
    return !trimmedName.isEmpty
  }
}
