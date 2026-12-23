import Foundation
import GRDB
import LorvexDomain

/// One recorded assistant write with the items it is about, by name.
public struct AiChangelogActivityRow: Sendable, Equatable {
  /// An item of the write. `name` is its current name, or the one the row recorded when
  /// the item is gone; nil when neither is known.
  public struct Item: Sendable, Equatable {
    public let id: String
    public let name: String?
    /// The day an event starts on, `YYYY-MM-DD`; nil for other items and for one that is gone.
    public let day: String?
    /// True for a task in the Trash, which every list of tasks leaves out.
    public let isArchived: Bool
    /// True when the item is no longer stored.
    public let isGone: Bool
  }

  public let id: String
  public let timestamp: String
  public let operation: String
  public let entityType: EntityKind
  public let mcpTool: String?
  /// Every item of a batch, or the one item of a single write.
  public let items: [Item]
  /// True when the row recorded the item before and after the change, and an update moved something
  /// its kind's ``AiChangelogComparison`` covers.
  public let canCompare: Bool
}

/// What a recorded update of one kind of item can be compared by.
public struct AiChangelogComparison: Sendable, Encodable {
  /// The keys of the recorded item. An update that moved none of them has nothing to compare.
  public let keys: [String]
  /// Keys that must be empty before and after: those of an item too entangled to be put back.
  public let empty: [String]

  public init(keys: [String], empty: [String] = []) {
    self.keys = keys
    self.empty = empty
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
  public static func listActivity(
    _ db: Database, limit: Int, comparing comparisons: [EntityKind: AiChangelogComparison] = [:]
  ) throws -> [AiChangelogActivityRow] {
    precondition(limit > 0, "the activity limit must be > 0")
    let kinds = Set(activityNames.keys).union(activityKindsNamedByID).map(\.rawValue).sorted()
    let rows = try Row.fetchAll(
      db,
      sql: """
        SELECT ac.id, ac.timestamp, ac.operation, ac.entity_type, ac.entity_id, ac.mcp_tool, ac.summary,
               ac.before_json IS NOT NULL AND ac.after_json IS NOT NULL AND (
                 ac.operation <> 'update' OR (
                   EXISTS (
                     SELECT 1 FROM json_each(ac_rules.value, '$.keys') k
                     WHERE json_extract(ac.before_json, '$.' || k.value)
                       IS NOT json_extract(ac.after_json, '$.' || k.value))
                   AND NOT EXISTS (
                     SELECT 1 FROM json_each(ac_rules.value, '$.empty') k
                     WHERE COALESCE(json_extract(ac.before_json, '$.' || k.value),
                                    json_extract(ac.after_json, '$.' || k.value)) IS NOT NULL)))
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
        LIMIT ?
        """,
      arguments: [
        try json(Dictionary(uniqueKeysWithValues: comparisons.map { ($0.key.rawValue, $0.value) })),
        try json(kinds), limit,
      ])

    var batches: [String: [String]] = [:]
    let members = try Row.fetchAll(
      db,
      sql: """
        SELECT changelog_id, entity_id FROM ai_changelog_entities
        WHERE changelog_id IN (SELECT value FROM json_each(?)) ORDER BY rowid
        """,
      arguments: [try json(rows.map { $0["id"] as String })])
    for member in members { batches[member["changelog_id"], default: []].append(member["entity_id"]) }

    var itemIDs: [EntityKind: Set<String>] = [:]
    let parsed = rows.compactMap { row -> (row: Row, kind: EntityKind, ids: [String])? in
      guard let kind = EntityKind.parse(row["entity_type"]) else { return nil }
      let single: String? = row["entity_id"]
      let ids = batches[row["id"]] ?? [single].compactMap { $0 }
      itemIDs[kind, default: []].formUnion(ids)
      return (row, kind, ids)
    }
    var names: [EntityKind: [String: (name: String, day: String?, isArchived: Bool)]] = [:]
    for (kind, ids) in itemIDs {
      guard let source = activityNames[kind] else { continue }
      let day = kind == .calendarEvent ? "start_date" : "NULL"
      let isArchived = kind == .task ? "archived_at IS NOT NULL" : "0"
      let found = try Row.fetchAll(
        db,
        sql: """
          SELECT id, \(source.column), \(day), \(isArchived) FROM \(source.table)
          WHERE id IN (SELECT value FROM json_each(?))
          """,
        arguments: [try json(Array(ids))])
      for item in found { names[kind, default: [:]][item[0]] = (item[1], item[2], item[3]) }
    }

    return parsed.map { row, kind, ids in
      // Only a single write records its item, so only there does a missing name have a fallback.
      let recorded = ids.count == 1 ? row["recorded_name"] ?? quotedName(in: row["summary"]) : nil
      return AiChangelogActivityRow(
        id: row["id"], timestamp: row["timestamp"], operation: row["operation"], entityType: kind,
        mcpTool: row["mcp_tool"],
        items: ids.map { id in
          let current = names[kind]?[id]
          let name = activityKindsNamedByID.contains(kind) ? id : current?.name ?? recorded
          return .init(
            id: id, name: name, day: current?.day, isArchived: current?.isArchived ?? false,
            isGone: current == nil && !activityKindsNamedByID.contains(kind))
        },
        canCompare: row["can_compare"])
    }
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
