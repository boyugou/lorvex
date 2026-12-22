import Foundation
import LorvexCore
import MCP
import Testing

@testable import LorvexMCPHost

@Suite("MCP: a whole task in one call")
struct MCPOneCallTaskTests {
  private func object(_ result: CallTool.Result) throws -> [String: Value] {
    try #require(result.isError != true, "\(mcpTextContent(result))")
    return try #require(result.structuredContent?.objectValue)
  }

  private func texts(_ task: [String: Value]) -> [String] {
    (task["checklist_items"]?.arrayValue ?? []).compactMap {
      $0.objectValue?["text"]?.stringValue.map(ToolArgumentNormalization.stripFenceTokens)
    }
  }

  private let weeklyOnMonday: Value = .object([
    "freq": .string("WEEKLY"), "byday": .array([.string("MO")]),
  ])

  @Test("create_task saves the reminders, the repeat rule and the checklist with the task")
  func createTaskWithEverything() async throws {
    let registry = try mcpInMemoryRegistry()
    let task = try object(
      try await mcpRegistryCall(
        registry, tool: "create_task",
        arguments: [
          "title": .string("Water the plants"), "due_date": .string("2030-05-20"),
          "reminders": .array([.string("2030-05-20T09:00"), .string("2030-05-20T18:00:00Z")]),
          "recurrence": weeklyOnMonday, "checklist": .array([.string("Balcony")]),
        ]))
    #expect(task["reminders"]?.arrayValue?.count == 2)
    #expect(task["recurrence"]?.objectValue?["freq"]?.stringValue == "weekly")
    #expect(task["recurrence"]?.objectValue?["byday"] == .array([.string("MO")]))
    #expect(texts(task) == ["Balcony"])
  }

  @Test("the rule and reminders also apply to a task restored at its original id")
  func createTaskAtItsOriginalID() async throws {
    let registry = try mcpInMemoryRegistry()
    let id = "0190a1b2-0000-7000-8000-00000000c0de"
    let task = try object(
      try await mcpRegistryCall(
        registry, tool: "create_task",
        arguments: [
          "title": .string("Water the plants"), "original_id": .string(id),
          "due_date": .string("2030-05-20"), "status": .string("in_progress"),
          "reminders": .array([.string("2030-05-20T09:00")]), "recurrence": weeklyOnMonday,
        ]))
    #expect(task["id"]?.stringValue == id)
    #expect(task["status"]?.stringValue == "in_progress")
    #expect(task["reminders"]?.arrayValue?.count == 1)
    #expect(task["recurrence"]?.objectValue?["freq"]?.stringValue == "weekly")
  }

  @Test("a cancelled repeating task restored at its original id brings no next occurrence")
  func restoredCancelledTaskHasNoSuccessor() async throws {
    let registry = try mcpInMemoryRegistry()
    let task = try object(
      try await mcpRegistryCall(
        registry, tool: "create_task",
        arguments: [
          "title": .string("Water the plants"),
          "original_id": .string("0190a1b2-0000-7000-8000-00000000c0df"), "due_date": .string("2030-05-20"),
          "status": .string("cancelled"), "recurrence": weeklyOnMonday,
        ]))
    #expect(task["status"]?.stringValue == "cancelled")
    let open = try object(
      try await mcpRegistryCall(registry, tool: "list_tasks", arguments: ["status": .string("open")]))
    #expect(open["tasks"]?.arrayValue?.count == 0)
  }

  @Test("a refused reminder or rule creates no task")
  func refusedFieldCreatesNothing() async throws {
    let (registry, service) = try mcpInMemoryRegistryWithService()
    let refused: [(field: String, value: Value, words: String)] = [
      ("reminders", .array([.string("tomorrow at nine")]), "remind"),
      ("recurrence", .object(["freq": .string("WEEKLY"), "by_day": .array([.string("MO")])]), "by_day"),
      ("recurrence", .object(["byday": .array([.string("MO")])]), "freq"),
      ("recurrence", .string("weekly"), "freq"),
    ]
    for (field, value, words) in refused {
      let result = try await mcpRegistryCall(
        registry, tool: "create_task",
        arguments: ["title": .string("Half a task"), field: value])
      expectMCPStructuredError(result, code: "validation", tool: "create_task")
      #expect(mcpTextContent(result).lowercased().contains(words))
    }
    let found = try await service.searchTasks(query: "Half a task", status: "all", limit: 5, offset: 0)
    #expect(found.tasks.isEmpty)
  }

  @Test("each batch_create_tasks row takes them, and a bad row is skipped alone")
  func batchRows() async throws {
    let registry = try mcpInMemoryRegistry()
    let result = try object(
      try await mcpRegistryCall(
        registry, tool: "batch_create_tasks",
        arguments: [
          "tasks": .array([
            .object([
              "title": .string("Repeats"), "recurrence": weeklyOnMonday,
              "reminders": .array([.string("2030-05-20T09:00")]),
            ]),
            .object(["title": .string("Bad"), "recurrence": .object(["freq": .string("DAILY"), "every": .int(2)])]),
          ])
        ]))
    #expect(result["count"]?.intValue == 1)
    let task = try #require(result["results"]?.arrayValue?.first?.objectValue)
    #expect(task["recurrence"]?.objectValue?["freq"]?.stringValue == "weekly")
    #expect(task["reminders"]?.arrayValue?.count == 1)
    let reason = result["skipped"]?.arrayValue?.first?.objectValue?["reason"]?.stringValue
    #expect(reason?.contains("every") == true)
  }

