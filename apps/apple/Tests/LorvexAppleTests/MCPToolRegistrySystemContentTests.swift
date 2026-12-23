import LorvexRuntime
import LorvexStore
import MCP
import Testing

@testable import LorvexCore
@testable import LorvexMCPHost

@Suite("MCP Tool Registry — system area")
struct SystemToolTests {

  @Test("get_session_context returns the moment in the user's time zone and nothing else")
  func sessionContext() async throws {
    let registry = try mcpInMemoryRegistry()
    let result = try await mcpRegistryCall(registry, tool: "get_session_context")
    #expect(result.isError != true)
    #expect(!mcpSummaryText(result).isEmpty)
    let object = try #require(result.structuredContent?.objectValue)
    #expect(Set(object.keys) == ["date", "weekday", "local_time", "timezone", "working_hours"])
    #expect(object["date"]?.stringValue?.wholeMatch(of: #/\d{4}-\d{2}-\d{2}/#) != nil)
    #expect(object["weekday"]?.stringValue != nil)
    #expect(object["local_time"]?.stringValue?.wholeMatch(of: #/\d{2}:\d{2}/#) != nil)
    #expect(object["timezone"]?.stringValue != nil)
    #expect(object["working_hours"] == .null)
  }

  @Test("get_session_context returns working hours as an object, not as JSON text")
  func sessionContextWorkingHours() async throws {
    let registry = try mcpInMemoryRegistry()
    let setup = try await mcpRegistryCall(
      registry, tool: "complete_setup",
      arguments: [
        "working_hours": .string("09:00-17:30"), "timezone": .string("America/Los_Angeles"),
      ])
    #expect(setup.isError != true)

    let result = try await mcpRegistryCall(registry, tool: "get_session_context")
    let object = try #require(result.structuredContent?.objectValue)
    #expect(object["timezone"]?.stringValue == "America/Los_Angeles")
    let hours = try #require(object["working_hours"]?.objectValue)
    #expect(hours["start"]?.stringValue == "09:00")
    #expect(hours["end"]?.stringValue == "17:30")
  }

