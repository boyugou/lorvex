import Foundation
import LorvexCloudSync

extension AppStore {
  /// Query the live iCloud account status and store it for the Cloud Sync
  /// settings tab. Best-effort: with no sync controller (previews/tests) the
  /// value is left alone, and a failed query reads `.couldNotDetermine`.
  /// With sync off Lorvex does not contact iCloud at all: the value resets to
  /// `.couldNotDetermine`, which the tab shows as "Not checked".
  /// The durable pause reason rides along so the tab's "Sync Paused" notice is
  /// current whenever the tab is opened.
  func refreshCloudKitAccountAvailability() async {
    await refreshLoadedSyncQueue()
    await refreshCloudSyncPauseReason()
    guard let cloudSyncController else { return }
    guard cloudSyncMode == .live else {
      cloudKitAccountAvailability = .couldNotDetermine
      return
    }
    cloudKitAccountAvailability = await cloudSyncController.accountAvailability()
  }

  /// A first diagnostics load includes this queue. Subsequent visits and
  /// engine callbacks only need the narrow read, without paging the log.
  func refreshLoadedSyncQueue() async {
    guard runtimeDiagnostics != nil, let status = try? await core.loadSyncStatus() else { return }
    runtimeDiagnostics?.sync = status
  }

  /// A point-in-time snapshot of Cloud Sync health, derived from sync report
  /// storage and account availability. Suitable for display in Settings.
  var cloudSyncStatusReport: CloudSyncStatusReport {
    return CloudSyncStatusReport(
      mode: cloudSyncMode,
      accountAvailability: cloudKitAccountAvailability,
      pauseReason: cloudSyncPauseReason,
      lastPushAt: syncReportsStorage.lastCloudUploadAt,
      lastPushError: nil,
      lastPullAt: lastCloudSyncRemoteChangeSucceededAt,
      lastPullError: lastCloudSyncRemoteChangeErrorMessage,
      pendingCount: runtimeDiagnostics?.sync.cloudOutstandingCount ?? 0
    )
  }
}
