import Foundation
import LorvexCloudSync

public typealias MobileCloudSyncActivityState = CloudSyncActivityState

extension MobileStore {
  public var mobileCloudSyncStatusReport: CloudSyncStatusReport {
    return CloudSyncStatusReport(
      mode: cloudSyncMode,
      accountAvailability: cloudKitAccountAvailability,
      pauseReason: cloudSyncPauseReason,
      lastPushAt: lastCloudUploadAt,
      lastPushError: nil,
      lastPullAt: lastCloudSyncRemoteChangeSucceededAt,
      lastPullError: lastCloudSyncRemoteChangeErrorMessage,
      pendingCount: syncStatus?.cloudOutstandingCount ?? 0
    )
  }

  /// Raw ready-row depth for Diagnostics. It includes legacy device-only
  /// rows and excludes parked uploads; Cloud Sync uses the cloud counts.
  public var syncPendingRowCount: Int { syncStatus?.pendingCount ?? 0 }

  /// The subset of ``syncPendingRowCount`` that has already failed at least one
  /// upload attempt.
  ///
  /// Shown beside the pending depth in Settings → Diagnostics because the two
  /// numbers separate the only two ways a queue stays full, and nothing else on
  /// the device does: rows that have been attempted and rejected mean the push
  /// is reaching CloudKit and failing, while a backlog that has never been
  /// attempted means no cycle is running at all.
  public var syncRetryingRowCount: Int { syncStatus?.retryingCount ?? 0 }

  /// Cloud Sync state for the Settings activity line, derived from the queued
  /// row depth and whether anything can currently drain it.
  public var cloudSyncActivityState: MobileCloudSyncActivityState {
    mobileCloudSyncStatusReport.activity(for: syncStatus)
  }

  /// User-facing Cloud Sync backend label derived from the effective
  /// ``cloudSyncMode``: `.off` reads "Off", the word the sync mode picker uses,
  /// and `.live` reads "CloudKit".
  ///
  /// Settings → Diagnostics reads this so its Sync row reflects the live mode
  /// rather than the core's static `backend` placeholder.
  public var cloudSyncBackendLabel: String {
    switch cloudSyncMode {
    case .off:
      return String(
        localized: "settings.sync.backend.disabled", defaultValue: "Off", table: "Localizable",
        bundle: MobileL10n.bundle)
    case .live:
      return String(
        localized: "settings.sync.backend.cloudkit", defaultValue: "CloudKit", table: "Localizable",
        bundle: MobileL10n.bundle)
    }
  }

  /// Queries the iCloud account for the Settings Account row. Only runs while
  /// sync is Live: with sync off Lorvex does not contact iCloud at all, and the
  /// row is hidden, so the value stays `.couldNotDetermine` until the first
  /// controller evaluation after sync is turned on.
  public func refreshCloudKitAccountAvailability() async {
    guard cloudSyncMode == .live, let cloudSyncController else {
      cloudKitAccountAvailability = .couldNotDetermine
      return
    }
    cloudKitAccountAvailability = await cloudSyncController.accountAvailability()
  }

  var settingsSyncSummary: String {
    guard cloudSyncMode == .live else { return cloudSyncBackendLabel }
    if cloudSyncPauseReason != nil {
      return String(
        localized: "settings.sync.paused", defaultValue: "Sync Paused", table: "Localizable", bundle: MobileL10n.bundle)
    }
    if cloudKitAccountAvailability != .available && cloudKitAccountAvailability != .couldNotDetermine {
      return syncAccountValue
    }
    return syncActivityValue ?? cloudSyncBackendLabel
  }

  /// Cloud Sync state for the Status row, or `nil` while the user's chosen mode
  /// is Off — the mode footer already covers that case, and a state line for a
  /// sync that will not run would be noise.
  var syncActivityValue: String? {
    switch cloudSyncActivityState {
    case .disabled:
      return nil
    case .checking:
      return String(
        localized: "settings.sync.status.checking", defaultValue: "Checking…", table: "Localizable",
        bundle: MobileL10n.bundle)
    case .upToDate:
      return String(
        localized: "settings.sync.status.up_to_date", defaultValue: "Up to date",
        table: "Localizable", bundle: MobileL10n.bundle)
    case .syncing:
      return String(
        localized: "settings.sync.status.syncing", defaultValue: "Syncing…", table: "Localizable",
        bundle: MobileL10n.bundle)
    case .waiting:
      return String(
        localized: "settings.sync.status.waiting", defaultValue: "Waiting to sync",
        table: "Localizable", bundle: MobileL10n.bundle)
    }
  }

  var syncAccountValue: String {
    switch cloudKitAccountAvailability {
    case .available:
      return String(
        localized: "settings.sync.account.available", defaultValue: "Available",
        table: "Localizable", bundle: MobileL10n.bundle)
    case .noAccount:
      return String(
        localized: "settings.sync.account.no_account", defaultValue: "Not signed in",
        table: "Localizable", bundle: MobileL10n.bundle)
    case .restricted:
      return String(
        localized: "settings.sync.account.restricted", defaultValue: "Restricted",
        table: "Localizable", bundle: MobileL10n.bundle)
    case .couldNotDetermine:
      return String(
        localized: "settings.sync.account.unknown", defaultValue: "Unknown", table: "Localizable",
        bundle: MobileL10n.bundle)
    case .temporarilyUnavailable:
      return String(
        localized: "settings.sync.account.temporarily_unavailable",
        defaultValue: "Temporarily unavailable", table: "Localizable", bundle: MobileL10n.bundle)
    }
  }

}
