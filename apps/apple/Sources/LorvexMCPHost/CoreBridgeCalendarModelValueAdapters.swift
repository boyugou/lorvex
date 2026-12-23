import Foundation
import LorvexCore
import MCP

struct CalendarEventValueOptions: Sendable, Equatable {
  enum Shape: String, Sendable {
    case compact
    case full
  }

  var shape: Shape
  var includeNulls: Bool
  var fields: Set<String>?
  var include: Set<String>
  /// The time zone the whole result is shown in, which a compact row does not
  /// repeat.
  var resultTimezone: String?

  static let full = CalendarEventValueOptions(shape: .full, includeNulls: true)
  static let compact = CalendarEventValueOptions(shape: .compact, includeNulls: false)

  static func from(arguments: [String: Value], defaultShape: Shape = .compact) throws
    -> CalendarEventValueOptions
  {
    let shape =
      Shape(
        rawValue: try StrictScalarArguments.string(
          arguments["shape"], field: "shape", default: defaultShape.rawValue))
      ?? defaultShape
    let requestedFields = try StrictArgumentArray.optionalStrings(
      arguments["fields"], field: "fields")
    let fields = requestedFields.map { Set($0.map(Self.normalizedKey)) }
    let include = Set(
      (try StrictArgumentArray.optionalStrings(arguments["include"], field: "include") ?? [])
        .map(Self.normalizedKey))
    return CalendarEventValueOptions(
      shape: shape,
      includeNulls: try StrictScalarArguments.bool(
        arguments["include_nulls"], field: "include_nulls", default: shape == .full),
      fields: fields,
      include: include)
  }

  init(
    shape: Shape = .compact,
    includeNulls: Bool = false,
    fields: Set<String>? = nil,
    include: Set<String> = []
  ) {
    self.shape = shape
    self.includeNulls = includeNulls
    self.fields = fields
    self.include = include
  }

  func filtered(_ fields: [String: Value]) -> [String: Value] {
    var out: [String: Value] = [:]
    for key in fields.keys.sorted() {
      guard wants(key), let value = fields[key], !shouldDrop(value, key: key) else { continue }
      out[key] = value
    }
    return out
  }

  private func wants(_ key: String) -> Bool {
    if let requested = fields {
      return requested.contains(key)
    }
    if shape == .full { return true }
    return Self.compactDefaultFields.contains(key)
      || include.contains(Self.group(for: key))
      || include.contains(key)
  }

  private func shouldDrop(_ value: Value, key: String) -> Bool {
    switch value {
    case .null:
      if fields?.contains(key) == true { return false }
      return !includeNulls
    case .array(let values):
      if shape == .full { return false }
      return values.isEmpty
        && !(fields?.contains(key) == true || include.contains(Self.group(for: key)))
    default:
      return false
    }
  }

  /// No tool takes the row's `id`, `series_id` or `recurrence_generation`, so a
  /// compact row addresses its event by `event_id` and `occurrence_date` alone.
  private static let compactDefaultFields: Set<String> = [
    "event_id", "title", "source", "editable", "start_date", "start_time", "end_date",
    "end_time", "all_day", "location", "color", "event_type", "person_name", "timezone",
    "is_recurring", "occurrence_date", "occurrence_state",
  ]

  /// Leaves out of a compact row what holds for nearly every event, unless the
  /// caller asked for it. The tools' descriptions name these values.
  func omitUsualValues(from row: inout [String: Value]) {
    guard shape == .compact, fields == nil, !includeNulls else { return }
    var usual = Self.usualValues
    if let resultTimezone { usual["timezone"] = .string(resultTimezone) }
    for (key, value) in usual where row[key] == value {
      guard !include.contains(key), !include.contains(Self.group(for: key)) else { continue }
      row[key] = nil
    }
  }

  private static let usualValues: [String: Value] = [
    "source": .string("canonical"), "editable": .bool(true), "event_type": .string("event"),
    "all_day": .bool(false), "is_recurring": .bool(false),
  ]

  private static func group(for key: String) -> String {
    switch key {
    case "notes", "url": return "details"
    case "attendees": return "attendees"
    case "recurrence", "is_recurring": return "recurrence"
    case "start_date", "start_time", "end_date", "end_time", "all_day", "timezone":
      return "time"
    case "location", "color", "event_type", "person_name": return "metadata"
    default: return key
    }
  }

  private static func normalizedKey(_ raw: String) -> String {
    raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
  }

  /// User-selectable event field keys, published as the frozen `fields` schema
  /// enum. An occurrence's date is emitted automatically rather than
  /// added here, so introducing it does not mutate the MCP input contract.
  static let fieldNames: [String] = [
    "id", "title", "source", "editable", "start_date", "start_time", "end_date",
    "end_time", "all_day", "location", "notes", "url", "color", "event_type",
    "person_name", "attendees", "timezone", "is_recurring", "recurrence",
  ]

