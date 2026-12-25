import Foundation
import GRDB
import LorvexDomain

/// One recorded assistant write with the items it is about, by name. The rows a batch tool wrote in
/// one transaction are one write.
public struct AiChangelogActivityRow: Sendable, Equatable {
  /// An item of the write. `name` is its current name, or the one the row recorded when
  /// the item is gone; nil when neither is known.
  public struct Item: Sendable, Equatable {
    public let id: String
    public let name: String?
    /// True for a task in the Trash, which every list of tasks leaves out.
    public let isArchived: Bool
    /// True for a task that is completed or cancelled now.
    public let isFinished: Bool
    /// True when the item is no longer stored.
    public let isGone: Bool
    /// The log row to compare and undo this item's change by. Nil when the log did not keep the item
    /// before and after, or an update moved nothing its kind's ``AiChangelogComparison`` covers.
    public let changeID: String?
  }

  public let id: String
  public let timestamp: String
  public let operation: String
  public let entityType: EntityKind
  public let mcpTool: String?
  /// Every item of a batch, or the one item of a single write.
  public let items: [Item]
}

/// What a recorded update of one kind of item can be compared by.
public struct AiChangelogComparison: Sendable, Encodable {
  /// The keys of the recorded item. An update that moved none of them has nothing to compare.
  public let keys: [String]
  /// Keys that must be empty before and after: those of an item too entangled to be put back.
  public let empty: [String]
  /// Keys that must be the same before and after in an item with a value under `having`.
  public let fixed: Fixed?

  public struct Fixed: Sendable, Encodable {
    public let having: String
    public let keys: [String]

    public init(having: String, keys: [String]) {
      self.having = having
      self.keys = keys
    }
  }

  public init(keys: [String], empty: [String] = [], fixed: Fixed? = nil) {
    self.keys = keys
    self.empty = empty
    self.fixed = fixed
  }
}

extension AiChangelogQueryRepo {
  /// Where the current name of an item is stored. A habit's reminder is named after its habit.
  private static let activityNames: [EntityKind: (table: String, column: String)] = [
    .task: ("tasks", "title"),
    .list: ("lists", "name"),
    .habit: ("habits", "name"),
    .habitReminderPolicy: ("habits", "name"),
    .calendarEvent: ("calendar_events", "title"),
    .tag: ("tags", "display_name"),
    .memory: ("memories", "key"),
  ]

  /// Kinds whose identifier is what people know them by: a memory's title or a day.
  private static let activityKindsNamedByID: Set<EntityKind> = [
    .memory, .dailyReview, .dailyBriefing, .dailySchedule, .preference,
  ]

