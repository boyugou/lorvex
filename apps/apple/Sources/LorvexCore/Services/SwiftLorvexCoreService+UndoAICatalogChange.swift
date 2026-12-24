import GRDB
import LorvexDomain
import LorvexStore
import LorvexWorkflow

/// Taking back what an assistant changed about a list, a habit or a memory. As for a task, only a
/// field that still holds what the change set goes back.
extension SwiftLorvexCoreService {
  // MARK: - What the log records

  static func recordedList(_ row: ListRow) -> JSONValue {
    .object([
      "id": .string(row.id), "name": .string(row.name), "description": recorded(row.description),
      "color": recorded(row.color), "icon": recorded(row.icon),
    ])
  }

  static func recordedHabit(_ db: Database, id: String) throws -> JSONValue? {
    guard let row = try habitColumnRow(db, id: id) else { return nil }
    func number(_ column: String) -> JSONValue { (row[column] as Int64?).map(JSONValue.int) ?? .null }
    return .object([
      "id": .string(id), "name": .string(row["name"]), "cue": recorded(row["cue"]),
      "color": recorded(row["color"]), "icon": recorded(row["icon"]),
      "frequency_type": .string(row["frequency_type"]),
      "weekdays": .array(try loadHabitWeekdayInts(db, habitId: id).map { .int(Int64($0)) }),
      "per_period_target": number("per_period_target"), "day_of_month": number("day_of_month"),
      "target_count": number("target_count"), "milestone_target": number("milestone_target"),
      "archived": number("archived"),
    ])
  }

  static func recordedMemory(_ db: Database, key: String) throws -> JSONValue? {
    try recordedMemory(db, where: "key", key)
  }

  /// The memory under `key`, for the record of an assistant's change. A person's own change is recorded
  /// without the text, because nothing takes it back. An assistant's record also keeps what a person cut
  /// from the memory since, until the memory is deleted or the record expires.
  func undoableMemory(_ db: Database, key: String) throws -> JSONValue? {
    guard resolveInitiator(nil) == ChangelogInitiator.assistant else { return nil }
    return try Self.recordedMemory(db, key: key)
  }

  /// A memory is found by its identifier, which a new title leaves alone.
  private static func recordedMemory(_ db: Database, where column: String, _ value: String) throws -> JSONValue? {
    try Row.fetchOne(db, sql: "SELECT id, key, content FROM memories WHERE \(column) = ?", arguments: [value])
      .map { .object(["id": .string($0["id"]), "key": .string($0["key"]), "content": .string($0["content"])]) }
  }

  private static func recorded(_ text: String?) -> JSONValue { text.map(JSONValue.string) ?? .null }

  // MARK: - The fields an undo can restore

  static let undoableListFields: [UndoableField<ListUpdatePatch>] = [
    UndoableField(name: "name", keys: ["name"]) { before, patch in patch.name = text(before["name"]) },
    UndoableField(name: "description", keys: ["description"]) { before, patch in
      patch.description = textPatch(before, "description")
    },
    UndoableField(name: "color", keys: ["color"]) { before, patch in patch.color = textPatch(before, "color") },
    UndoableField(name: "icon", keys: ["icon"]) { before, patch in patch.icon = textPatch(before, "icon") },
  ]

  static let undoableHabitFields: [UndoableField<HabitUpdateInput>] = [
    UndoableField(name: "name", keys: ["name"]) { before, input in input.name = text(before["name"]) },
    UndoableField(name: "cue", keys: ["cue"]) { before, input in input.cue = textPatch(before, "cue") },
    // How often and how many times belong together: the count of one rhythm means nothing in another.
    UndoableField(
      name: "rhythm", keys: ["frequency_type", "weekdays", "per_period_target", "day_of_month", "target_count"]
    ) { before, input in
      input.cadence = cadence(before)
      input.targetCount = integer(before["target_count"]).map(Int.init)
    },
    UndoableField(name: "milestone_target", keys: ["milestone_target"]) { before, input in
      input.milestoneTarget = integer(before["milestone_target"]).map { .set(Int($0)) } ?? .clear
    },
    UndoableField(name: "color", keys: ["color"]) { before, input in input.color = textPatch(before, "color") },
    UndoableField(name: "icon", keys: ["icon"]) { before, input in input.icon = textPatch(before, "icon") },
    UndoableField(name: "archived", keys: ["archived"]) { before, input in
      input.archived = integer(before["archived"]).map { $0 != 0 }
    },
  ]

