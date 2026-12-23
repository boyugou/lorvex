import Foundation

/// What this device's last successful EventKit reads cover. Cached intervals
/// describe the calendars selected at fetch time and make no claim of freshness.
public struct EventKitCacheCoverage: Equatable, Sendable {
  public enum Status: String, Sendable {
    case unavailable
    case excluded
    case unknown
    case partial
    case cached
  }

  /// Why the status is `unavailable`.
  public enum Gap: String, Sendable {
    /// The user shares no Apple Calendar events with assistants.
    case notShared = "not_shared"
    /// Lorvex has no access to Apple Calendar on this device, or the user has
    /// not turned it on.
    case notConnected = "not_connected"
    /// Access is on, and the last read failed.
    case readFailed = "read_failed"
  }

  public let status: Status
  public let gap: Gap?
  /// Nonoverlapping observed intervals clipped to the request. Each end is exclusive.
  public let observed: [DateInterval]

  public init(status: Status, gap: Gap? = nil, observed: [DateInterval] = []) {
    self.status = status
    self.gap = gap
    self.observed = observed
  }
}
