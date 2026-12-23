import Foundation
import GRDB
import LorvexDomain
import LorvexStore

/// Device-only observations, separate from events. Even an empty fetch proves
/// something about its window. Old databases have no observations until read.
enum EventKitCacheObservations {
  private static let key = "eventkit_observed_windows_v1"
  private static let retainedReads = 32

  private struct Snapshot: Codable {
    var filter: EventKitCalendarFilter
    /// Kept in fetch order so a distant browse doesn't evict a newer read.
    var windows: [DateInterval]
  }

  private static func snapshot(_ db: Database) throws -> Snapshot? {
    guard
      let raw = try String.fetchOne(
        db, sql: "SELECT value FROM device_state WHERE key = ?", arguments: [key])
    else { return nil }
    return try? JSONDecoder().decode(Snapshot.self, from: Data(raw.utf8))
  }

  static func record(_ db: Database, window: DateInterval, filter: EventKitCalendarFilter) throws {
    guard window.duration > 0 else { return }
    let prior = try snapshot(db)
    var windows = prior?.filter == filter ? prior?.windows ?? [] : []
    windows.removeAll { $0.start >= window.start && $0.end <= window.end }
    windows.append(window)
    let snapshot = Snapshot(filter: filter, windows: Array(windows.suffix(retainedReads)))
    let value = String(decoding: try JSONEncoder().encode(snapshot), as: UTF8.self)
    try db.execute(
      sql: """
        INSERT INTO device_state (key, value) VALUES (?, ?)
        ON CONFLICT(key) DO UPDATE SET value = excluded.value
        """,
      arguments: [key, value])
  }

  static func clear(_ db: Database) throws {
    try db.execute(sql: "DELETE FROM device_state WHERE key = ?", arguments: [key])
  }

  static func coverage(
    _ db: Database, from: String, to: String, timezone: String, includesProvider: Bool
  ) throws -> EventKitCacheCoverage {
    guard includesProvider else { return EventKitCacheCoverage(status: .unavailable, gap: .notShared) }
    let availability = try String.fetchOne(
      db,
      sql: """
        SELECT availability_state FROM provider_scope_runtime_state
        WHERE provider_kind = ? AND provider_scope = ?
        """,
      arguments: [ProviderKind.eventkit, SwiftLorvexCoreService.eventKitScope])
    switch availability {
    case AvailabilityState.enabled: break
    case nil, AvailabilityState.disabled, AvailabilityState.permissionDenied:
      return EventKitCacheCoverage(status: .unavailable, gap: .notConnected)
    default: return EventKitCacheCoverage(status: .unavailable, gap: .readFailed)
    }
    guard
      let request = PlannedDayBridge.instantRange(
        fromLogicalDay: from, throughLogicalDay: to, timezoneName: timezone),
      let snapshot = try snapshot(db)
    else { return EventKitCacheCoverage(status: .unknown) }

    var observed: [DateInterval] = []
    for window in snapshot.windows.sorted(by: { $0.start < $1.start }) {
      let start = max(window.start, request.start)
      let end = min(window.end, request.endExclusive)
      guard start < end else { continue }

      if let last = observed.last, start <= last.end {
        observed[observed.count - 1] = DateInterval(start: last.start, end: max(last.end, end))
      } else {
        observed.append(DateInterval(start: start, end: end))
      }
    }
    guard let first = observed.first else { return EventKitCacheCoverage(status: .unknown) }
    let complete = observed.count == 1 && first.start == request.start && first.end == request.endExclusive
    return EventKitCacheCoverage(status: complete ? .cached : .partial, observed: observed)
  }
}
