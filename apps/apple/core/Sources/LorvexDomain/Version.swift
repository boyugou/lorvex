/// Version constants for the Lorvex system — the single source of truth for
/// sync protocol, schema management, and UI display.
public enum LorvexVersion {
  /// Application version string.
  public static let appVersion = "1.0.0"
  /// Payload schema version for sync envelopes.
  public static let payloadSchemaVersion: UInt32 = 5

  /// Only tasks carrying explicit releases need v5. The two routine
  /// preferences need v4, and other ordinary writes keep their v3 shape.
  public static func compatiblePayloadVersion(
    for kind: EntityKind, id: String, version: UInt32 = payloadSchemaVersion,
    hasTaskRecurrenceReleases: Bool = false
  ) -> UInt32 {
    let compatibleVersion: UInt32
    if version == 5, !(kind == .task && hasTaskRecurrenceReleases) {
      compatibleVersion = 4
    } else {
      compatibleVersion = version
    }
    if compatibleVersion == 4,
      !(kind == .preference
        && (id == PreferenceKeys.prefMorningRoutine || id == PreferenceKeys.prefEveningRoutine))
    {
      return 3
    }
    return compatibleVersion
  }
}
