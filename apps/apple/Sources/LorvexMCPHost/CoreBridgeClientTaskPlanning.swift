import Foundation
import LorvexDomain
import LorvexCore
import MCP

extension CoreBridgeClient {
  func batchDeferTasks(
    _ moves: [TaskDeferralMove],
    reason: String?,
    structuredReason: String?
  ) async throws -> Value {
    let structured = try Self.normalizedDeferReason(structuredReason)
    // The structured category goes to each task's `last_defer_reason` column; the
    // free-text `reason` is persisted (as `note`) onto the shared batch changelog
    // row, where each task's `get_task` `defer_history` surfaces it — matching the
    // single `defer_task`.
    let result = try await service.batchDeferTasks(moves, reason: structured, note: reason)
    let note = Self.deferDetailNote(reason: reason)
    // `changedTasks` is enriched inside the defer transaction, so a concurrent
    // delete cannot drop a deferred task from `results`.
    return .object([
      "results": Self.writtenTaskValues(result.changedTasks),
      "count": .int(result.changedTasks.count),
      "skipped": Self.skippedObjects(
        result.skipped, reason: "not found or already completed/cancelled"),
      "moved_to": .array(await deferralDays(result.changedTasks.compactMap(\.plannedDate))),
      "defer_note": note.map(Value.string) ?? .null,
    ])
  }

  /// What a caller should know about the days it moved tasks to: the weekday, which shows a date
  /// that was counted wrong, and the events that last the whole day, one of which can mean a day off.
  func deferralDays(_ dates: [Date]) async -> [Value] {
    var days: [Value] = []
    for day in Set(dates.map(Self.plannedDateFormatter.string(from:))).sorted() {
      var fields: [String: Value] = [
        "date": .string(day), "weekday": Self.weekday(of: day).map(Value.string) ?? .null,
      ]
      // The tasks have moved by now. A calendar that cannot be read must not make that look failed.
      let report = try? await service.loadFreeTime(
        from: day, through: day, minimumMinutes: 1, workingHoursStart: nil, workingHoursEnd: nil)
      if let titles = report?.days.first?.allDayEvents, !titles.isEmpty {
        fields["all_day_events"] = .array(titles.map { .object(["title": .string($0)]) })
      }
      days.append(.object(fields))
    }
    return days
  }

  /// ``deferralDays(_:)`` of the days after today among those a create or an update planned tasks for.
  /// Today needs no weekday, and an import can restore plans of years ago.
  func laterPlannedDays(_ dates: [Date]) async -> [Value] {
    guard !dates.isEmpty, let today = try? await service.getSessionContext().date else { return [] }
    return await deferralDays(dates.filter { Self.plannedDateFormatter.string(from: $0) > today })
  }

  func moveTaskToList(id: String, listID: String) async throws -> Value {
    let task = try await service.moveTask(id: id, toListID: listID)
    return Self.writtenTaskValue(task)
  }

