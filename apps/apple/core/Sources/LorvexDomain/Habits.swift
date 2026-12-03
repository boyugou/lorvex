import Foundation

// MARK: - Frequency type wire tag

/// Closed vocabulary of `habits.frequency_type` wire values
/// (`daily` / `weekly` / `monthly` / `times_per_week`). Matches the schema CHECK
/// constraint on `habits.frequency_type`; the snake_case raw value is the
/// canonical wire form.
///
/// The richer typed primitive is ``HabitCadence``, which carries each cadence's
/// detail (`weekly` weekday set, `monthly` day-of-month, `times_per_week`
/// count) in a dedicated field. `HabitFrequencyType` is the bare rhythm tag.
public enum HabitFrequencyType: String, Sendable, Equatable, Codable, CaseIterable {
  case daily
  case weekly
  case monthly
  case timesPerWeek = "times_per_week"

  /// Stable wire-format token: the canonical `habits.frequency_type` string
  /// (matches the schema CHECK constraint).
  public var wireString: String { rawValue }

  /// Parse a wire-format token. Returns `nil` for any other value so callers
  /// can fall back to a ``ValidationError`` with caller-shaped wording.
  public static func parse(_ value: String) -> HabitFrequencyType? {
    HabitFrequencyType(rawValue: value)
  }
}

// MARK: - WeekDay

/// Three-letter lowercase weekday tag (`mon`..`sun`). Comparable in
/// Monday-first order so `sort()` / `sorted()` yields the canonical
/// Mon..Sun sequence used in cadence JSON payloads.
public enum WeekDay: Int, Sendable, Equatable, Hashable, Comparable, CaseIterable {
  case mon = 0
  case tue = 1
  case wed = 2
  case thu = 3
  case fri = 4
  case sat = 5
  case sun = 6

  public static func < (lhs: WeekDay, rhs: WeekDay) -> Bool {
    lhs.rawValue < rhs.rawValue
  }

  /// Parse a three-letter lowercase wire token. Returns `nil` for any other
  /// input.
  public static func parse(_ value: String) -> WeekDay? {
    switch value {
    case "mon": return .mon
    case "tue": return .tue
    case "wed": return .wed
    case "thu": return .thu
    case "fri": return .fri
    case "sat": return .sat
    case "sun": return .sun
    default: return nil
    }
  }

  /// Stable lowercase three-letter wire token. ``parse(_:)`` accepts every
  /// value returned here, so `parse(weekday.wireString) == weekday` holds
  /// for every variant.
  public var wireString: String {
    switch self {
    case .mon: return "mon"
    case .tue: return "tue"
    case .wed: return "wed"
    case .thu: return "thu"
    case .fri: return "fri"
    case .sat: return "sat"
    case .sun: return "sun"
    }
  }

  /// Derive the weekday of a calendar date in the proleptic Gregorian
  /// calendar (Monday-first).
  public static func from(date: LorvexDate) -> WeekDay {
    // LorvexDate exposes year/month/day; derive weekday via the shared UTC
    // gregorian calendar, then map Foundation's Sunday-first weekday below.
    let cal = IsoDate.calendar
    var comps = DateComponents()
    comps.year = date.ymd.year
    comps.month = date.ymd.month
    comps.day = date.ymd.day
    guard let d = cal.date(from: comps) else {
      return .mon
    }
    // Foundation: Sunday = 1, Monday = 2, ..., Saturday = 7
    let wd = cal.component(.weekday, from: d)
    switch wd {
    case 2: return .mon
    case 3: return .tue
    case 4: return .wed
    case 5: return .thu
    case 6: return .fri
    case 7: return .sat
    case 1: return .sun
    default: return .mon
    }
  }
}

// MARK: - HabitCadence

