import GRDB
import LorvexDomain
import LorvexStore
import LorvexWorkflow

extension SwiftLorvexCoreService {
  public func undoAIChange(changelogID: String) async throws -> UndoAIChangeResult {
    try withWrite { db, hlc, deviceId in
      let change = try Self.recordedUpdate(db, changelogID: changelogID)
      return try applyUndo(db, hlc: hlc, deviceId: deviceId, change: change)
    }
  }

  func applyUndo(
    _ db: Database, hlc: HlcSession, deviceId: String, change: RecordedUpdate,
    selecting selection: Set<String>? = nil
  ) throws -> UndoAIChangeResult {
    switch change.kind {
    case .task:
      return try self.undoTaskUpdate(
        db, hlc: hlc, deviceId: deviceId, change: change, selecting: selection)
    case .taskDeferral:
      return try self.undoTaskDeferral(
        db, hlc: hlc, deviceId: deviceId, taskID: change.entityID,
        before: change.before, after: change.after)
    case .calendarEvent:
      return try self.undoCalendarEventUpdate(
        db, hlc: hlc, deviceId: deviceId, change: change, selecting: selection)
    case .list, .habit, .memory:
      return try self.undoCatalogUpdate(
        db, hlc: hlc, deviceId: deviceId, change: change, selecting: selection)
    }
  }

  // MARK: - A task

  func undoTaskUpdate(
    _ db: Database, hlc: HlcSession, deviceId: String, change: RecordedUpdate,
    selecting selection: Set<String>? = nil
  ) throws -> UndoAIChangeResult {
    let taskID = TaskId(trusted: change.entityID)
    guard try TaskRepo.Read.getTask(db, taskId: taskID) != nil else {
      throw Self.undoRefusal("The task that change belongs to no longer exists.")
    }
    let current = try TaskResponse.loadEnrichedTaskJSON(db, taskId: taskID)
    guard case .object(let now) = current else {
      throw LorvexCoreError.malformedCoreData(path: "task", reason: "not an object")
    }

    var input = TaskUpdateInput(id: change.entityID)
    let blocked: Set<String> = try Self.earlierListIsAway(db, change) ? ["list_id"] : []
    let (reverted, kept) = Self.putBack(
      Self.undoableTaskFields, change, now: now, selecting: selection, except: blocked, into: &input)
    guard !reverted.isEmpty else {
      return UndoAIChangeResult(
        task: try SwiftLorvexTaskDeserializers.task(current), reverted: [], kept: kept)
    }
    let restored = try self.performTaskUpdate(
      db, hlc: hlc, deviceId: deviceId, input: input,
      summary: { "Took back an earlier change to task '\($0)'" })
    return UndoAIChangeResult(task: restored, reverted: reverted, kept: kept)
  }

  /// True when the change moved the task out of a list that has been deleted or archived since. A task
  /// moved back to an archived list would be in none of the lists a person sees.
  static func earlierListIsAway(_ db: Database, _ change: RecordedUpdate) throws -> Bool {
    guard let earlier = text(change.before["list_id"]),
      let list = try ListRepo.getList(db, id: ListId(trusted: earlier))
    else { return true }
    return list.archivedAt != nil
  }

  // MARK: - A calendar event

  /// An event ``canPutBack(_:now:)`` accepts. An edit of a whole series can also have discarded
  /// occurrences that differed from it; those stay as the edit left them.
  private func undoCalendarEventUpdate(
    _ db: Database, hlc: HlcSession, deviceId: String, change: RecordedUpdate,
    selecting selection: Set<String>?
  ) throws -> UndoAIChangeResult {
    guard let row = try CalendarTimelineQueries.getStoredCalendarEvent(db, id: change.entityID),
      let current = try CalendarEventLoad.loadCalendarEventJSON(db, eventId: change.entityID),
      case .object(let now) = current
    else {
      throw Self.undoRefusal("The calendar event that change belongs to no longer exists.")
    }
    guard Self.canPutBack(change, now: now) else {
      throw Self.undoRefusal(
        "That change, or a later one, gave the event another first day or pattern to repeat by, or it "
          + "covers only part of a series, so it cannot be undone.")
    }

    var input = CalendarEventUpdateInput(id: change.entityID)
    let (reverted, kept) = Self.putBack(
      Self.undoableEventFields, change, now: now, selecting: selection, into: &input)
    guard !reverted.isEmpty else {
      return UndoAIChangeResult(
        event: SwiftLorvexCalendarDeserializers.event(row), reverted: [], kept: kept)
    }
    let restored = try self.performCalendarEventUpdate(
      db, hlc: hlc, deviceId: deviceId, input: input, beforeRow: row, before: current,
      summary: { "Took back an earlier change to calendar event '\($0)'" })
    return UndoAIChangeResult(event: restored, reverted: reverted, kept: kept)
  }

