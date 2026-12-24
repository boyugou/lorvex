import LorvexCore
import LorvexDomain
import MCP

extension CoreBridgeClient {
  func loadAIChangelog(
    limit: Int?,
    offset: Int?,
    entityType: String?,
    operation: String?,
    entityID: String?,
    since: String?
  ) async throws -> Value {
    let changelog = try await service.loadAIChangelog(
      limit: limit,
      offset: offset,
      entityType: entityType,
      operation: operation,
      entityID: entityID,
      since: since)
    let entries = changelog.entries.map { entry -> Value in
      // A memory entry's id is its key, free text an assistant chose, so it is
      // fenced like the key a memory read returns. Every other entity's id is
      // a generated one.
      let entityID = entry.entityId.map { id in
        Value.string(entry.entityType == EntityName.memory ? SecurityFencing.fence(id) : id)
      }
      return .object([
        "id": .string(entry.id),
        "timestamp": entry.timestamp.map(Value.string) ?? .null,
        "entity_type": .string(entry.entityType),
        "operation": .string(entry.operation),
        "entity_id": entityID ?? .null,
        "summary": .string(entry.summary),
        "initiated_by": entry.initiatedBy.map(Value.string) ?? .null,
        "mcp_tool": entry.mcpTool.map(Value.string) ?? .null,
        // A candidate still needs a complete, eligible snapshot at undo time.
        "undoable": .bool(entry.isUndoable),
      ])
    }
    // The changelog snapshot is an offset-paged stream with no precomputed
    // total: when this page isn't truncated, `offset + returned` is the exact
    // total; when it is, the total is unknown, so `total_matching` is null.
    let resolvedOffset = offset ?? 0
    let total = changelog.truncated ? nil : resolvedOffset + entries.count
    return MCPPagination.object(
      domain: ["entries": .array(entries)],
      totalMatching: total, returned: entries.count, limit: limit ?? 50,
      offset: resolvedOffset, nextOffset: changelog.nextOffset, truncated: changelog.truncated)
  }

  func undoAIChange(changelogID: String) async throws -> Value {
    let result = try await service.undoAIChange(changelogID: changelogID)
    var value: [String: Value] = [
      "reverted": .array(result.reverted.map(Value.string)),
      "kept": .array(result.kept.map(Value.string)),
    ]
    switch result.subject {
    case .task(let task):
      value["entity_type"] = .string("task")
      value["task"] = Self.writtenTaskValue(task)
    case .calendarEvent(let event):
      value["entity_type"] = .string("calendar_event")
      value["event"] = Self.calendarEventValue(from: event)
    case .list(let list):
      value["entity_type"] = .string(EntityName.list)
      value["list"] = Self.listValue(from: list)
    case .habit(let habit):
      value["entity_type"] = .string(EntityName.habit)
      value["habit"] = Self.habitValue(from: habit)
    case .memory(let memory):
      value["entity_type"] = .string(EntityName.memory)
      value["memory"] = SecurityFencing.fenceMemoryKey(Self.memoryValue(from: memory))
    }
    return .object(value)
  }

  func loadRecentLogs(
    limit: Int?,
    offset: Int?,
    since: String?,
    level: String?,
    levels: [String]?,
    source: String?,
    sources: [String]?,
    includeDetails: Bool?,
    redact: Bool?
  ) async throws -> Value {
    // Fold the singular `level`/`source` into the plural filters (nil = no filter).
    let mergedLevels = Self.mergeFilter(level, levels)
    let mergedSources = Self.mergeFilter(source, sources)
    let resolvedLimit = limit ?? 100
    let resolvedOffset = offset ?? 0
    let withDetails = includeDetails ?? false

    let page = try await service.loadRecentLogs(
      limit: resolvedLimit, offset: resolvedOffset, since: since,
      levels: mergedLevels, sources: mergedSources, redact: redact ?? true)

    let entries = page.entries.map { entry -> Value in
      var object: [String: Value] = [
        "id": .string(entry.id),
        "timestamp": entry.timestamp.map(Value.string) ?? .null,
        "source": .string(entry.source),
        "level": .string(entry.level.rawValue),
        "summary": .string(entry.summary),
      ]
      if withDetails {
        object["details"] = entry.details.map(Value.string) ?? .null
      }
      return .object(object)
    }
    let returned = page.entries.count
    let truncated = resolvedOffset + returned < page.totalMatching
    let sourceCounts: Value = .object(page.sourceCounts.mapValues(Value.int))
    return MCPPagination.object(
      domain: [
        "redaction_applied": .bool(page.redactionApplied),
        "details_included": .bool(withDetails),
        "source_counts": sourceCounts,
        "malformed_source_counts": .object([:]),
        "entries": .array(entries),
      ],
      totalMatching: page.totalMatching, returned: returned, limit: resolvedLimit,
      offset: resolvedOffset, nextOffset: truncated ? resolvedOffset + returned : nil,
      truncated: truncated)
  }

  /// Fold a singular filter value into an optional plural list; returns nil
  /// (no filter) when both are absent, deduping while preserving order.
  private static func mergeFilter(_ single: String?, _ many: [String]?) -> [String]? {
    var out: [String] = many ?? []
    if let single, !out.contains(single) { out.append(single) }
    return out.isEmpty ? nil : out
  }
}