  /// The newest assistant writes to items a person knows, newest first.
  ///
  /// Leaves out the bookkeeping beside them: the state of this device, where a suggestion waits
  /// for its answer, the boundary records an edited event series needs, and the single days of a
  /// series that go when the whole series is changed or deleted. A restored data file is the work of
  /// the person who restored it.
  ///
  /// `limit` counts writes, so a batch is never cut in two. Its rows share a timestamp and are next to
  /// each other in the log's order, which is read only as far as needed.
  public static func listActivity(
    _ db: Database, limit: Int, comparing comparisons: [EntityKind: AiChangelogComparison] = [:]
  ) throws -> [AiChangelogActivityRow] {
    precondition(limit > 0, "the activity limit must be > 0")
    let kinds = Set(activityNames.keys).union(activityKindsNamedByID).map(\.rawValue).sorted()
    let cursor = try Row.fetchCursor(
      db,
      sql: """
        SELECT ac.id, ac.timestamp, ac.operation, ac.entity_type, ac.entity_id, ac.mcp_tool, ac.summary,
               ac.before_json IS NOT NULL AND ac.after_json IS NOT NULL
                 AND json_extract(ac.before_json, '$._lorvex_truncated') IS NULL
                 AND json_extract(ac.after_json, '$._lorvex_truncated') IS NULL AND (
                 ac.operation NOT IN ('update', 'upsert') OR (
                   EXISTS (
                     SELECT 1 FROM json_each(ac_rules.value, '$.keys') k
                     WHERE json_extract(ac.before_json, '$.' || k.value)
                       IS NOT json_extract(ac.after_json, '$.' || k.value))
                   AND NOT EXISTS (
                     SELECT 1 FROM json_each(ac_rules.value, '$.empty') k
                     WHERE COALESCE(json_extract(ac.before_json, '$.' || k.value),
                                    json_extract(ac.after_json, '$.' || k.value)) IS NOT NULL)
                   AND NOT EXISTS (
                     SELECT 1 FROM json_each(ac_rules.value, '$.fixed.keys') k
                     WHERE COALESCE(
                         json_extract(ac.before_json, '$.' || json_extract(ac_rules.value, '$.fixed.having')),
                         json_extract(ac.after_json, '$.' || json_extract(ac_rules.value, '$.fixed.having')))
                       IS NOT NULL
                       AND json_extract(ac.before_json, '$.' || k.value)
                         IS NOT json_extract(ac.after_json, '$.' || k.value))))
                 AS can_compare,
               COALESCE(json_extract(ac.after_json, '$.title'), json_extract(ac.after_json, '$.name'),
                        json_extract(ac.before_json, '$.title'), json_extract(ac.before_json, '$.name'))
                 AS recorded_name
        FROM ai_changelog ac LEFT JOIN json_each(?) ac_rules ON ac_rules.key = ac.entity_type
        WHERE \(AiChangelogActorFilter.assistantActorFilterSql(forAlias: "ac"))
          AND ac.initiated_by IS NOT 'import'
          AND ac.entity_type IN (SELECT value FROM json_each(?))
          AND NOT (ac.operation = 'delete'
            AND json_extract(ac.before_json, '$.recurrence_instance_date') IS NOT NULL)
        ORDER BY ac.timestamp DESC, ac.id DESC
        """,
      arguments: [
        try json(Dictionary(uniqueKeysWithValues: comparisons.map { ($0.key.rawValue, $0.value) })),
        try json(kinds),
      ])
    var writes: [[Row]] = []
    while let row = try cursor.next()?.copy() {
      if let last = writes.last?.last, isSameBatch(last, row) {
        writes[writes.count - 1].append(row)
      } else if writes.count < limit {
        writes.append([row])
      } else {
        break
      }
    }

    var batches: [String: [String]] = [:]
    let members = try Row.fetchAll(
      db,
      sql: """
        SELECT changelog_id, entity_id FROM ai_changelog_entities
        WHERE changelog_id IN (SELECT value FROM json_each(?)) ORDER BY rowid
        """,
      arguments: [try json(writes.joined().map { $0["id"] as String })])
    for member in members { batches[member["changelog_id"], default: []].append(member["entity_id"]) }

    var itemIDs: [EntityKind: Set<String>] = [:]
    for row in writes.joined() {
      guard let kind = EntityKind.parse(row["entity_type"]) else { continue }
      itemIDs[kind, default: []].formUnion(ids(of: row, batches))
    }
    var names: [EntityKind: [String: (name: String, isArchived: Bool, isFinished: Bool)]] = [:]
    for (kind, ids) in itemIDs {
      guard let source = activityNames[kind] else { continue }
      let state = kind == .task ? "archived_at IS NOT NULL, status IN ('completed', 'cancelled')" : "0, 0"
      // The log knows a memory by its title.
      let id = kind == .memory ? "key" : "id"
      let found = try Row.fetchAll(
        db,
        sql: """
          SELECT \(id), \(source.column), \(state) FROM \(source.table)
          WHERE \(id) IN (SELECT value FROM json_each(?))
          """,
        arguments: [try json(Array(ids))])
      for item in found { names[kind, default: [:]][item[0]] = (item[1], item[2], item[3]) }
    }

    return writes.compactMap { rows in
      guard let first = rows.last, let kind = EntityKind.parse(first["entity_type"]) else { return nil }
      // The log is read newest first; the items of a batch go in the order they were asked for. One
      // write can log an item more than once, such as for each line added to its checklist.
      var seen = Set<String>()
      let items = rows.reversed().flatMap { row in
        let ids = ids(of: row, batches)
        // Only a row about one item records it, so only there does a missing name have a fallback.
        let recorded = ids.count == 1 ? row["recorded_name"] ?? quotedName(in: row["summary"]) : nil
        return ids.map { id in
          let current = names[kind]?[id]
          let name = activityKindsNamedByID.contains(kind) ? id : current?.name ?? recorded
          return AiChangelogActivityRow.Item(
            id: id, name: name, isArchived: current?.isArchived ?? false,
            isFinished: current?.isFinished ?? false,
            // A memory no longer under the title a row has may only have another title since.
            isGone: current == nil
              && (kind == .memory ? row["operation"] == "delete" : !activityKindsNamedByID.contains(kind)),
            changeID: ids.count == 1 && row["can_compare"] ? row["id"] : nil)
        }
      }.filter { seen.insert($0.id).inserted }
      return AiChangelogActivityRow(
        id: first["id"], timestamp: first["timestamp"], operation: first["operation"], entityType: kind,
        mcpTool: first["mcp_tool"], items: items)
    }
  }

  /// A batch tool writes everything in one transaction, whose rows carry one timestamp.
  private static func isSameBatch(_ row: Row, _ other: Row) -> Bool {
    let tool: String? = row["mcp_tool"]
    return tool?.hasPrefix("batch_") == true
      && ["timestamp", "mcp_tool", "operation", "entity_type"].allSatisfy {
        row[$0] as String? == other[$0] as String?
      }
  }

  /// The items of one row: those listed beside it, or the one it names itself. A saved schedule lists
  /// the tasks it timed, and is about its day.
  private static func ids(of row: Row, _ batches: [String: [String]]) -> [String] {
    let single: String? = row["entity_id"]
    if row["entity_type"] == EntityName.dailySchedule { return [single].compactMap { $0 } }
    return batches[row["id"]] ?? [single].compactMap { $0 }
  }

  /// The name in a summary such as `Deleted task 'Water the plants'`. A row that kept nothing
  /// else of a deleted item still has it there, unless it holds the item's identifier.
  static func quotedName(in summary: String) -> String? {
    guard let open = summary.firstIndex(of: "'"), let close = summary.lastIndex(of: "'"), open < close
    else { return nil }
    let name = String(summary[summary.index(after: open)..<close])
    return name.isEmpty || UUID(uuidString: name) != nil ? nil : name
  }

  private static func json(_ values: some Encodable) throws -> String {
    String(decoding: try JSONEncoder().encode(values), as: UTF8.self)
  }
}
