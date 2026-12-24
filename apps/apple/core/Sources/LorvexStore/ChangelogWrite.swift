import Foundation
import GRDB
import LorvexDomain

/// The `ai_changelog` row INSERT, the `before_json` / `after_json` size cap,
/// the `summary` control-character / length sanitizer, and the
/// `ai_changelog_entities` per-row entity-id registry — the WRITE side of the
/// audit trail. The read side lives in ``AiChangelogQueryRepo``.
public enum ChangelogWrite {

  /// Per-snapshot cap for `before_json` / `after_json` payloads, in bytes.
  /// Over-budget payloads become a valid JSON sentinel containing a bounded
  /// preview and the original byte count. Keeping the stored value parseable is
  /// part of the sync payload contract; a raw prefix plus `…` is not JSON.
  public static let maxChangelogStateJsonBytes = 4000

  /// The cap for a change that can be undone. It has room for the longest notes a task can hold, since
  /// the log is the only place that keeps what an assistant wrote over.
  public static let maxUndoableStateJsonBytes = 250_000

  /// Maximum character count for an `ai_changelog.summary` cell after
  /// sanitization.
  public static let maxChangelogSummaryLen = 512

  /// All scalar fields stamped on an `ai_changelog` row by canonical write
  /// surfaces. `entityIds` holds the batch / bulk entity set persisted into the
  /// `ai_changelog_entities` join table; it is empty when the row covers only a
  /// single `entityId` (or zero entities).
  public struct ChangelogRow: Sendable {
    public var id: String
    public var timestamp: String
    public var operation: String
    public var entityType: String
    public var entityId: String?
    public var entityIds: [String]
    public var summary: String
    public var initiatedBy: String
    public var mcpTool: String?
    public var sourceDeviceId: String
    public var beforeJson: String?
    public var afterJson: String?

    public init(
      id: String,
      timestamp: String,
      operation: String,
      entityType: String,
      entityId: String? = nil,
      entityIds: [String] = [],
      summary: String,
      initiatedBy: String,
      mcpTool: String? = nil,
      sourceDeviceId: String,
      beforeJson: String? = nil,
      afterJson: String? = nil
    ) {
      self.id = id
      self.timestamp = timestamp
      self.operation = operation
      self.entityType = entityType
      self.entityId = entityId
      self.entityIds = entityIds
      self.summary = summary
      self.initiatedBy = initiatedBy
      self.mcpTool = mcpTool
      self.sourceDeviceId = sourceDeviceId
      self.beforeJson = beforeJson
      self.afterJson = afterJson
    }
  }

  /// Insert one row into `ai_changelog` and replace its entity-id registry.
  public static func writeChangelogRow(_ db: Database, _ row: ChangelogRow) throws {
    try db.execute(
      sql: """
        INSERT INTO ai_changelog (
          id, timestamp, operation, entity_type, entity_id, summary,
          initiated_by, mcp_tool, source_device_id, before_json, after_json
        ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
        """,
      arguments: [
        row.id,
        row.timestamp,
        row.operation,
        row.entityType,
        row.entityId,
        row.summary,
        row.initiatedBy,
        row.mcpTool,
        row.sourceDeviceId,
        row.beforeJson,
        row.afterJson,
      ])
    try replaceChangelogEntities(db, changelogId: row.id, entityIds: row.entityIds)
  }

  /// Replace the changelog row's full entity-id registry with the provided
  /// list. An empty list clears the registry. `INSERT OR IGNORE` silently
  /// tolerates duplicate `(changelog_id, entity_id)` pairs in the input.
  public static func replaceChangelogEntities(
    _ db: Database, changelogId: String, entityIds: [String]
  ) throws {
    try db.execute(
      sql: "DELETE FROM ai_changelog_entities WHERE changelog_id = ?1",
      arguments: [changelogId])
    guard !entityIds.isEmpty else { return }
    let stmt = try db.makeStatement(
      sql: "INSERT OR IGNORE INTO ai_changelog_entities (changelog_id, entity_id) VALUES (?1, ?2)")
    for id in entityIds {
      try stmt.execute(arguments: [changelogId, id])
    }
  }