/// Typed representation of a habit's recurrence rule.
///
/// The single source of truth for cadence detail; the schema, sync wire, and
/// DTOs store it as typed columns via ``HabitFrequencyFields``. Bridge with
/// ``HabitCadence/fromFields(_:)`` and ``HabitCadence/toFields()``.
///
/// Variants:
/// - ``daily`` — every day.
/// - ``weekly(days:)`` — weekly cadence. `nil` `days` (or an empty set) means
///   "every day"; a non-empty set pins the specific weekdays.
/// - ``monthly(dayOfMonth:)`` — once per calendar month. `dayOfMonth` (1–31,
///   clamped to the month's last day at use sites) is the day reminders fire
///   on; `nil` leaves it unspecified (reminders fall back to the 1st). A
///   completion on *any* day of the month counts toward the month's target
///   regardless — `dayOfMonth` governs only when the nudge fires, not what
///   counts (see ``isHabitReminderDay(_:_:)`` vs ``isHabitScheduledOnDay(_:_:)``).
/// - ``timesPerWeek(count:)`` — N completions per week with no weekday pinning.
public enum HabitCadence: Sendable, Equatable, Hashable {
  case daily
  case weekly(days: [WeekDay]?)
  case monthly(dayOfMonth: Int?)
  case timesPerWeek(count: Int64)

  /// Bridge the typed column fields (`frequency_type` + `weekdays` +
  /// `per_period_target` + `day_of_month`) into the typed ``HabitCadence`` enum.
  /// Throws ``ValidationError`` on an unsupported `frequencyType` or a
  /// non-positive `per_period_target` for a `times_per_week` cadence.
  public static func fromFields(_ fields: HabitFrequencyFields) throws -> HabitCadence {
    guard let type = HabitFrequencyType(rawValue: fields.frequencyType) else {
      throw ValidationError.message("unsupported frequency_type '\(fields.frequencyType)'")
    }
    switch type {
    case .daily:
      return .daily
    case .weekly:
      return .weekly(days: normalizeWeekdays(fields.weekdays))
    case .monthly:
      return .monthly(dayOfMonth: normalizeDayOfMonth(fields.dayOfMonth))
    case .timesPerWeek:
      guard fields.perPeriodTarget > 0 else {
        throw ValidationError.message("per_period_target must be positive for times_per_week")
      }
      return .timesPerWeek(count: fields.perPeriodTarget)
    }
  }

  /// Render the cadence into its typed column fields.
  ///
  /// Invariants:
  /// - ``daily`` → type `daily`, no detail (weekdays nil, perPeriodTarget 1,
  ///   dayOfMonth nil).
  /// - ``weekly`` with `days == nil`/empty → type `weekly`, weekdays nil ("every
  ///   day"); with a non-empty set → weekdays sorted+deduped Mon..Sun.
  /// - ``monthly`` → type `monthly`, dayOfMonth carried through (nil allowed).
  /// - ``timesPerWeek`` → type `times_per_week`, perPeriodTarget = count.
  public func toFields() -> HabitFrequencyFields {
    switch self {
    case .daily:
      return HabitFrequencyFields(frequencyType: HabitFrequencyType.daily.rawValue)
    case let .weekly(days):
      return HabitFrequencyFields(
        frequencyType: HabitFrequencyType.weekly.rawValue, weekdays: normalizeWeekdays(days))
    case let .monthly(dayOfMonth):
      return HabitFrequencyFields(
        frequencyType: HabitFrequencyType.monthly.rawValue,
        dayOfMonth: normalizeDayOfMonth(dayOfMonth))
    case let .timesPerWeek(count):
      return HabitFrequencyFields(
        frequencyType: HabitFrequencyType.timesPerWeek.rawValue, perPeriodTarget: max(count, 1))
    }
  }

  /// The weekday set a `weekly` cadence pins, sorted Mon..Sun; `nil` for every
  /// other cadence and for weekly-every-day. The materialized `habit_weekdays`
  /// child rows are exactly this set.
  public var weekdays: [WeekDay]? {
    if case let .weekly(days) = self { return normalizeWeekdays(days) }
    return nil
  }
}