  /// Whether the earlier values are plain fields: the event is a one-off, or a whole series that kept
  /// its first day and its pattern. Another first day or pattern gives a series new occurrences and
  /// drops what was decided for the old ones, and one occurrence or a later part of a series depends on
  /// the rest of it, so taking those back takes more than its fields.
  static func canPutBack(_ change: RecordedUpdate, now: [String: JSONValue]) -> Bool {
    let states = [change.before, change.after, now]
    guard states.allSatisfy({ event in partOfSeriesKeys.allSatisfy { isAbsent(event[$0]) } }) else { return false }
    if states.allSatisfy({ isAbsent($0["recurrence"]) }) { return true }
    return states.allSatisfy { !isAbsent($0["recurrence"]) }
      && seriesGridKeys.allSatisfy { change.before[$0] == change.after[$0] }
  }

  /// What only one occurrence or a later part of a series has.
  static let partOfSeriesKeys = [
    "series_id", "series_cutover_id", "recurrence_instance_date", "occurrence_state",
  ]

  /// What decides on which days a whole series has occurrences.
  static let seriesGridKeys = ["recurrence", "start_date"]

  private static func isAbsent(_ value: JSONValue?) -> Bool {
    switch value {
    case nil, .null?: return true
    default: return false
    }
  }

  // MARK: - The recorded change

  struct RecordedUpdate {
    enum Kind {
      case task, taskDeferral, calendarEvent, list, habit, memory

      init?(operation: String, entityType: String) {
        switch (operation, entityType) {
        case ("update", EntityName.task), ("move", EntityName.task): self = .task
        case ("defer", EntityName.task): self = .taskDeferral
        case ("update", EntityName.calendarEvent): self = .calendarEvent
        case ("update", EntityName.list): self = .list
        case ("update", EntityName.habit): self = .habit
        case (SyncNaming.opUpsert, EntityName.memory), ("rename", EntityName.memory): self = .memory
        default: return nil
        }
      }
    }

    /// What an assistant did stays undoable; what a person did is theirs.
    static func isUndoable(operation: String, entityType: String, initiatedBy: String?) -> Bool {
      initiatedBy == ChangelogInitiator.assistant && Kind(operation: operation, entityType: entityType) != nil
    }

    var kind: Kind
    var entityID: String
    var before: [String: JSONValue]
    var after: [String: JSONValue]
  }

  /// The change `changelogID` recorded, with the item as it was before and after. Anything else
  /// (no such row, another kind of change, no snapshot, a snapshot too large to be kept whole) is
  /// a refusal that says why.
  static func recordedUpdate(_ db: Database, changelogID: String) throws -> RecordedUpdate {
    guard
      let row = try Row.fetchOne(
        db,
        sql: """
          SELECT operation, entity_type, entity_id, initiated_by, before_json, after_json
          FROM ai_changelog WHERE id = ?
          """,
        arguments: [changelogID])
    else {
      throw undoRefusal("No change with that id was found. List changes with get_ai_changelog.")
    }
    let operation: String = row["operation"]
    let entityType: String = row["entity_type"]
    guard let kind = RecordedUpdate.Kind(operation: operation, entityType: entityType),
      let entityID: String = row["entity_id"]
    else {
      throw undoRefusal(
        "Only an update to a task, calendar event, list, habit or memory, a move of a task to another "
          + "list, or a task deferral can be undone.")
    }
    // What a person did stays theirs: an assistant never undoes it.
    let initiator: String? = row["initiated_by"]
    guard initiator == ChangelogInitiator.assistant else {
      throw undoRefusal(
        "That change was not made by an assistant, so it cannot be undone this way.")
    }
    guard
      let beforeText: String = row["before_json"], let afterText: String = row["after_json"],
      case .object(let before)? = JSONValue.parse(beforeText),
      case .object(let after)? = JSONValue.parse(afterText)
    else {
      throw undoRefusal("That change recorded no before-and-after, so it cannot be undone.")
    }
    guard before["_lorvex_truncated"] == nil, after["_lorvex_truncated"] == nil else {
      throw undoRefusal("That change was too large to be recorded whole, so it cannot be undone.")
    }
    return RecordedUpdate(kind: kind, entityID: entityID, before: before, after: after)
  }

