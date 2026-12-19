import Foundation
import LorvexDomain

/// The newest released authorization per deterministic successor. Keeping the
/// authorization clock distinguishes a released occurrence from a later
/// generation that reuses the same task ID.
public enum TaskRecurrenceReleases {
  public static let payloadKey = "recurrence_release_versions"

  public static func decode(_ raw: String?, through rowVersion: Hlc) throws -> [String: Hlc] {
    guard let raw else { return [:] }
    guard let value = JSONValue.parse(raw) else {
      throw StoreError.validation("invalid recurrence release JSON")
    }
    return try decode(value, through: rowVersion)
  }

  public static func decode(_ value: JSONValue, through rowVersion: Hlc) throws -> [String: Hlc] {
    guard case .array(let entries) = value else {
      throw StoreError.validation("recurrence_release_versions must be an array")
    }
    var releases: [String: Hlc] = [:]
    for entry in entries {
      guard case .object(let fields) = entry, fields.count == 2,
        case .string(let id)? = fields["successor_id"],
        UUID(uuidString: id)?.uuidString.lowercased() == id,
        case .string(let stamp)? = fields["authorized_through"],
        let authorization = try? Hlc.parseCanonical(stamp), authorization <= rowVersion
      else {
        throw StoreError.validation("invalid recurrence successor release")
      }
      releases[id] = max(releases[id] ?? authorization, authorization)
    }
    return releases
  }

  public static func encode(_ releases: [String: Hlc]) throws -> String? {
    guard !releases.isEmpty else { return nil }
    return try canonicalizeJSON(
      .array(
        releases.sorted { $0.key < $1.key }.map { id, stamp in
          .object(["successor_id": .string(id), "authorized_through": .string(stamp.description)])
        }))
  }

  public static func hasReleases(in payload: JSONValue) -> Bool {
    guard case .object(let fields) = payload,
      case .array(let entries)? = fields[payloadKey]
    else { return false }
    return !entries.isEmpty
  }
}
