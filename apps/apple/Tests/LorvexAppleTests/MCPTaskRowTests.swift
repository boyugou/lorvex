import Foundation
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

  @Test("A write returns what the task now says, one task or several")
  func writesReturnTheSameTask() async throws {
    let registry = try mcpInMemoryRegistry()
    let id = try #require(
      try await call(registry, "create_task", ["title": "Water the plants", "priority": 1])["id"])

    let single = try await call(registry, "update_task", ["id": id, "estimated_minutes": 5])
    let said: Set = ["id", "title", "priority", "status", "list_id", "list_name", "estimated_minutes"]
    #expect(Set(single.keys).subtracting(["sync_advisory"]) == said)
    let batch = try await call(
      registry, "batch_update_tasks", ["updates": [["id": id, "estimated_minutes": 6]]])
    #expect(try Set(firstRow(batch, "results").keys) == said)

    // A rule that was not told what to count from says that it counts dates.
    let repeating = try await call(
      registry, "set_task_recurrence", ["task_id": id, "recurrence": ["freq": "DAILY", "interval": 3]])
    #expect(repeating["recurrence"] == ["freq": "daily", "interval": 3, "anchor": "schedule"])
  }

  @Test("A new task names the unfinished ones already there under nearly the same title")
  func namesSimilarTasks() async throws {
    let registry = try mcpInMemoryRegistry()
    let old = try #require(try await call(registry, "create_task", ["title": "passport renewal???"])["id"])
    let done = try #require(try await call(registry, "create_task", ["title": "Renew the passport"])["id"])
    _ = try await call(registry, "complete_task", ["id": done])

    let created = try await call(registry, "create_task", ["title": "Renew passport"])
    let similar = try #require(created["similar_tasks"]?.arrayValue)
    #expect(similar.count == 1, "a finished task is not in the way")
    let row = try #require(similar.first?.objectValue)
    #expect(row["id"] == old)
    #expect(row["title"] == .string(SecurityFencing.fence("passport renewal???")))
    #expect(row["status"] == "open")
    #expect(row["list_name"] != nil)

    // Rows of one call are not compared with each other, and a task without a
    // match carries no field about it.
    let batch = try await call(
      registry, "batch_create_tasks",
      ["tasks": [["title": "Water plants"], ["title": "Water the plants"], ["title": "Renew passport"]]])
    let rows = try #require(batch["results"]?.arrayValue).compactMap(\.objectValue)
    #expect(rows.map { $0["similar_tasks"]?.arrayValue?.count } == [nil, nil, 2])

    // What is written back from an export is not a new thing to do.
    let restored = try await call(
      registry, "create_task",
      ["title": "Renew passport", "original_id": "01966a3f-7c8b-7d4e-8f3a-0000000000aa"])
    #expect(restored["similar_tasks"] == nil)
  }

  @Test("update_task moves the task to another list, and does not take its list away")
  func updateMovesTheTask() async throws {
    let registry = try mcpInMemoryRegistry()
    let home = try await list(registry, "Home")
    let id = try #require(try await call(registry, "create_task", ["title": "passport???"])["id"])

    let moved = try await call(
      registry, "update_task", ["id": id, "title": "Renew passport", "list_id": .string(home)])
    #expect(moved["list_id"] == .string(home))
    #expect(moved["title"] == .string(SecurityFencing.fence("Renew passport")))

    let cleared = try await registry.call(
      CallTool.Parameters(name: "update_task", arguments: ["id": id, "list_id": .null]))
    #expect(cleared.isError == true)
    #expect(try await call(registry, "get_task", ["id": id])["list_id"] == .string(home))
  }

  @Test("A short row in a summary carries the planned day, the priority and the list")
  func summariesCarryWhatTheyName() async throws {
    let registry = try mcpInMemoryRegistry()
    let home = try await list(registry, "Home")
    // The registry's own today: the Mac's zone can be a day ahead of the seed's.
    let today = try #require(try await call(registry, "get_session_context")["date"]?.stringValue)
    let day = try #require(LorvexDateFormatters.ymdUTCAddingDays(today, days: 1))
    let id = try #require(
      try await call(
        registry, "create_task",
        ["title": "Reply to legal", "priority": 1, "list_id": .string(home), "planned_date": .string(day)])["id"])
    for _ in 0..<3 {
      _ = try await call(registry, "defer_task", ["id": id, "until_date": .string(day)])
    }
    // Within the hours that the reminders ahead cover, whatever the time now is.
    let soon = Date(timeIntervalSinceNow: 3_600).formatted(.iso8601)
    _ = try await call(registry, "add_task_reminder", ["task_id": id, "reminder_at": .string(soon)])

    let top = try #require(
      try await call(registry, "get_overview")["top_tasks"]?.arrayValue?.compactMap(\.objectValue)
        .first { $0["id"] == id })
    let brief = try firstRow(await call(registry, "get_weekly_brief"), "frequently_deferred")
    let reminder = try firstRow(await call(registry, "get_upcoming_task_reminders"), "reminders")
    for row in [top, brief, try #require(reminder["task"]?.objectValue)] {
      #expect(row["planned_date"] == .string(day))
      #expect(row["priority"] == 1)
      #expect(row["list_id"] == .string(home))
    }
  }
}