/// Sort ascending (Mon..Sun) and drop duplicates; an empty/`nil` input maps to
/// `nil` (the "every day" idiom for a weekly cadence).
private func normalizeWeekdays(_ days: [WeekDay]?) -> [WeekDay]? {
  guard let days, !days.isEmpty else { return nil }
  var deduped: [WeekDay] = []
  for d in days.sorted() where deduped.last != d {
    deduped.append(d)
  }
  return deduped.isEmpty ? nil : deduped
}

/// Clamp a `day_of_month` to `1...31`, mapping anything outside that range (or
/// `nil`) to `nil` ("unspecified"). Lenient so a malformed value degrades
/// rather than blocking the habit from loading.
private func normalizeDayOfMonth(_ day: Int?) -> Int? {
  guard let day, (1...31).contains(day) else { return nil }
  return day
}

/// Typed carrier for a habit's cadence columns — the storage / wire shape of
/// ``HabitCadence``. Reflects the `habits` schema columns: `frequency_type`
/// selects the rhythm; `weekdays` materializes into the `habit_weekdays` child
/// (weekly only); `perPeriodTarget` is the N for `times_per_week`; `dayOfMonth`
/// is the monthly reminder day. Produced by
/// ``HabitCadence/toFields()``; consumed by ``HabitCadence/fromFields(_:)``.
public struct HabitFrequencyFields: Sendable, Equatable, Hashable {
  public var frequencyType: String
  public var weekdays: [WeekDay]?
  public var perPeriodTarget: Int64
  public var dayOfMonth: Int?

  public init(
    frequencyType: String,
    weekdays: [WeekDay]? = nil,
    perPeriodTarget: Int64 = 1,
    dayOfMonth: Int? = nil
  ) {
    self.frequencyType = frequencyType
    self.weekdays = weekdays
    self.perPeriodTarget = perPeriodTarget
    self.dayOfMonth = dayOfMonth
  }
}

// MARK: - Archive action

/// Tri-state archive intent for a habit update patch. ``noChange`` leaves
/// the existing flag alone; ``archive`` / ``unarchive`` set it explicitly.
public enum ArchiveAction: Sendable, Equatable, Hashable {
  case noChange
  case archive
  case unarchive

  /// Build from the `Optional<Bool>` shape that clap / serde produce at the
  /// MCP / CLI boundary. `nil → noChange`, `true → archive`, `false →
  /// unarchive`.
  public static func fromOptionalBool(_ value: Bool?) -> ArchiveAction {
    switch value {
    case .none: return .noChange
    case .some(true): return .archive
    case .some(false): return .unarchive
    }
  }

  /// The resulting `archived` boolean when the patch carries a change, or
  /// `nil` when it leaves the flag alone.
  public var targetValue: Bool? {
    switch self {
    case .noChange: return nil
    case .archive: return true
    case .unarchive: return false
    }
  }

  /// True iff the patch carries an archive change of any kind.
  public var isPresent: Bool {
    self != .noChange
  }
}

// MARK: - Drafts

/// Boundary draft for `create_habit` callers. ``frequency`` is the typed
/// cadence; a `nil` value defaults to ``HabitCadence/daily`` after
/// validation.
public struct HabitCreateDraft: Sendable, Equatable {
  public var name: String
  public var icon: String?
  public var color: String?
  public var cue: String?
  public var frequency: HabitCadence?
  public var targetCount: Int64?

  public init(
    name: String,
    icon: String? = nil,
    color: String? = nil,
    cue: String? = nil,
    frequency: HabitCadence? = nil,
    targetCount: Int64? = nil
  ) {
    self.name = name
    self.icon = icon
    self.color = color
    self.cue = cue
    self.frequency = frequency
    self.targetCount = targetCount
  }
}

/// Boundary draft for `update_habit` patches.
///
/// - ``name`` / ``targetCount`` use `Optional` — `nil` means leave alone.
/// - ``icon`` / ``color`` / ``cue`` use ``Patch`` — distinguishes
///   "unset / clear / set" for the three nullable text fields.
/// - ``frequency`` replaces the entire cadence atomically when non-nil.
/// - ``archived`` is the tri-state ``ArchiveAction``.
public struct HabitUpdateDraft: Sendable, Equatable {
  public var name: String?
  public var icon: Patch<String>
  public var color: Patch<String>
  public var cue: Patch<String>
  public var frequency: HabitCadence?
  public var targetCount: Int64?
  public var archived: ArchiveAction

