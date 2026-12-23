import Foundation
import LorvexCore
import MCP

/// A device-wide observation, never a receipt for an individual record.
struct MCPSyncHealth: Sendable {
  enum State: String {
    case unknown, localOnly = "local_only", unavailable, error, pending, stale
    case recent
  }

  let state: State
  let reason: String
  let hasPendingUploads: Bool

  /// The app refreshes its report at most once per ten minutes for an unchanged
  /// state. Allow a second interval for scheduling jitter or a sleeping Mac.
  static let freshness: TimeInterval = 20 * 60

  static func assess(
    _ queue: SyncStatusSnapshot, report: CloudSyncAppReport?, running: Bool?, now: Date
  ) -> Self {
    let pending = queue.cloudOutstandingCount > 0
    func result(_ state: State, _ reason: String) -> Self {
      Self(state: state, reason: reason, hasPendingUploads: pending)
    }
    guard let report else { return result(.unknown, "no_app_report") }
    if report.mode == "off" { return result(.localOnly, "sync_disabled") }
    guard report.mode == "live" else { return result(.unknown, "unknown_mode") }
    if queue.reseedRequired || queue.inboundQuarantinedCount > 0 {
      return result(.error, "incoming_changes_blocked")
    }
    if running == false {
      return result(pending ? .pending : .stale, "app_not_running")
    }
    switch report.state {
    case "failed": return result(.error, "last_pass_failed")
    case "paused", "unavailable", "stopped": return result(.unavailable, report.state)
    case "running": break
    default: return result(.unknown, "unknown_state")
    }
    if queue.cloudWaitingCount > 0 { return result(.pending, "upload_delayed") }
    if pending { return result(.pending, "upload_queued") }
    if queue.inboundDeferredCount > 0 { return result(.pending, "incoming_changes_deferred") }
    guard running == true else { return result(.unknown, "app_status_unknown") }
    guard let last = report.lastCompletedPassAt else { return result(.unknown, "no_completed_pass") }
    guard isRecent(last, now: now), isRecent(report.reportedAt, now: now) else {
      return result(.stale, "last_pass_not_recent")
    }
    return result(.recent, "recent_pass_queue_clear")
  }

  private static func isRecent(_ timestamp: String, now: Date) -> Bool {
    let formatter = ISO8601DateFormatter()
    formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    guard let date = formatter.date(from: timestamp) ?? ISO8601DateFormatter().date(from: timestamp)
    else { return false }
    return (0...freshness).contains(now.timeIntervalSince(date))
  }

  var value: Value {
    .object([
      "state": .string(state.rawValue), "reason": .string(reason),
      "pending_uploads": .bool(hasPendingUploads),
    ])
  }
}

extension CoreBridgeClient {
  /// Look up the cheap mode first. A Mac that never enabled sync can build up
  /// substantial local history. Avoid scanning its outbox on every tool call.
  func syncAdvisory(for tool: String) async -> Value? {
    guard tool != "get_sync_status", tool != "get_session_context", tool != "get_guide",
      tool != "export_data", tool != "get_setup_status",
      let reporter = service as? any CloudSyncAppReporting
    else { return nil }
    let write = ToolDefinitionRegistry.byName[tool]?.isWrite == true
    do {
      guard let report = try await reporter.loadCloudSyncAppReport() else {
        return .object(["state": .string("unknown"), "reason": .string("no_app_report")])
      }
      if report.mode == "off" {
        return write ? .object(["state": .string("local_only"), "reason": .string("sync_disabled")]) : nil
      }
      let queue = try await service.loadSyncStatus()
      let health = MCPSyncHealth.assess(queue, report: report, running: appIsRunning(), now: Date())
      return health.state == .recent && !write ? nil : health.value
    } catch {
      return .object(["state": .string("unknown"), "reason": .string("diagnostics_unavailable")])
    }
  }
}
