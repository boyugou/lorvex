import Foundation
import LorvexCore
import LorvexDomain
import MCP

extension CoreBridgeClient {
  func loadSyncStatus() async throws -> Value {
    let sync = try await service.loadSyncStatus()
    let appReport = try await (service as? any CloudSyncAppReporting)?.loadCloudSyncAppReport()
    // The transport runs in the app, so the app's report is what says which
    // one is in use; without one the kind stays unknown.
    let backend: String =
      switch appReport?.mode {
      case "live": "cloudkit"
      case "off": "off"
      default: sync.backend
      }
    let reported: Value =
      appReport.map { report in
        .object([
          "mode": .string(report.mode),
          "state": .string(report.state),
          "last_completed_sync_at": report.lastCompletedPassAt.map(Value.string) ?? .null,
          "reported_at": .string(report.reportedAt),
        ])
      } ?? .null
    // Hoist the optional-to-Value conversions into locals: a single large
    // dictionary literal with many inline `map ?? .null` ternaries trips the
    // Swift type-checker's expression-time heuristic.
    let oldestPendingAt: Value = sync.oldestPendingAt.map(Value.string) ?? .null
    let newestPendingAt: Value = sync.newestPendingAt.map(Value.string) ?? .null
    let lastSyncedAt: Value = sync.lastSyncedAt.map(Value.string) ?? .null
    let lastError: Value =
      sync.lastError.map { Value.string(Diagnostics.redactDiagnosticText($0)) } ?? .null
    let deviceID: Value = sync.deviceID.map(Value.string) ?? .null
    let running = appIsRunning()
    let health = MCPSyncHealth.assess(sync, report: appReport, running: running, now: Date())
    return .object([
      "sync_health": health.value,
      "cloud_outstanding_count": .int(sync.cloudOutstandingCount),
      "cloud_waiting_count": .int(sync.cloudWaitingCount),
      "sync_backend_kind_raw": .null,
      "sync_backend_kind": .string(backend),
      "sync_backend_kind_effective": .string(backend),
      "sync_backend_kind_malformed": .bool(false),
      "sync_backend_kind_malformed_reason": .null,
      "pending_count": .int(sync.pendingCount),
      "retrying_count": .int(sync.retryingCount),
      "failed_count": .int(sync.failedCount),
      "inbound_deferred_count": .int(sync.inboundDeferredCount),
      "inbound_quarantined_count": .int(sync.inboundQuarantinedCount),
      "oldest_pending_at": oldestPendingAt,
      "newest_pending_at": newestPendingAt,
      "last_synced_at": lastSyncedAt,
      "last_error": lastError,
      "device_id": deviceID,
      "reseed_required": .bool(sync.reseedRequired),
      "app_reported_sync": reported,
      "app_running": running.map(Value.bool) ?? .null,
    ])
  }

  func loadSetupStatus() async throws -> Value {
    let setup = try await service.loadRuntimeDiagnostics().setup
    let defaultListReady = setup.defaultListID != nil
    return .object([
      "setup_completed": .bool(setup.setupCompleted),
      "setup_state": .object([
        "list_count": .int(setup.listCount),
        "default_list_id": setup.defaultListID.map(Value.string) ?? .null,
        "lists_ready": .bool(setup.listCount > 0),
        "default_list_ready": .bool(defaultListReady),
        "working_hours_ready": .bool(setup.workingHours != nil),
        "normal_task_creation_ready": .bool(setup.listCount > 0),
        "prerequisites_ready": .bool(setup.listCount > 0),
        "explicit_setup_completed": .bool(setup.setupCompleted),
        "setup_completed": .bool(setup.setupCompleted),
      ]),
      "existing_preferences": .object([
        "working_hours": setup.workingHours.map(Self.jsonStringValue(_:)) ?? .null,
        "default_list_id": setup.defaultListID.map(Value.string) ?? .null,
      ]),
      "list_count": .int(setup.listCount),
      "task_count": .int(setup.taskCount),
    ])
  }
}