  /// Every valid `include` value: the field-group names plus the individual field
  /// names, both of which `wants(_:)` honors. Derived from `fieldNames` and
  /// `group(for:)` so it can't drift from the projection logic. Published as the
  /// `include` schema enum.
  static let includeValues: [String] = {
    var values = Set(fieldNames)
    for name in fieldNames { values.insert(group(for: name)) }
    return values.sorted()
  }()
}

/// Maps the `LorvexCore` calendar model types onto the MCP `Value` JSON shapes
/// the calendar tool handlers return. Its field names and shapes are the
/// calendar tools' wire contract.
extension CoreBridgeClient {
  static func calendarEventValue(
    from event: CalendarTimelineEvent,
    options: CalendarEventValueOptions = .full
  ) -> Value {
    var fields: [String: Value] = [
      // `id` identifies this rendered row. Recurring occurrences therefore stay
      // unique in one timeline; `event_id` below is the mutation/link address.
      "id": .string(event.id),
      "title": .string(event.title),
      "source": .string(event.source),
      "editable": .bool(event.editable),
      "start_date": .string(event.startDate),
      "start_time": event.startTime.map(Value.string) ?? .null,
      "end_date": event.endDate.map(Value.string) ?? .null,
      "end_time": event.endTime.map(Value.string) ?? .null,
      "all_day": .bool(event.allDay),
      "location": event.location.map(Value.string) ?? .null,
      "notes": event.notes.map(Value.string) ?? .null,
      "url": event.url.map(Value.string) ?? .null,
      "color": event.color.map(Value.string) ?? .null,
      "event_type": .string(event.eventType),
      "person_name": event.personName.map(Value.string) ?? .null,
      "attendees": event.attendees.map { .array($0.map(calendarAttendeeValue(from:))) } ?? .null,
      "timezone": CalendarEventTimeContext.timezone(for: event).map(Value.string) ?? .null,
      "is_recurring": .bool(event.isRecurring),
      "recurrence": recurrencePayloadValue(
        TaskRecurrenceRule.bridgeRule(from: event.recurrenceRule)),
    ]
    // Every row exposes the actionable event address, including one-off events
    // where it intentionally equals `id`. A caller never has to infer whether
    // the row came from recurrence expansion before invoking a write tool.
    fields["event_id"] = .string(event.eventID)
    if event.supportsScopedMutation {
      fields["series_id"] = event.seriesID.map(Value.string) ?? .null
      fields["recurrence_generation"] = event.recurrenceGeneration.map(Value.string) ?? .null
      fields["occurrence_date"] = event.occurrenceDate.map(Value.string) ?? .null
      fields["occurrence_state"] = event.occurrenceState.map { .string($0.rawValue) } ?? .null
    }
    var projected = options.filtered(fields)
    // Every row stays addressable even under an explicit narrow projection:
    // the canonical or provider-link tools take `event_id`, and the scoped ones
    // an occurrence's date beside it.
    projected["event_id"] = fields["event_id"]
    for key in ["occurrence_date", "occurrence_state"] {
      guard let value = fields[key], value != .null || options.includeNulls else { continue }
      projected[key] = value
    }
    CalendarEventTimeContext.attach(to: &projected, event: event, options: options)
    options.omitUsualValues(from: &projected)
    return .object(projected)
  }

  static func calendarAttendeeValue(from attendee: CalendarEventAttendee) -> Value {
    // `status` is non-nil only for EventKit provider attendees; native Lorvex
    // attendees carry no RSVP state and surface `status: null`.
    .object([
      "email": .string(attendee.email),
      "name": attendee.name.map(Value.string) ?? .null,
      "status": attendee.status.map(Value.string) ?? .null,
    ])
  }

  static func eventKitCacheValue(_ coverage: EventKitCacheCoverage) -> Value {
    if let gap = coverage.gap {
      return .object(["status": .string(coverage.status.rawValue), "reason": .string(gap.rawValue)])
    }
    let format = Date.ISO8601FormatStyle(includingFractionalSeconds: true)
    return .object([
      "status": .string(coverage.status.rawValue),
      "observed": .array(
        coverage.observed.map { window in
          .object([
            "start_at": .string(window.start.formatted(format)),
            "end_before": .string(window.end.formatted(format)),
          ])
        }),
    ])
  }

  static func calendarTimelineValue(
    from snapshot: CalendarTimelineSnapshot,
    options: CalendarEventValueOptions = .full
  ) -> Value {
    // `from`/`to`/`events`/`truncated` are the domain payload; the canonical
    // pagination envelope is layered on by `pageCalendarTimelineValue`, which
    // re-pages these events, so no count/offset fields are emitted here.
    var options = options
    options.resultTimezone = snapshot.timezone
    return .object([
      "from": .string(snapshot.from),
      "to": .string(snapshot.to),
      "timezone": snapshot.timezone.map(Value.string) ?? .null,
      "events": .array(snapshot.events.map { calendarEventValue(from: $0, options: options) }),
      "truncated": .bool(snapshot.truncated),
      "eventkit_cache": eventKitCacheValue(snapshot.eventKitCache),
    ])
  }
}
