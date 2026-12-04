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

  public let status: Status
  /// Nonoverlapping observed intervals clipped to the request. Each end is exclusive.
  public let observed: [DateInterval]

  public init(status: Status, observed: [DateInterval] = []) {
    self.status = status
    self.observed = observed
  }
}