  /// Parse a wire-form JSON array of strings. `nil`, `""`, and whitespace-only
  /// input all return the empty array. Invalid JSON surfaces as
  /// ``StoreError/validation(_:)``.
  public static func parseEntityIdsJson(_ raw: String?) throws -> [String] {
    guard let raw else { return [] }
    if raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return [] }
    guard case .array(let elements)? = JSONValue.parse(raw) else {
      throw StoreError.validation("invalid ai_changelog entity_ids JSON: \(raw)")
    }
    var out: [String] = []
    out.reserveCapacity(elements.count)
    for element in elements {
      guard case .string(let s) = element else {
        throw StoreError.validation("invalid ai_changelog entity_ids JSON: \(raw)")
      }
      out.append(s)
    }
    return out
  }

  /// Sanitize a human-readable summary at the audit-write boundary: collapse
  /// every control character to a single space, collapse runs of whitespace,
  /// and cap total length at ``maxChangelogSummaryLen`` characters with a
  /// trailing `…` marker. A summary at exactly the cap is not truncated.
  public static func sanitizeChangelogSummary(_ raw: String) -> String {
    var out = String.UnicodeScalarView()
    var lastWasSpace = false
    var charCount = 0
    var truncated = false
    var iter = raw.unicodeScalars.makeIterator()
    var pending = iter.next()
    while let ch = pending {
      pending = iter.next()
      let replacement: Unicode.Scalar = isControlScalar(ch) ? " " : ch
      if replacement == " " && lastWasSpace { continue }
      lastWasSpace = replacement == " "
      out.append(replacement)
      charCount += 1
      if charCount >= maxChangelogSummaryLen {
        truncated = pending != nil
        break
      }
    }
    let trimmed = String(String.UnicodeScalarView(out)).reversedTrimmedTrailingSpaces()
    if truncated {
      var capped = String(trimmed.prefix(maxChangelogSummaryLen - 1))
      capped.append("…")
      return capped
    }
    return trimmed
  }

  /// The key under which both snapshots of a change name the values left out of them.
  public static let omittedKey = "_lorvex_omitted"

  /// The values of an item that can be long and that nothing needs from a change that left them alone.
  private static let omissible = ["body", "ai_notes", "raw_input", "description", "checklist_items"]

  /// Serialize an item as it was before and after a change, each within the byte budget.
  ///
  /// An undo and a comparison need only what the change moved. When the pair is over the budget, the
  /// longest of the values the change left alone are taken out of both, and named under
  /// ``omittedKey``. A pair that is still too large is kept up to ``maxUndoableStateJsonBytes`` when
  /// the change can be undone, and cut to sentinels otherwise.
  public static func encodeStateJson(
    before: JSONValue?, after: JSONValue?, isUndoable: Bool = false
  ) throws -> (before: String?, after: String?) {
    guard case .object(var old)? = before, case .object(var new)? = after else {
      return (try encodeStateJson(before), try encodeStateJson(after))
    }
    var unmoved: [(key: String, bytes: Int)] = []
    for key in omissible {
      guard let value = old[key], value == new[key] else { continue }
      unmoved.append((key, try canonicalizeJSON(value).utf8.count))
    }
    unmoved.sort { $0.bytes > $1.bytes }

    var omitted: [JSONValue] = []
    while true {
      let state = (before: try canonicalizeJSON(.object(old)), after: try canonicalizeJSON(.object(new)))
      let bytes = max(state.before.utf8.count, state.after.utf8.count)
      if bytes <= maxChangelogStateJsonBytes { return state }
      guard omitted.count < unmoved.count else {
        if isUndoable, bytes <= maxUndoableStateJsonBytes { return state }
        break
      }
      let key = unmoved[omitted.count].key
      omitted.append(.string(key))
      (old[key], new[key]) = (nil, nil)
      (old[omittedKey], new[omittedKey]) = (.array(omitted), .array(omitted))
    }
    return (try encodeStateJson(before), try encodeStateJson(after))
  }

  /// Serialize a state snapshot to a size-capped JSON string. Returns `nil`
  /// when the input is `nil`. An over-budget payload is replaced by a valid
  /// JSON sentinel whose `preview` ends in `…`; downstream readers can therefore
  /// distinguish truncation without violating the manifest's `json-string`
  /// invariant or failing an entire outbound transaction.
  public static func encodeStateJson(_ value: JSONValue?) throws -> String? {
    guard let value else { return nil }
    let raw = try canonicalizeJSON(value)
    if raw.utf8.count <= maxChangelogStateJsonBytes { return raw }

    // `defer_history` reads the reason and the note of a deferral from here, so they stay readable.
    var kept: [String: JSONValue] = [:]
    if case .object(let object) = value {
      kept = object.filter { $0.key == AiChangelogDeferHistory.deferDetailKey }
    }
    let shortened = try kept.isEmpty ? nil : truncationSentinel(raw, keeping: kept)
    guard let sentinel = try shortened ?? truncationSentinel(raw, keeping: [:]) else {
      throw StoreError.invariant("changelog truncation sentinel exceeds byte budget")
    }
    return sentinel
  }

  /// The longest sentinel for `raw` within the byte budget; nil when `kept` leaves no room for one.
  private static func truncationSentinel(_ raw: String, keeping kept: [String: JSONValue]) throws -> String? {
    // Binary-search a Unicode-scalar prefix because JSON string escaping can
    // expand quotes, backslashes, and controls. Measuring the final canonical
    // sentinel on every probe is the only reliable byte-budget calculation.
    let scalars = Array(raw.unicodeScalars)
    var lowerBound = 0
    var upperBound = scalars.count
    var best: String?
    while lowerBound <= upperBound {
      let count = lowerBound + (upperBound - lowerBound) / 2
      var sentinel = kept
      sentinel["_lorvex_truncated"] = .bool(true)
      sentinel["original_bytes"] = .int(Int64(raw.utf8.count))
      sentinel["preview"] = .string(String(String.UnicodeScalarView(scalars.prefix(count))) + "…")
      let candidate = try canonicalizeJSON(.object(sentinel))
      if candidate.utf8.count <= maxChangelogStateJsonBytes {
        best = candidate
        lowerBound = count + 1
      } else {
        if count == 0 { break }
        upperBound = count - 1
      }
    }
    return best
  }

  private static func isControlScalar(_ s: Unicode.Scalar) -> Bool {
    // Unicode general category Cc control characters (C0 + C1).
    s.value < 0x20 || (s.value >= 0x7F && s.value <= 0x9F)
  }

}

extension String {
  /// Drop trailing scalars whose Unicode `White_Space` property is set.
  fileprivate func reversedTrimmedTrailingSpaces() -> String {
    var scalars = Array(unicodeScalars)
    while let last = scalars.last, last.properties.isWhitespace {
      scalars.removeLast()
    }
    return String(String.UnicodeScalarView(scalars))
  }
}