  public init(
    name: String? = nil,
    icon: Patch<String> = .unset,
    color: Patch<String> = .unset,
    cue: Patch<String> = .unset,
    frequency: HabitCadence? = nil,
    targetCount: Int64? = nil,
    archived: ArchiveAction = .noChange
  ) {
    self.name = name
    self.icon = icon
    self.color = color
    self.cue = cue
    self.frequency = frequency
    self.targetCount = targetCount
    self.archived = archived
  }
}

// MARK: - Sync payload

/// Stable JSON shape used for habit sync upsert and delete payloads.
///
/// Cadence rides as typed fields, not a JSON-in-TEXT blob: `frequency_type` +
/// `perPeriodTarget` + `dayOfMonth` mirror the `habits` columns,
/// and `weekdays` (Monday-first 0=Mon … 6=Sun) carries the `weekly` set INSIDE
/// the habit payload so the applier can rebuild the `habit_weekdays` child.
/// `milestoneTarget` is the optional user-set milestone goal (nil when unset).
public struct HabitSyncFields: Sendable, Equatable {
  public var id: String
  public var name: String
  public var icon: String?
  public var color: String?
  public var cue: String?
  public var frequencyType: String
  public var weekdays: [WeekDay]
  public var perPeriodTarget: Int64
  public var dayOfMonth: Int?
  public var targetCount: Int64
  public var milestoneTarget: Int?
  public var archived: Bool
  public var createdAt: String
  public var updatedAt: String
  public var version: String
  /// Synced manual display order (ascending). Defaults to 0 until the habit is
  /// explicitly reordered.
  public var position: Int64

  public init(
    id: String, name: String, icon: String?, color: String?, cue: String?,
    frequencyType: String, weekdays: [WeekDay] = [], perPeriodTarget: Int64 = 1,
    dayOfMonth: Int? = nil, targetCount: Int64, milestoneTarget: Int? = nil,
    archived: Bool, createdAt: String, updatedAt: String, version: String,
    position: Int64 = 0
  ) {
    self.id = id
    self.name = name
    self.icon = icon
    self.color = color
    self.cue = cue
    self.frequencyType = frequencyType
    self.weekdays = weekdays
    self.perPeriodTarget = perPeriodTarget
    self.dayOfMonth = dayOfMonth
    self.targetCount = targetCount
    self.milestoneTarget = milestoneTarget
    self.archived = archived
    self.createdAt = createdAt
    self.updatedAt = updatedAt
    self.version = version
    self.position = position
  }
}

/// Build the sync payload JSON for a habit upsert/delete. Field insertion order
/// is a stable wire contract, so the resulting object's key sequence must stay
/// byte-identical across surfaces. `weekdays` is
/// always an array (empty when the cadence pins no specific days); the
/// integers are Monday-first (0=Mon … 6=Sun).
public func habitSyncPayload(_ fields: HabitSyncFields) -> JSONValue {
  return .object([
    "id": .string(fields.id),
    "name": .string(fields.name),
    "icon": fields.icon.map(JSONValue.string) ?? .null,
    "color": fields.color.map(JSONValue.string) ?? .null,
    "cue": fields.cue.map(JSONValue.string) ?? .null,
    "frequency_type": .string(fields.frequencyType),
    "weekdays": .array(fields.weekdays.map { .int(Int64($0.rawValue)) }),
    "per_period_target": .int(fields.perPeriodTarget),
    "day_of_month": fields.dayOfMonth.map { .int(Int64($0)) } ?? .null,
    "target_count": .int(fields.targetCount),
    "milestone_target": fields.milestoneTarget.map { .int(Int64($0)) } ?? .null,
    "archived": .bool(fields.archived),
    "created_at": .string(fields.createdAt),
    "updated_at": .string(fields.updatedAt),
    "position": .int(fields.position),
    "version": .string(fields.version),
  ])
}