  @Test("get_overview compact top_tasks are the slim projection, not full tasks")
  func overviewCompact() async throws {
    let registry = try mcpInMemoryRegistry()
    _ = try await mcpRegistryCall(
      registry, tool: "create_task", arguments: ["title": .string("Top task fixture")])
    let result = try await mcpRegistryCall(registry, tool: "get_overview")
    #expect(result.isError != true)
    #expect(result.structuredContent?.objectValue?["stats"] != nil)
    let top = try #require(
      result.structuredContent?.objectValue?["top_tasks"]?.arrayValue?.first?.objectValue)
    // Shared slim summary keys.
    for key in ["id", "title", "status", "list_id", "priority", "due_date", "planned_date"] {
      #expect(top.keys.contains(key), "missing \(key)")
    }
    // The heavy full-task fields must not leak into the compact projection.
    for heavy in ["notes", "priority_label", "checklist_items", "reminders", "tags"] {
      #expect(top[heavy] == nil, "unexpected full-task field \(heavy)")
    }
  }

  @Test("get_overview full shape returns non-error result")
  func overview() async throws {
    let registry = try mcpInMemoryRegistry()
    let result = try await mcpRegistryCall(
      registry, tool: "get_overview", arguments: ["shape": .string("full")])
    #expect(result.isError != true)
    #expect(result.structuredContent?.objectValue?["tasks"] != nil)
  }

  @Test("get_overview full shape says how many tasks are not on today, past the ten it lists")
  func overviewCountsTheOtherTasks() async throws {
    let registry = try mcpInMemoryRegistry()
    var ids: [String] = []
    for number in 1...13 {
      let made = try await mcpRegistryCall(
        registry, tool: "create_task", arguments: ["title": .string("Task \(number)")])
      ids.append(try #require(made.structuredContent?.objectValue?["id"]?.stringValue))
    }
    _ = try await mcpRegistryCall(registry, tool: "start_task", arguments: ["id": .string(ids[0])])
    let result = try await mcpRegistryCall(
      registry, tool: "get_overview", arguments: ["shape": .string("full")])
    let overview = try #require(result.structuredContent?.objectValue)
    #expect(overview["today"]?.arrayValue?.count == 1)
    #expect(overview["tasks"]?.arrayValue?.count == 10)
    #expect(overview["other_task_count"]?.intValue == 12)
  }

  @Test("get_overview surfaces overview read failures")
  func overviewSurfacesReadFailure() async throws {
    let core = StubCoreService(preview: try await makeSeededInMemoryCore())
    core.loadOverviewTaskListError = .unsupportedOperation("Overview unavailable.")
    let bridge = CoreBridgeClient(databasePath: "/tmp/lorvex-test.sqlite", service: core)
    let registry = ToolRegistry(coreBridge: bridge)

    // The downstream read failure is surfaced as a clean structured tool error
    // through the dispatch error boundary rather than thrown to the transport.
    let result = try await mcpRegistryCall(
      registry, tool: "get_overview", arguments: ["shape": .string("full")])
    #expect(result.isError == true)
    #expect(mcpTextContent(result).contains("Overview unavailable."))
  }

  @Test("get_all_preferences returns non-error result")
  func getAllPreferences() async throws {
    let registry = try mcpInMemoryRegistry()
    let result = try await mcpRegistryCall(registry, tool: "get_all_preferences")
    #expect(result.isError != true)
  }

  @Test("get_sync_status surfaces reseed_required and reports sync_backend_kind unknown")
  func syncStatusReseedRequiredAndBackendUnknown() async throws {
    let (registry, service) = try mcpInMemoryRegistryWithService()
    try service.write { db in
      try SyncCheckpoints.set(db, key: SyncCheckpoints.keyReseedRequired, value: "true")
    }

    let result = try await mcpRegistryCall(registry, tool: "get_sync_status")
    #expect(result.isError != true)
    let object = try #require(result.structuredContent?.objectValue)
    // The durable recovery marker the core loads is now surfaced to the MCP client.
    #expect(object["reseed_required"]?.boolValue == true)
    // This process can't observe the live CloudKit transport, so the backend
    // kind is the honest placeholder rather than an asserted mode.
    #expect(object["sync_backend_kind"]?.stringValue == "unknown")
  }

  @Test("get_sync_status says what the app last reported about sync, and whether it runs")
  func syncStatusCarriesTheAppsReport() async throws {
    let service = try makeInMemoryCore()
    var bridge = CoreBridgeClient(databasePath: nil, service: service)
    bridge.appIsRunning = { false }
    let registry = ToolRegistry(coreBridge: bridge)

    let before = try #require(
      try await mcpRegistryCall(registry, tool: "get_sync_status").structuredContent?.objectValue)
    #expect(before["app_reported_sync"] == .null)
    #expect(before["app_running"]?.boolValue == false)
    #expect(before["sync_backend_kind"]?.stringValue == "unknown")

    try await service.recordCloudSyncAppReport(
      CloudSyncAppReport(
        mode: "live", state: "running", lastCompletedPassAt: "2026-11-10T08:00:00.000Z",
        reportedAt: "2026-11-10T08:00:01.000Z"))

    let after = try #require(
      try await mcpRegistryCall(registry, tool: "get_sync_status").structuredContent?.objectValue)
    #expect(after["sync_backend_kind"]?.stringValue == "cloudkit")
    let reported = try #require(after["app_reported_sync"]?.objectValue)
    #expect(reported["mode"]?.stringValue == "live")
    #expect(reported["state"]?.stringValue == "running")
    #expect(reported["last_completed_sync_at"]?.stringValue == "2026-11-10T08:00:00.000Z")
  }
}
