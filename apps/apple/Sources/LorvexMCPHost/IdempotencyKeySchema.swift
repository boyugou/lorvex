import Foundation
import LorvexDomain
import MCP

/// Shared input-schema fragment for the optional `idempotency_key` argument
/// advertised by write tools.
///
/// A write's ``ToolDefinition`` binds this advertised property to the runtime
/// idempotency policy. The contract: retrying with the same key and identical
/// arguments replays the original result instead of writing again; reusing the
/// key with different arguments is rejected.
enum IdempotencyKeySchema {
  static let propertyName = "idempotency_key"

  static let property: Value = .object([
    "type": .string("string"),
    "minLength": .int(1),
    "maxLength": .int(ToolRegistry.maxIdempotencyKeyBytes),
    "pattern": .string(#"\S"#),
    "description": .string(
      "Fresh opaque key for this write. If it times out, retry with the same key and arguments within 24h."
    ),
  ])

  /// A key identifies an operation, not free text. Never turn a typo, explicit
  /// null or a normalized-away marker into permission to run an unkeyed write.
  static func validate(_ raw: [String: Value], normalized: [String: Value]) throws -> String? {
    for name in raw.keys where name != propertyName {
      if name.lowercased().filter(\.isLetter) == "idempotencykey" {
        throw ValidationError.invalidFormat(
          field: propertyName, expected: "exact spelling idempotency_key", actual: "misspelled key")
      }
    }
    guard let value = raw[propertyName] else { return nil }
    guard case .string(let key) = value, normalized[propertyName] == value,
      !key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    else {
      throw ValidationError.invalidFormat(
        field: propertyName, expected: "a nonblank string without fence markers", actual: "invalid key")
    }
    guard key.utf8.count <= ToolRegistry.maxIdempotencyKeyBytes else {
      throw ValidationError.tooLong(
        field: propertyName, max: ToolRegistry.maxIdempotencyKeyBytes, actual: key.utf8.count)
    }
    return key
  }
}