  struct MemoryFields {
    var key: String?
    var content: String?
  }

  static let undoableMemoryFields: [UndoableField<MemoryFields>] = [
    UndoableField(name: "key", keys: ["key"]) { before, input in input.key = text(before["key"]) },
    UndoableField(name: "content", keys: ["content"]) { before, input in input.content = text(before["content"]) },
  ]

  private static func cadence(_ habit: [String: JSONValue]) -> HabitCadenceInput? {
    guard let type = text(habit["frequency_type"]) else { return nil }
    var cadence = HabitCadenceInput(frequencyType: type)
    if type == "weekly", case .array(let days)? = habit["weekdays"], !days.isEmpty {
      cadence.weekdays = days.compactMap { integer($0).map(Int.init) }
    }
    if type == "times_per_week" { cadence.perPeriodTarget = integer(habit["per_period_target"]).map(Int.init) }
    if type == "monthly" { cadence.dayOfMonth = integer(habit["day_of_month"]).map(Int.init) }
    return cadence
  }

  // MARK: - Undo

  func undoCatalogUpdate(
    _ db: Database, hlc: HlcSession, deviceId: String, change: RecordedUpdate, selecting selection: Set<String>?
  ) throws -> UndoAIChangeResult {
    let current = try Self.currentCatalogItem(db, change)
    var write: () throws -> Void = {}
    let moved: (reverted: [String], kept: [String])
    switch change.kind {
    case .list:
      var patch = ListUpdatePatch()
      moved = Self.putBack(Self.undoableListFields, change, now: current.now, selecting: selection, into: &patch)
      write = {
        _ = try self.performListUpdate(
          db, hlc: hlc, deviceId: deviceId, id: current.id, patch: patch,
          summary: { "Took back an earlier change to list '\($0)'" })
      }
    case .habit:
      var input = HabitUpdateInput()
      let blocked = try Self.blockedHabitFields(db, change, now: current.now)
      moved = Self.putBack(
        Self.undoableHabitFields, change, now: current.now, selecting: selection, except: blocked, into: &input)
      write = {
        _ = try self.performHabitUpdate(
          db, hlc: hlc, deviceId: deviceId, id: current.id, input: input,
          summary: { "Took back an earlier change to habit '\($0)'" })
      }
    default:
      var input = MemoryFields()
      let blocked = try Self.blockedMemoryFields(db, change)
      moved = Self.putBack(
        Self.undoableMemoryFields, change, now: current.now, selecting: selection, except: blocked, into: &input)
      let key = Self.text(current.now["key"]) ?? change.entityID
      write = {
        _ = try self.performMemoryReplacement(
          db, hlc: hlc, deviceId: deviceId, old: key, new: input.key ?? key, content: input.content,
          summary: { "Took back an earlier change to memory '\($1)'" })
      }
    }
    if !moved.reverted.isEmpty { try write() }
    return UndoAIChangeResult(
      subject: try Self.currentCatalogItem(db, change).subject, reverted: moved.reverted, kept: moved.kept)
  }

  /// Active habits have different names. While another one has the name this habit would be active under, its
  /// earlier name stays unused and the habit stays archived.
  private static func blockedHabitFields(
    _ db: Database, _ change: RecordedUpdate, now: [String: JSONValue]
  ) throws -> Set<String> {
    func isTaken(_ name: JSONValue?) throws -> Bool {
      guard let name = text(name) else { return false }
      return try Int.fetchOne(
        db, sql: "SELECT 1 FROM habits WHERE lookup_key = ? AND archived = 0 AND id <> ?",
        arguments: [normalizeLookupKey(name), change.entityID]) != nil
    }
    let wasActive = integer(change.before["archived"]) != 1
    var blocked: Set<String> = []
    if try (wasActive || integer(now["archived"]) != 1) && isTaken(change.before["name"]) { blocked.insert("name") }
    if try wasActive && isTaken(now["name"]) { blocked.insert("archived") }
    return blocked
  }

  /// The earlier title of a memory stays unused when another memory has it by now.
  private static func blockedMemoryFields(_ db: Database, _ change: RecordedUpdate) throws -> Set<String> {
    guard let key = text(change.before["key"]), let holder = try recordedMemory(db, key: key),
      case .object(let memory) = holder, memory["id"] != change.after["id"]
    else { return [] }
    return ["key"]
  }

  // MARK: - Review

