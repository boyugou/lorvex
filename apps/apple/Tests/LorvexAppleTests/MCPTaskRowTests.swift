import LorvexCore
import MCP
import Testing

@testable import LorvexMCPHost

/// What a task row says to an assistant: which list the task is in by name,
/// and nothing that is empty or that it rarely needs.
@Suite("MCP task rows")
struct MCPTaskRowTests {
  private func call(
    _ registry: ToolRegistry, _ tool: String, _ arguments: [String: Value] = [:]
  ) async throws -> [String: Value] {
    let result = try await registry.call(CallTool.Parameters(name: tool, arguments: arguments))
    #expect(result.isError != true)
    return try #require(result.structuredContent?.objectValue)
  }

  private func list(_ registry: ToolRegistry, _ name: String) async throws -> String {
    try #require(
      try await call(registry, "create_list", ["name": .string(name)])["id"]?.stringValue)
  }

  private func firstRow(_ result: [String: Value], _ key: String = "tasks") throws -> [String: Value] {
    try #require(result[key]?.arrayValue?.first?.objectValue)
  }

  @Test("A row names its list, in reads and writes, and in the text a client may read instead")
  func namesTheList() async throws {
    let registry = try mcpInMemoryRegistry()
    let offsite = try await list(registry, "Offsite")
    let created = try await registry.call(
      CallTool.Parameters(
        name: "create_task", arguments: ["title": "Book the venue", "list_id": .string(offsite)]))
    let name = Value.string(SecurityFencing.fence("Offsite"))
    #expect(created.structuredContent?.objectValue?["list_name"] == name)
    #expect(
      created.content.contains {
        if case .text(let text, _, _) = $0 { return text.contains("\"list_name\":\"⟦user⟧Offsite⟦/user⟧\"") }
        return false
      })

    #expect(try firstRow(await call(registry, "list_tasks"))["list_name"] == name)
    let overview = try await call(registry, "get_overview")
    #expect(try firstRow(overview, "top_tasks")["list_name"] == name)
    // A projection without the list's id did not ask for its list.
    let titles = try await call(registry, "list_tasks", ["fields": ["title"]])
    #expect(try Set(firstRow(titles).keys) == ["id", "title"])
  }

  @Test("A replayed write and an archived list carry the list's current name")
  func namesFollowTheList() async throws {
    let registry = try mcpInMemoryRegistry()
    let trip = try await list(registry, "Trip")
    let write: [String: Value] = [
      "title": "Pack", "list_id": .string(trip), "idempotency_key": "pack-once",
    ]
    _ = try await call(registry, "create_task", write)
    _ = try await call(registry, "update_list", ["id": .string(trip), "name": "Lisbon"])
    let name = Value.string(SecurityFencing.fence("Lisbon"))
    #expect(try await call(registry, "create_task", write)["list_name"] == name)

    let task = try firstRow(await call(registry, "list_tasks"))
    let id = try #require(task["id"])
    _ = try await call(registry, "complete_task", ["id": id])
    _ = try await call(registry, "archive_list", ["id": .string(trip)])
    #expect(try await call(registry, "get_task", ["id": id])["list_name"] == name)
  }

  @Test("A compact row leaves out bookkeeping until it is asked for")
  func compactRowsAreSlim() async throws {
    let registry = try mcpInMemoryRegistry()
    _ = try await call(
      registry, "create_task", ["title": "Plan the week", "priority": 1, "checklist": ["Calendar"]])

    let row = try firstRow(await call(registry, "list_tasks", ["include": ["checklist"]]))
    #expect(row["priority"] == 1)
    for key in ["priority_label", "created_at", "updated_at", "defer_count", "completed_at"] {
      #expect(row[key] == nil, "\(key)")
    }
    let item = try #require(row["checklist_items"]?.arrayValue?.first?.objectValue)
    #expect(Set(item.keys) == ["id", "position", "text"])

    let asked = try firstRow(
      await call(registry, "list_tasks", ["include": ["lifecycle", "defer", "priority_label"]]))
    #expect(asked["created_at"] != nil && asked["updated_at"] != nil)
    #expect(asked["defer_count"] == 0)
    #expect(asked["priority_label"] == "P1")
    #expect(try firstRow(await call(registry, "list_tasks", ["fields": ["defer_count"]]))["defer_count"] == 0)

    let full = try firstRow(await call(registry, "list_tasks", ["shape": "full"]))
    #expect(Set(full.keys).isSuperset(of: TaskValueOptions.fieldNames))
    let sparse = try firstRow(await call(registry, "list_tasks", ["shape": "full", "include_nulls": false]))
    #expect(sparse["due_date"] == nil && sparse["created_at"] != nil)
    #expect(sparse["checklist_items"]?.arrayValue?.first?.objectValue?["task_id"] == full["id"])
    let fullItem = try #require(full["checklist_items"]?.arrayValue?.first?.objectValue)
    #expect(fullItem["task_id"] == full["id"] && fullItem["completed_at"] == .null)
  }
}
