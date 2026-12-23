import Foundation
import LorvexCore
import MCP
import Testing

@testable import LorvexMCPHost

@Suite("Assistant sync observations")
struct MCPSyncHealthTests {
  @Test("Only a recent completed pass with a clear cloud queue counts as recent")
  func freshness() throws {
    let now = try #require(ISO8601DateFormatter().date(from: "2026-12-10T12:00:00Z"))
    var report = CloudSyncAppReport(
      mode: "live", state: "running", lastCompletedPassAt: "2026-12-10T11:58:00.000Z",
      reportedAt: "2026-12-10T11:59:00Z")
    // Local changelog rows are deliberately excluded from the cloud count.
    var queue = SyncStatusSnapshot(
      backend: "unknown", pendingCount: 5, retryingCount: 0, failedCount: 0,
      cloudOutstandingCount: 0, lastSyncedAt: nil, lastError: nil, deviceID: nil)
    func state(_ running: Bool? = true) -> MCPSyncHealth.State {
      MCPSyncHealth.assess(queue, report: report, running: running, now: now).state
    }
    #expect(state() == .recent)
    #expect(state(nil) == .unknown)
    #expect(state(false) == .stale)
    report.lastCompletedPassAt = nil
    #expect(state() == .unknown)
    report.lastCompletedPassAt = "2026-12-10T10:58:00Z"
    #expect(state() == .stale)
    report.lastCompletedPassAt = "2026-12-10T12:01:00Z"
    #expect(state() == .stale)
    queue.inboundDeferredCount = 1
    #expect(state() == .pending)
    queue.inboundQuarantinedCount = 1
    #expect(state() == .error)
    queue.inboundQuarantinedCount = 0
    report.state = "failed"
    #expect(state() == .error)
    report.state = "paused"
    #expect(state() == .unavailable)
    report.mode = "off"
    #expect(state() == .localOnly)
  }

  @Test("A stopped Mac has stale reads and pending writes. Replay samples current sync health")
  func replay() async throws {
    let (_, service) = try mcpInMemoryRegistryWithService()
    var bridge = CoreBridgeClient(databasePath: nil, service: service)
    bridge.appIsRunning = { false }
    let registry = ToolRegistry(coreBridge: bridge)
    func write() async throws -> [String: Value] {
      let result = try await mcpRegistryCall(
        registry, tool: "create_task",
        arguments: ["title": .string("Sample"), "idempotency_key": .string("stable")])
      return try #require(result.structuredContent?.objectValue)
    }
    var report = CloudSyncAppReport(
      mode: "live", state: "running", lastCompletedPassAt: nil, reportedAt: "2026-12-10T12:00:00Z")
    try await service.recordCloudSyncAppReport(report)
    let read = try await mcpRegistryCall(registry, tool: "get_overview")
    #expect(
      read.structuredContent?.objectValue?["sync_advisory"]?.objectValue?["reason"]
        == .string("app_not_running"))
    let first = try await write()
    let health = try #require(first["sync_advisory"]?.objectValue)
    #expect(health["state"] == .string("pending"))
    #expect(health["pending_uploads"] == .bool(true))
    report.mode = "off"
    try await service.recordCloudSyncAppReport(report)
    let replayed = try await write()
    #expect(first["id"] != nil && replayed["id"] == first["id"])
    #expect(
      replayed["sync_advisory"] == ["state": .string("local_only"), "reason": .string("sync_disabled")])
  }
}