  static func catalogEdit(_ db: Database, id: String, change: RecordedUpdate) throws -> AssistantEdit {
    let current = try currentCatalogItem(db, change)
    var fields: [(name: String, isCurrent: Bool, isUndone: Bool)] = []
    func compare<Input>(_ candidates: [UndoableField<Input>], blocked: Set<String> = []) {
      for field in candidates where field.moved(change.before, change.after) {
        fields.append(
          (
            field.name, field.holds(current.now, matching: change.after) && !blocked.contains(field.name),
            field.holds(current.now, matching: change.before)
          ))
      }
    }
    switch change.kind {
    case .list: compare(undoableListFields)
    case .habit: compare(undoableHabitFields, blocked: try blockedHabitFields(db, change, now: current.now))
    default: compare(undoableMemoryFields, blocked: try blockedMemoryFields(db, change))
    }
    guard !fields.isEmpty else {
      throw LorvexCoreError.unsupportedOperation("That change has nothing to compare.")
    }
    return AssistantEdit(
      id: id, before: subject(change.kind, change.before), after: subject(change.kind, change.after),
      current: subject(change.kind, current.now), fields: fields.map(\.name),
      protected: Set(fields.filter { !$0.isCurrent }.map(\.name)), version: current.version,
      undone: Set(fields.filter(\.isUndone).map(\.name)))
  }

  private struct CatalogItem {
    var id: String
    var version: String
    var now: [String: JSONValue]
    var subject: UndoAIChangeResult.Subject
  }

  private static func currentCatalogItem(_ db: Database, _ change: RecordedUpdate) throws -> CatalogItem {
    func item(_ id: String, _ table: String, _ recorded: JSONValue?, _ subject: UndoAIChangeResult.Subject?) throws
      -> CatalogItem
    {
      guard case .object(let now)? = recorded, let subject,
        let version = try String.fetchOne(db, sql: "SELECT version FROM \(table) WHERE id = ?", arguments: [id])
      else { throw undoRefusal("The item that change belongs to no longer exists.") }
      return CatalogItem(id: id, version: version, now: now, subject: subject)
    }
    switch change.kind {
    case .list:
      let row = try ListRepo.getList(db, id: ListId(trusted: change.entityID))
      return try item(
        change.entityID, "lists", row.map(recordedList), row.map { .list(SwiftLorvexListDeserializers.list($0)) })
    case .habit:
      let today = try WorkflowTimezone.todayYmdForConn(db)
      let habit = try habitColumnRow(db, id: change.entityID).map { try mapHabitRow(db, row: $0, date: today) }
      return try item(
        change.entityID, "habits", try recordedHabit(db, id: change.entityID), habit.map { .habit($0) })
    default:
      let id = text(change.after["id"]) ?? ""
      let memory = try recordedMemory(db, where: "id", id)
      guard case .object(let now)? = memory else { return try item(id, "memories", nil, nil) }
      let entry = try MemoryRepo.getMemoryEntry(db, key: text(now["key"]) ?? "").map {
        SwiftLorvexMemoryDeserializers.memoryEntry(
          key: $0.key, content: $0.content, updatedAt: $0.updatedAt.asString)
      }
      return try item(id, "memories", memory, entry.map { .memory($0) })
    }
  }

  /// What the record says about the item, without the counts and the history the log does not keep.
  private static func subject(
    _ kind: RecordedUpdate.Kind, _ item: [String: JSONValue]
  ) -> UndoAIChangeResult.Subject {
    let (id, name) = (text(item["id"]) ?? "", text(item["name"]) ?? "")
    switch kind {
    case .list:
      return .list(
        LorvexList(
          id: id, name: name, color: text(item["color"]), icon: text(item["icon"]),
          description: text(item["description"]), openCount: 0, totalCount: 0, updatedAt: ""))
    case .habit:
      let cadence = cadence(item)
      return .habit(
        LorvexHabit(
          id: id, name: name, icon: text(item["icon"]), color: text(item["color"]), cue: text(item["cue"]),
          frequencyType: cadence?.frequencyType ?? "daily", targetCount: Int(integer(item["target_count"]) ?? 1),
          completionsToday: 0, totalCompletions: 0, completionRate30d: 0,
          archived: integer(item["archived"]) == 1, weekdays: cadence?.weekdays,
          perPeriodTarget: cadence?.perPeriodTarget, dayOfMonth: cadence?.dayOfMonth,
          milestoneTarget: integer(item["milestone_target"]).map(Int.init)))
    default:
      return .memory(
        MemoryEntry(key: text(item["key"]) ?? "", content: text(item["content"]) ?? "", updatedAt: ""))
    }
  }
}