  static func undoRefusal(_ message: String) -> LorvexCoreError {
    LorvexCoreError.validation(field: "changelog_id", message: message)
  }

  // MARK: - The fields an undo can restore

  /// One field (or a group that only makes sense together) an undo can restore: its wire name, the
  /// keys it reads in the recorded JSON, and how a restore writes it into the update's input.
  struct UndoableField<Input>: Sendable {
    var name: String
    var keys: [String]
    var restore: @Sendable (_ before: [String: JSONValue], _ input: inout Input) -> Void

    /// Whether the change moved this field.
    func moved(_ before: [String: JSONValue], _ after: [String: JSONValue]) -> Bool {
      keys.contains { Self.normalized(before[$0]) != Self.normalized(after[$0]) }
    }

    /// Whether `current` still holds the value `after` records for this field.
    func holds(_ current: [String: JSONValue], matching after: [String: JSONValue]) -> Bool {
      keys.allSatisfy { Self.normalized(current[$0]) == Self.normalized(after[$0]) }
    }

    /// A missing key reads as null, and a list of names compares without regard to order.
    private static func normalized(_ value: JSONValue?) -> JSONValue {
      switch value ?? .null {
      case .array(let items):
        let names = items.compactMap { item -> String? in
          if case .string(let text) = item { return text }
          return nil
        }
        return names.count == items.count ? .array(names.sorted().map(JSONValue.string)) : .array(items)
      case let other:
        return other
      }
    }
  }

  /// Writes the earlier value of every field the change moved and `now` still holds as the change
  /// set it into `input`. A field edited since is not touched, nor is one of `blocked`, whose earlier
  /// value can no longer be stored; both lists carry wire names.
  static func putBack<Input>(
    _ fields: [UndoableField<Input>], _ change: RecordedUpdate, now: [String: JSONValue],
    selecting selection: Set<String>? = nil, except blocked: Set<String> = [], into input: inout Input
  ) -> (reverted: [String], kept: [String]) {
    var reverted: [String] = []
    var kept: [String] = []
    for field in fields where field.moved(change.before, change.after) {
      // Only what the change set is put back: a field that holds something else now was
      // edited since, by a person or another assistant, and stays as it is.
      if selection?.contains(field.name) != false, !blocked.contains(field.name),
        field.holds(now, matching: change.after)
      {
        field.restore(change.before, &input)
        reverted.append(field.name)
      } else {
        kept.append(field.name)
      }
    }
    return (reverted, kept)
  }

  static func text(_ value: JSONValue?) -> String? {
    if case .string(let text)? = value { return text }
    return nil
  }

  static func integer(_ value: JSONValue?) -> Int64? {
    switch value {
    case .int(let number)?: return number
    case .uint(let number)?: return Int64(exactly: number)
    default: return nil
    }
  }

  private static func names(_ value: JSONValue?) -> [String]? {
    guard case .array(let items)? = value else { return nil }
    let names = items.compactMap(text)
    return names.count == items.count ? names : nil
  }

  static func textPatch(_ before: [String: JSONValue], _ key: String) -> Patch<String> {
    if let value = text(before[key]) { return .set(value) }
    return .clear
  }