  @Test("a misspelled modifier is refused instead of dropped, for tasks and events alike")
  func misspelledModifier() async throws {
    let registry = try mcpInMemoryRegistry()
    let rule = Value.object(["freq": .string("WEEKLY"), "by_day": .array([.string("MO")])])
    let calls: [(tool: String, arguments: [String: Value])] = [
      ("set_task_recurrence", ["task_id": .string(try await createTask(registry))]),
      ("create_calendar_event", ["title": .string("Standup"), "start_date": .string("2030-05-21")]),
    ]
    for (tool, arguments) in calls {
      let result = try await mcpRegistryCall(
        registry, tool: tool, arguments: arguments.merging(["recurrence": rule]) { $1 })
      expectMCPStructuredError(result, code: "validation", tool: tool)
      #expect(mcpTextContent(result).contains("by_day"))
    }
  }

  @Test("add_task_checklist_item saves several steps in order, or none")
  func severalSteps() async throws {
    let registry = try mcpInMemoryRegistry()
    let id = try await createTask(registry)
    func add(_ arguments: [String: Value]) async throws -> CallTool.Result {
      try await mcpRegistryCall(
        registry, tool: "add_task_checklist_item",
        arguments: arguments.merging(["task_id": .string(id)]) { $1 })
    }
    #expect(texts(try object(try await add(["text": .string("First")]))) == ["First"])
    let both = try object(try await add(["texts": .array([.string("Second"), .string("Third")])]))
    #expect(texts(both) == ["First", "Second", "Third"])

    let tooLong = Value.string(String(repeating: "x", count: 1001))
    for refused: [String: Value] in [
      ["texts": .array([.string("Fourth"), tooLong])], ["texts": .array([.string("Fourth"), .int(5)])],
      ["texts": .array([])], ["text": .string("Fourth"), "texts": .array([.string("Fifth")])], [:],
      ["texts": .array((0..<198).map { .string("Step \($0)") })],
    ] {
      expectMCPStructuredError(
        try await add(refused), code: "validation", tool: "add_task_checklist_item")
    }
    let after = try object(
      try await mcpRegistryCall(registry, tool: "get_task", arguments: ["id": .string(id)]))
    #expect(texts(after) == ["First", "Second", "Third"])
  }

  @Test("a task's id is read under id or task_id, whichever the tool declares")
  func eitherIDName() async throws {
    let registry = try mcpInMemoryRegistry()
    let id = try await createTask(registry)
    let calls: [(tool: String, arguments: [String: Value])] = [
      ("get_task", ["task_id": .string(id)]),
      ("update_task", ["task_id": .string(id), "title": .string("Renamed")]),
      ("append_to_task_body", ["id": .string(id), "text": .string("More")]),
      ("add_task_checklist_item", ["id": .string(id), "text": .string("Step")]),
      (
        "batch_update_tasks",
        ["updates": .array([.object(["task_id": .string(id), "priority": .int(1)])])]
      ),
    ]
    for (tool, arguments) in calls {
      let answer = try object(try await mcpRegistryCall(registry, tool: tool, arguments: arguments))
      #expect(answer["warnings"] == nil, "\(tool)")
      let task = answer["results"]?.arrayValue?.first?.objectValue ?? answer
      #expect(task["id"]?.stringValue == id, "\(tool)")
    }
  }

  @Test("a retry under the other name replays the first answer")
  func retryUnderTheOtherName() async throws {
    let registry = try mcpInMemoryRegistry()
    let id = try await createTask(registry)
    var steps: [Int?] = []
    for name in ["task_id", "id"] {
      let answer = try object(
        try await mcpRegistryCall(
          registry, tool: "add_task_checklist_item",
          arguments: [
            name: .string(id), "text": .string("Step"), "idempotency_key": .string("one-step"),
          ]))
      steps.append(answer["checklist_items"]?.arrayValue?.count)
    }
    #expect(steps == [1, 1])
    let task = try object(
      try await mcpRegistryCall(registry, tool: "get_task", arguments: ["id": .string(id)]))
    #expect(texts(task) == ["Step"])
  }

  @Test("id is not taken for a task's where the tool addresses another record too")
  func ambiguousIDStaysUnread() {
    let id: [String: Value] = ["id": .string("x")]
    func named(_ tool: String) -> [String: Value]? {
      ToolDefinitionRegistry.byName[tool].map { ToolArgumentNormalization.namingTaskID(id, for: $0.tool) }
    }
    #expect(named("remove_task_reminder") == id)
    #expect(named("link_task_to_event") == id)
    #expect(named("toggle_task_checklist_item") == id)
    #expect(named("get_dependency_graph") == ["task_id": .string("x")])
  }

  @Test("a call that sends both names keeps the declared one and is told about the other")
  func bothNames() async throws {
    let registry = try mcpInMemoryRegistry()
    let id = try await createTask(registry)
    let answer = try object(
      try await mcpRegistryCall(
        registry, tool: "get_task", arguments: ["id": .string(id), "task_id": .string("other")]))
    #expect(answer["id"]?.stringValue == id)
    #expect(answer["warnings"]?.arrayValue?.first?.stringValue?.contains("task_id") == true)
  }

  private func createTask(_ registry: ToolRegistry) async throws -> String {
    let created = try await mcpRegistryCall(
      registry, tool: "create_task", arguments: ["title": .string("Plan the offsite")])
    return try #require(created.structuredContent?.objectValue?["id"]?.stringValue)
  }
}