  func batchCreateTasks(tasks taskInputs: [Value], includeAdvice: Bool) async throws -> Value {
    // Validate-and-collect per item: a bad row (empty title, unparseable date,
    // missing list, absent dependency, duplicate original_id) is reported in
    // `skipped` and the rest still land — essential for restoring a large
    // exported dataset where a single stale cross-reference must not abort the
    // whole batch. Each row carries the full single-create surface (original_id
    // / status / historical timestamps / checklist). Parse failures are caught
    // here; every parsed row goes to the service in ONE transaction with one
    // savepoint per row, so a keyed call's idempotency claim is exact — a crash
    // before commit applies nothing and frees the key, a crash after commit
    // applied the whole batch.
    var created: [Value] = []
    var skipped: [Value] = []
    var specs: [TaskRecordCreateSpec] = []
    var adviceRows: [Value] = []
    var plannedDays: [Date] = []
    created.reserveCapacity(taskInputs.count)
    specs.reserveCapacity(taskInputs.count)
    for (index, input) in taskInputs.enumerated() {
      let object = input.objectValue ?? [:]
      let ref =
        Self.importOriginalID(object["original_id"])
        ?? object["title"]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines)
        ?? "tasks[\(index)]"
      guard
        let title = object["title"]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines),
        !title.isEmpty
      else {
        skipped.append(Self.batchSkip(id: ref, reason: "A non-empty title is required."))
        continue
      }
      do {
        specs.append(try taskRecordSpec(arguments: object, title: title, reference: ref))
      } catch {
        skipped.append(Self.batchSkip(id: ref, reason: ToolRegistry.errorMessage(for: error)))
      }
    }
    try StrictArgumentArray.requireUnique(
      specs.compactMap(\.originalID), field: "tasks.original_id")
    for outcome in try await mcpMutations.batchCreateTaskRecordsForMcp(
      specs, includeAdvice: includeAdvice)
    {
      switch outcome {
      case .created(let task, let similar, let advice):
        created.append(Self.createdTaskValue(task, similar: similar))
        if let day = task.plannedDate { plannedDays.append(day) }
        if includeAdvice {
          adviceRows.append(
            .object([
              "task_id": .string(task.id),
              "advice": .array(advice.map(Self.adviceValue(from:))),
            ]))
        }
      case .failed(let reference, let error):
        skipped.append(
          Self.batchSkip(id: reference, reason: ToolRegistry.errorMessage(for: error)))
      }
    }
    let adviceValue: Value = includeAdvice ? .array(adviceRows) : .null
    // Partial-success shape shared with the sibling batch tools: `results` holds
    // the new task objects, `count` their number, and `skipped` the per-item
    // failures as `[{id, reason}]`.
    var fields: [String: Value] = [
      "results": .array(created),
      "count": .int(created.count),
      "skipped": .array(skipped),
      "advice": adviceValue,
    ]
    let later = await laterPlannedDays(plannedDays)
    if !later.isEmpty { fields["planned_for"] = .array(later) }
    return .object(fields)
  }

  /// One `{id, reason}` entry for a batch create tool's `skipped` array. `id` is
  /// the row's best available handle — its `original_id`, else its title, else an
  /// index reference — so a caller can match the failure back to the input. Both
  /// strings carry text the caller wrote (a title, an invalid value the reason
  /// quotes back), and neither key is in ``SecurityFencing/userContentKeys``, so
  /// they are fenced here, as every other error text is.
  static func batchSkip(id: String, reason: String) -> Value {
    .object([
      "id": .string(SecurityFencing.fence(id)),
      "reason": .string(SecurityFencing.fence(reason)),
    ])
  }

  private static func adviceValue(from item: TaskIntakeAdviceItem) -> Value {
    .object([
      "code": .string(item.code),
      "severity": .string(item.severity),
      "message": .string(item.message),
    ])
  }

  func batchUpdateTasks(updates: [Value]) async throws -> Value {
    // An entry that names no field has nothing to update: it is skipped with its reason, as
    // `update_task` refuses the same call, and a batch of nothing else is refused outright.
    var skipped: [Value] = []
    var fieldedUpdates: [Value] = []
    for update in updates {
      let object = update.objectValue ?? [:]
      if let id = object["id"]?.stringValue, !id.isEmpty, object.keys.allSatisfy({ $0 == "id" }) {
        skipped.append(
          Self.batchSkip(id: id, reason: "Nothing to update: this entry names no field."))
      } else {
        fieldedUpdates.append(update)
      }
    }
    if fieldedUpdates.isEmpty {
      throw LorvexCoreError.validation(
        field: "updates", message: "At least one entry must name a field to update.")
    }
    let drafts: [TaskUpdateDraft] = try fieldedUpdates.map { update in
      let object = update.objectValue ?? [:]
      guard let id = object["id"]?.stringValue, !id.isEmpty else {
        throw LorvexCoreError.unsupportedOperation("Every update requires an id.")
      }
      let title = try Self.optionalNonEmptyTitle(from: object, key: "title")
      return TaskUpdateDraft(
        id: id,
        title: title,
        notes: object.keys.contains("notes")
          ? (try StrictScalarArguments.optionalString(object["notes"], field: "notes") ?? "")
          : nil,
        listID: try Self.destinationList(from: object),
        priority: try Self.priority(from: object["priority"]),
        estimatedMinutes: try Self.intPatch(from: object, key: "estimated_minutes"),
        dueDate: try Self.datePatch(from: object, key: "due_date"),
        plannedDate: try Self.datePatch(from: object, key: "planned_date"),
        plannedTime: try Self.plannedTimePatch(from: object),
        availableFrom: try Self.datePatch(from: object, key: "available_from"),
        tags: try StrictArgumentArray.optionalStrings(object["tags"], field: "tags"),
        dependsOn: try StrictArgumentArray.optionalStrings(
          object["depends_on"], field: "depends_on"))
    }
    try StrictArgumentArray.requireUnique(drafts.map(\.id), field: "updates.id")
    let updated = try await service.batchUpdateTasks(drafts)
    // Partial-success shape shared with the sibling batch tools: `results` holds
    // the patched task objects, `count` their number, `skipped` the entries that
    // were not applied, each with its reason.
    var fields: [String: Value] = [
      "results": Self.writtenTaskValues(updated),
      "count": .int(updated.count),
      "skipped": .array(skipped),
    ]
    let plannedDays = drafts.compactMap { if case .set(let day) = $0.plannedDate { day } else { nil } }
    let later = await laterPlannedDays(plannedDays)
    if !later.isEmpty { fields["planned_for"] = .array(later) }
    return .object(fields)
  }

  /// Decode an MCP `priority` argument (1, 2, or 3) into a `Priority`.
  ///
  /// Returns `nil` when the field is absent or null — the caller supplies its
  /// own default (`.p2` on create) or keeps the existing value (on update).
  /// Throws a clean validation error when the field is present but not 1/2/3,
  /// instead of silently coercing to `.p2`. This mirrors the reject-clean
  /// handling of `event_type`, `frequency_type`, and structured defer reasons.
  static func priority(from value: Value?) throws -> LorvexTask.Priority? {
    guard let value, value != .null else { return nil }
    switch value.intValue {
    case 1: return .p1
    case 2: return .p2
    case 3: return .p3
    default:
      let shown =
        value.intValue.map(String.init)
        ?? value.stringValue.map { "\"\($0)\"" } ?? "non-integer"
      throw ValidationError.invalidFormat(
        field: "priority", expected: "1 (P1), 2 (P2), or 3 (P3)", actual: shown)
    }
  }

  private static func optionalNonEmptyTitle(
    from object: [String: Value], key: String
  ) throws -> String? {
    guard object.keys.contains(key) else { return nil }
    let title = try StrictScalarArguments.optionalString(object[key], field: key) ?? ""
    if title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
      throw LorvexCoreError.emptyTitle
    }
    return title
  }

  /// Three-state patch for an integer column, rejecting wrong-typed input rather
  /// than silently clearing it. Absent key → `.unset` (leave untouched); JSON
  /// `null` → `.clear`; a JSON integer → `.set`. Any other JSON type (a string,
  /// double, bool, array, or object) throws ``ValidationError/invalidFormat``,
  /// matching the reject-clean handling of ``priority(from:)`` — a
  /// `{"estimated_minutes":"30"}` string-for-int is a client error, not a
  /// request to wipe the field.
  static func intPatch(from object: [String: Value], key: String) throws -> Patch<Int> {
    guard let value = object[key] else { return .unset }
    if value.isNull { return .clear }
    guard let int = value.intValue else {
      throw ValidationError.invalidFormat(
        field: key, expected: "an integer or null", actual: describePatchValue(value))
    }
    return .set(int)
  }

  /// Three-state patch for a date column, rejecting wrong-typed input rather than
  /// silently clearing it. Absent key → `.unset`; JSON `null` or an empty string
  /// → `.clear`; a `YYYY-MM-DD` string → `.set` (a malformed date string throws).
  /// A non-string, non-null value (e.g. `{"due_date":20260415}`) throws
  /// ``ValidationError/invalidFormat`` instead of erasing the field.
  static func datePatch(from object: [String: Value], key: String) throws -> Patch<Date> {
    guard let value = object[key] else { return .unset }
    if value.isNull { return .clear }
    guard let raw = value.stringValue else {
      throw ValidationError.invalidFormat(
        field: key, expected: "a YYYY-MM-DD date string, empty string, or null",
        actual: describePatchValue(value))
    }
    // An empty string clears; a non-empty string must parse (throws otherwise).
    if let date = try resolveOptionalDate(raw, field: key) {
      return .set(date)
    }
    return .clear
  }

  /// Three-state patch for a free-text string column, rejecting wrong-typed input
  /// rather than silently clearing it. Absent key → `.unset` (leave untouched);
  /// JSON `null` → `.clear`; a present string → `.set`. Any other JSON type
  /// throws ``ValidationError/invalidFormat`` so an omitted field is never
  /// force-written back with a stale value and a mistyped one is never wiped.
  static func stringPatch(from object: [String: Value], key: String) throws -> Patch<String> {
    guard let value = object[key] else { return .unset }
    if value.isNull { return .clear }
    guard let string = value.stringValue else {
      throw ValidationError.invalidFormat(
        field: key, expected: "a string or null", actual: describePatchValue(value))
    }
    return .set(string)
  }

  /// The `planned_start_time` / `planned_end_time` pair of a create: nil when
  /// both are absent, null, or empty; otherwise the task's time on its planned
  /// day in minutes since midnight. The rules are
  /// ``plannedTimePatch(from:)``'s.
  static func plannedTime(from object: [String: Value]) throws -> Range<Int>? {
    guard case .set(let time) = try plannedTimePatch(from: object) else { return nil }
    return time
  }

  /// Three-state patch for the `planned_start_time` / `planned_end_time` pair,
  /// which travels together. Both keys absent → `.unset`; both null or empty →
  /// `.clear`; both times → `.set`, where the start is `HH:MM` (24-hour), the
  /// end is `HH:MM` or `24:00` (the midnight that ends the day), and the start
  /// comes before the end. One key without the other, a time beside a null, a
  /// malformed time, or a non-string value throws
  /// ``ValidationError/invalidFormat``. Whether the task has the planned date
  /// a time needs is the core's check, not this parser's.
  static func plannedTimePatch(from object: [String: Value]) throws -> Patch<Range<Int>> {
    let start = try clockTimeArgument(object, key: "planned_start_time")
    let end = try clockTimeArgument(object, key: "planned_end_time")
    switch (start, end) {
    case (nil, nil):
      return .unset
    case (.some(nil), .some(nil)):
      return .clear
    case (.some(.some(let rawStart)), .some(.some(let rawEnd))):
      return .set(
        try clockRange(
          start: rawStart, end: rawEnd, startField: "planned_start_time",
          endField: "planned_end_time"))
    default:
      throw ValidationError.invalidFormat(
        field: "planned_start_time",
        expected: "planned_start_time and planned_end_time together, both times or both null",
        actual: "only one of them set")
    }
  }

  /// A time on a day from `rawStart` to `rawEnd`, in minutes since midnight:
  /// the start is `HH:MM` (24-hour), the end is `HH:MM` or `24:00` (the
  /// midnight that ends the day), and the start comes before the end. Anything
  /// else throws ``ValidationError/invalidFormat`` naming `startField` or
  /// `endField`.
  static func clockRange(
    start rawStart: String, end rawEnd: String, startField: String, endField: String
  ) throws -> Range<Int> {
    guard case .success(let start) = TimeOfDay.parse(rawStart) else {
      throw ValidationError.invalidFormat(
        field: startField, expected: "an HH:MM time (24-hour)", actual: "\"\(rawStart)\"")
    }
    guard case .success(let endMinutes) = TimeOfDay.parseRangeEndMinutes(rawEnd) else {
      throw ValidationError.invalidFormat(
        field: endField, expected: "an HH:MM time (24-hour) or 24:00", actual: "\"\(rawEnd)\"")
    }
    guard start.minutesOfDay < endMinutes else {
      throw ValidationError.invalidFormat(
        field: endField, expected: "a time after \(startField)", actual: "\"\(rawEnd)\"")
    }
    return start.minutesOfDay..<endMinutes
  }

  /// One half of the planned-time pair: nil when the key is absent, `.some(nil)`
  /// when it is null or an empty string, else the trimmed string.
  private static func clockTimeArgument(_ object: [String: Value], key: String) throws
    -> String??
  {
    guard let value = object[key] else { return nil }
    if value.isNull { return .some(nil) }
    guard let raw = value.stringValue else {
      throw ValidationError.invalidFormat(
        field: key, expected: "an HH:MM time string, empty string, or null",
        actual: describePatchValue(value))
    }
    let trimmed = raw.trimmingCharacters(in: .whitespaces)
    return .some(trimmed.isEmpty ? nil : trimmed)
  }

  /// Render a wrong-typed patch value for a validation error's `actual` field,
  /// matching the quoting style ``priority(from:)`` uses (strings quoted, scalars
  /// bare). Never called for a JSON `null` — callers special-case that to
  /// `.clear` before reaching here.
  private static func describePatchValue(_ value: Value) -> String {
    if let string = value.stringValue { return "\"\(string)\"" }
    if let int = value.intValue { return String(int) }
    if let double = value.doubleValue { return String(double) }
    if let bool = value.boolValue { return String(bool) }
    if value.arrayValue != nil { return "an array" }
    if value.objectValue != nil { return "an object" }
    return "an unsupported value"
  }
}