  static let undoableTaskFields: [UndoableField<TaskUpdateInput>] = [
    UndoableField(name: "title", keys: ["title"]) { before, input in
      if let title = text(before["title"]) { input.title = .set(title) }
    },
    UndoableField(name: "notes", keys: ["body"]) { before, input in
      input.body = .set(text(before["body"]) ?? "")
    },
    UndoableField(name: "priority", keys: ["priority"]) { before, input in
      if let tier = integer(before["priority"]), let value = UInt8(exactly: tier) {
        input.priority = .set(value)
      } else {
        input.priority = .clear
      }
    },
    UndoableField(name: "estimated_minutes", keys: ["estimated_minutes"]) { before, input in
      if let minutes = integer(before["estimated_minutes"]), let value = UInt32(exactly: minutes) {
        input.estimatedMinutes = .set(value)
      } else {
        input.estimatedMinutes = .clear
      }
    },
    UndoableField(name: "due_date", keys: ["due_date"]) { before, input in
      input.dueDate = textPatch(before, "due_date")
    },
    UndoableField(
      name: "planned_date", keys: ["planned_date", "planned_start_time", "planned_end_time"]
    ) { before, input in
      // The day and its times are one value: a time belongs to its day, and moving the day
      // clears the time, so all three go back together, or none does.
      input.plannedDate = textPatch(before, "planned_date")
      input.plannedStartTime = textPatch(before, "planned_start_time")
      input.plannedEndTime = textPatch(before, "planned_end_time")
    },
    UndoableField(name: "available_from", keys: ["available_from"]) { before, input in
      input.availableFrom = textPatch(before, "available_from")
    },
    UndoableField(name: "tags", keys: ["tags"]) { before, input in
      input.tagsSet = names(before["tags"]) ?? []
    },
    UndoableField(name: "depends_on", keys: ["depends_on"]) { before, input in
      input.dependsOn = names(before["depends_on"]) ?? []
    },
    UndoableField(name: "list_id", keys: ["list_id"]) { before, input in
      if let list = text(before["list_id"]) { input.listId = .set(list) }
    },
  ]

  static let undoableEventFields: [UndoableField<CalendarEventUpdateInput>] = [
    UndoableField(name: "title", keys: ["title"]) { before, input in
      if let title = text(before["title"]) { input.title = title }
    },
    UndoableField(name: "description", keys: ["description"]) { before, input in
      input.description = textPatch(before, "description")
    },
    UndoableField(
      name: "schedule",
      keys: ["start_date", "start_time", "end_date", "end_time", "all_day", "timezone"]
    ) { before, input in
      // Dates, times, the all-day flag, and the time zone are one value: a time is only valid
      // for the day, the flag, and the zone it was set with, so they all go back together.
      if let startDate = text(before["start_date"]) { input.startDate = .set(startDate) }
      input.startTime = textPatch(before, "start_time")
      input.endDate = textPatch(before, "end_date")
      input.endTime = textPatch(before, "end_time")
      if case .bool(let allDay)? = before["all_day"] { input.allDay = allDay }
      input.timezone = textPatch(before, "timezone")
    },
    UndoableField(name: "location", keys: ["location"]) { before, input in
      input.location = textPatch(before, "location")
    },
    UndoableField(name: "url", keys: ["url"]) { before, input in
      input.url = textPatch(before, "url")
    },
    UndoableField(name: "color", keys: ["color"]) { before, input in
      input.color = textPatch(before, "color")
    },
    UndoableField(name: "event_type", keys: ["event_type"]) { before, input in
      if let type = text(before["event_type"]).flatMap(CanonicalCalendarEventType.parse) {
        input.eventType = .set(type)
      }
    },
    UndoableField(name: "person_name", keys: ["person_name"]) { before, input in
      input.personName = textPatch(before, "person_name")
    },
    UndoableField(name: "attendees", keys: ["attendees"]) { before, input in
      guard case .array(let items)? = before["attendees"] else {
        input.attendees = .clear
        return
      }
      input.attendees = .set(
        items.compactMap { item in
          guard case .object(let person) = item else { return nil }
          return CalendarAttendeeInput(
            email: text(person["email"]) ?? "", name: text(person["name"]))
        })
    },
  ]
}

extension AIChangelogEntry {
  /// True for a change `undoAIChange(changelogID:)` can take back, as far as the entry tells. The undo
  /// itself still refuses one whose record is incomplete.
  public var isUndoable: Bool {
    SwiftLorvexCoreService.RecordedUpdate.isUndoable(
      operation: operation, entityType: entityType, initiatedBy: initiatedBy) && hasBefore && hasAfter
  }
}
