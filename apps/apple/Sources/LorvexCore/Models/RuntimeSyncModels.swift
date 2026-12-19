public struct SyncStatusSnapshot: Equatable, Sendable {
  public var backend: String
  public var pendingCount: Int
  public var retryingCount: Int
  public var failedCount: Int
  /// Outstanding iCloud records, including retry waits and future-version holds.
  public var cloudOutstandingCount: Int
  /// Outstanding iCloud records that failed an attempt or are on hold.
  public var cloudWaitingCount: Int
  /// Received record versions still parked for a dependency or a newer app.
  public var inboundDeferredCount: Int
  /// Incoming versions rejected on apply or after exhausting deferred retries.
  public var inboundQuarantinedCount: Int

  /// Waiting for a dependency is routine. Only warn about versions the
  /// app could not apply, without exposing their contents in Settings.
  public var incomingChangeWarning: String? {
    guard inboundQuarantinedCount > 0 else { return nil }
    return String(
      localized: "sync.incoming.rejected",
      defaultValue:
        "Some iCloud changes couldn’t be applied. If something is missing, check the device where you last edited it.",
      table: "Localizable", bundle: CoreL10n.bundle)
  }

  /// `created_at` of the oldest still-pending outbox row (nil when none pending).
  public var oldestPendingAt: String?
  /// `created_at` of the newest still-pending outbox row (nil when none pending).
  public var newestPendingAt: String?
  public var lastSyncedAt: String?
  public var lastError: String?
  public var deviceID: String?
  /// True when the core has recorded the `reseed_required` sync checkpoint:
  /// horizon GC hard-deleted un-applied inbound data, so this device is more
  /// than the full-resync horizon behind and can only recover the lost records
  /// by reseeding from a full resync. The core clears the marker on its own
  /// after a successful full-resync backfill.
  public var reseedRequired: Bool

  public init(
    backend: String,
    pendingCount: Int,
    retryingCount: Int,
    failedCount: Int,
    cloudOutstandingCount: Int? = nil,
    cloudWaitingCount: Int? = nil,
    inboundDeferredCount: Int = 0,
    inboundQuarantinedCount: Int = 0,
    oldestPendingAt: String? = nil,
    newestPendingAt: String? = nil,
    lastSyncedAt: String?,
    lastError: String?,
    deviceID: String?,
    reseedRequired: Bool = false
  ) {
    self.backend = backend
    self.pendingCount = pendingCount
    self.retryingCount = retryingCount
    self.failedCount = failedCount
    self.cloudOutstandingCount = cloudOutstandingCount ?? (pendingCount + failedCount)
    self.cloudWaitingCount = cloudWaitingCount ?? (retryingCount + failedCount)
    self.inboundDeferredCount = inboundDeferredCount
    self.inboundQuarantinedCount = inboundQuarantinedCount
    self.oldestPendingAt = oldestPendingAt
    self.newestPendingAt = newestPendingAt
    self.lastSyncedAt = lastSyncedAt
    self.lastError = lastError
    self.deviceID = deviceID
    self.reseedRequired = reseedRequired
  }
}
