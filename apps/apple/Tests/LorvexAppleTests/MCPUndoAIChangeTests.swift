import Foundation
import MCP
import Testing

@testable import LorvexMCPHost

/// `undo_ai_change` takes back an update an assistant made to a task, a calendar event, a list,
/// a habit or a memory, from its `get_ai_changelog` entry, without overwriting anything edited since.
@Suite("MCP undo_ai_change")
struct MCPUndoAIChangeTests {
  /// The newest entry of `operation`, or the oldest entry of all when `operation` is nil.
  private func changelogEntry(
    _ registry: ToolRegistry, operation: String? = "update"
  ) async throws -> [String: Value] {
    let arguments: [String: Value] = operation.map { ["operation": .string($0)] } ?? [:]
    let log = try await mcpRegistryCall(registry, tool: "get_ai_changelog", arguments: arguments)
    let entries = try #require(log.structuredContent?.objectValue?["entries"]?.arrayValue)
    let entry = operation == nil ? entries.last : entries.first
    return try #require(entry?.objectValue)
  }

  @Test("an assistant's update is marked undoable and undo puts the task back")
  func undoRestoresTheTask() async throws {
    let (registry, _, cleanup) = mcpOnDiskRegistry()
    defer { cleanup() }
    let created = try await mcpRegistryCall(
      registry, tool: "create_task", arguments: ["title": .string("Write report")])
    let taskID = try #require(created.structuredContent?.objectValue?["id"]?.stringValue)
    _ = try await mcpRegistryCall(
      registry, tool: "update_task",
      arguments: [
        "id": .string(taskID), "title": .string("Write the Q3 report"), "priority": .int(1),
      ])

    let entry = try await changelogEntry(registry)
    #expect(entry["undoable"]?.boolValue == true)
    let changelogID = try #require(entry["id"]?.stringValue)

    let undone = try await mcpRegistryCall(
      registry, tool: "undo_ai_change", arguments: ["changelog_id": .string(changelogID)])

    #expect(undone.isError != true, "\(mcpTextContent(undone))")
    let object = try #require(undone.structuredContent?.objectValue)
    #expect(Set(object["reverted"]?.arrayValue?.compactMap(\.stringValue) ?? []) == ["title", "priority"])
    #expect(object["kept"]?.arrayValue?.isEmpty == true)
    #expect(mcpTextContent(undone).contains("Undid the change"))
    let task = try await mcpRegistryCall(
      registry, tool: "get_task", arguments: ["id": .string(taskID)])
    let title = try #require(task.structuredContent?.objectValue?["title"]?.stringValue)
    #expect(title.contains("Write report"))
    #expect(!title.contains("Q3"))
  }

  @Test("undo puts back the text of a memory and keeps it between the markers of stored data")
  func undoRestoresAMemory() async throws {
    let (registry, _, cleanup) = mcpOnDiskRegistry()
    defer { cleanup() }
    for content in ["Mornings", "Evenings"] {
      _ = try await mcpRegistryCall(
        registry, tool: "write_memory", arguments: ["key": .string("routines"), "content": .string(content)])
    }
    let entry = try await changelogEntry(registry, operation: "upsert")
    #expect(entry["undoable"]?.boolValue == true)
    let changelogID = try #require(entry["id"]?.stringValue)
    let undone = try await mcpRegistryCall(
      registry, tool: "undo_ai_change", arguments: ["changelog_id": .string(changelogID)])
    #expect(undone.isError != true, "\(mcpTextContent(undone))")
    let object = try #require(undone.structuredContent?.objectValue)
    #expect(object["entity_type"]?.stringValue == "memory")
    #expect(object["reverted"]?.arrayValue?.compactMap(\.stringValue) == ["content"])
    let memory = try #require(object["memory"]?.objectValue)
    #expect(memory["key"]?.stringValue == "⟦user⟧routines⟦/user⟧")
    #expect(memory["content"]?.stringValue == "⟦user⟧Mornings⟦/user⟧")

    let again = try await mcpRegistryCall(
      registry, tool: "undo_ai_change", arguments: ["changelog_id": .string(changelogID)])
    #expect(mcpTextContent(again).contains("the memory already differs from that change everywhere"))
  }

  @Test("an assistant's deferral is marked undoable and restores its prior plan")
  func undoRestoresTheDeferral() async throws {
    let (registry, _, cleanup) = mcpOnDiskRegistry()
    defer { cleanup() }
    let created = try await mcpRegistryCall(
      registry, tool: "create_task", arguments: ["title": .string("Write report")])
    let taskID = try #require(created.structuredContent?.objectValue?["id"]?.stringValue)
    let formatter = DateFormatter()
    formatter.calendar = Calendar(identifier: .gregorian)
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.timeZone = .gmt
    formatter.dateFormat = "yyyy-MM-dd"
    let day = formatter.string(from: Date().addingTimeInterval(3 * 86_400))

    let deferred = try await mcpRegistryCall(
      registry, tool: "defer_task",
      arguments: ["id": .string(taskID), "until_date": .string(day)])
    #expect(deferred.isError != true, "\(mcpTextContent(deferred))")
    let entry = try await changelogEntry(registry, operation: "defer")
    #expect(entry["undoable"]?.boolValue == true)
    let changelogID = try #require(entry["id"]?.stringValue)
    let undone = try await mcpRegistryCall(
      registry, tool: "undo_ai_change", arguments: ["changelog_id": .string(changelogID)])

    #expect(undone.isError != true, "\(mcpTextContent(undone))")
    #expect(
      undone.structuredContent?.objectValue?["reverted"]?.arrayValue?.compactMap(\.stringValue)
        == ["planned_date"])
    let task = try await mcpRegistryCall(
      registry, tool: "get_task", arguments: ["id": .string(taskID)])
    #expect(task.structuredContent?.objectValue?["planned_date"] == .null)
    #expect(task.structuredContent?.objectValue?["defer_count"] == .int(0))
  }

  @Test("a field edited since is kept, and a second undo changes nothing")
  func laterEditsSurvive() async throws {
    let (registry, _, cleanup) = mcpOnDiskRegistry()
    defer { cleanup() }
    let created = try await mcpRegistryCall(
      registry, tool: "create_task", arguments: ["title": .string("Write report")])
    let taskID = try #require(created.structuredContent?.objectValue?["id"]?.stringValue)
    _ = try await mcpRegistryCall(
      registry, tool: "update_task",
      arguments: ["id": .string(taskID), "title": .string("First change"), "notes": .string("A")])
    let changelogID = try #require(try await changelogEntry(registry)["id"]?.stringValue)
    _ = try await mcpRegistryCall(
      registry, tool: "update_task",
      arguments: ["id": .string(taskID), "notes": .string("Edited later")])

    let first = try await mcpRegistryCall(
      registry, tool: "undo_ai_change", arguments: ["changelog_id": .string(changelogID)])
    let object = try #require(first.structuredContent?.objectValue)
    #expect(object["reverted"]?.arrayValue?.compactMap(\.stringValue) == ["title"])
    #expect(object["kept"]?.arrayValue?.compactMap(\.stringValue) == ["notes"])

    let second = try await mcpRegistryCall(
      registry, tool: "undo_ai_change", arguments: ["changelog_id": .string(changelogID)])
    #expect(second.isError != true)
    #expect(second.structuredContent?.objectValue?["reverted"]?.arrayValue?.isEmpty == true)
    #expect(mcpTextContent(second).contains("Nothing to undo"))
  }

  @Test("an entry that is not an update, a missing id, and a missing argument are refused clearly")
  func refusals() async throws {
    let (registry, _, cleanup) = mcpOnDiskRegistry()
    defer { cleanup() }
    _ = try await mcpRegistryCall(
      registry, tool: "create_task", arguments: ["title": .string("Write report")])
    let creation = try await changelogEntry(registry, operation: nil)
    #expect(creation["undoable"]?.boolValue == false)

    let notAnUpdate = try await mcpRegistryCall(
      registry, tool: "undo_ai_change",
      arguments: ["changelog_id": .string(try #require(creation["id"]?.stringValue))])
    expectMCPStructuredError(notAnUpdate, code: "validation", tool: "undo_ai_change")
    #expect(mcpTextContent(notAnUpdate).contains("Only an update to a task"))

    let unknown = try await mcpRegistryCall(
      registry, tool: "undo_ai_change", arguments: ["changelog_id": .string("no-such-change")])
    expectMCPStructuredError(unknown, code: "validation", tool: "undo_ai_change")
    #expect(mcpTextContent(unknown).contains("No change with that id"))

    let missing = try await mcpRegistryCall(registry, tool: "undo_ai_change", arguments: [:])
    expectMCPStructuredError(missing, code: "validation", tool: "undo_ai_change")
  }

  @Test("an assistant's update to a calendar event is undoable and goes back, schedule as one value")
  func undoRestoresACalendarEvent() async throws {
    let (registry, _, cleanup) = mcpOnDiskRegistry()
    defer { cleanup() }
    let created = try await mcpRegistryCall(
      registry, tool: "create_calendar_event",
      arguments: [
        "title": .string("Dentist"), "start_date": .string("2026-11-03"),
        "start_time": .string("09:00"), "end_time": .string("10:00"),
        "location": .string("Clinic"),
      ])
    let eventID = try #require(created.structuredContent?.objectValue?["id"]?.stringValue)
    _ = try await mcpRegistryCall(
      registry, tool: "update_calendar_event",
      arguments: [
        "event_id": .string(eventID), "start_date": .string("2026-11-05"),
        "start_time": .string("14:00"), "end_time": .string("15:00"),
        "location": .string("Annex"),
      ])

    let entry = try await changelogEntry(registry)
    #expect(entry["entity_type"]?.stringValue == "calendar_event")
    #expect(entry["undoable"]?.boolValue == true)
    let changelogID = try #require(entry["id"]?.stringValue)

    let undone = try await mcpRegistryCall(
      registry, tool: "undo_ai_change", arguments: ["changelog_id": .string(changelogID)])

    #expect(undone.isError != true, "\(mcpTextContent(undone))")
    let object = try #require(undone.structuredContent?.objectValue)
    #expect(object["entity_type"]?.stringValue == "calendar_event")
    #expect(object["task"] == nil)
    #expect(Set(object["reverted"]?.arrayValue?.compactMap(\.stringValue) ?? []) == ["schedule", "location"])
    #expect(object["kept"]?.arrayValue?.isEmpty == true)
    let event = try #require(object["event"]?.objectValue)
    #expect(event["start_date"]?.stringValue == "2026-11-03")
    #expect(event["start_time"]?.stringValue == "09:00")
    #expect(event["end_time"]?.stringValue == "10:00")
    #expect(event["location"]?.stringValue?.contains("Clinic") == true)
    #expect(mcpTextContent(undone).contains("Undid the change"))
  }

  @Test("another first day of an event that repeats is refused, and an unchanged event reads as nothing to undo")
  func calendarRefusalsAndNoOps() async throws {
    let (registry, _, cleanup) = mcpOnDiskRegistry()
    defer { cleanup() }
    let repeating = try await mcpRegistryCall(
      registry, tool: "create_calendar_event",
      arguments: [
        "title": .string("Standup"), "start_date": .string("2026-11-03"),
        "start_time": .string("09:00"),
        "recurrence": .object(["freq": .string("weekly"), "byday": .array([.string("TU")])]),
      ])
    let repeatingID = try #require(repeating.structuredContent?.objectValue?["id"]?.stringValue)
    _ = try await mcpRegistryCall(
      registry, tool: "update_calendar_event",
      arguments: ["event_id": .string(repeatingID), "start_date": .string("2026-11-10")])
    let repeatingEntry = try await changelogEntry(registry)

    let refused = try await mcpRegistryCall(
      registry, tool: "undo_ai_change",
      arguments: ["changelog_id": .string(try #require(repeatingEntry["id"]?.stringValue))])
    expectMCPStructuredError(refused, code: "validation", tool: "undo_ai_change")
    #expect(mcpTextContent(refused).contains("another first day or pattern"))

    let single = try await mcpRegistryCall(
      registry, tool: "create_calendar_event",
      arguments: [
        "title": .string("Dentist"), "start_date": .string("2026-11-03"),
        "start_time": .string("09:00"),
      ])
    let singleID = try #require(single.structuredContent?.objectValue?["id"]?.stringValue)
    _ = try await mcpRegistryCall(
      registry, tool: "update_calendar_event",
      arguments: ["event_id": .string(singleID), "title": .string("Dentist (moved)")])
    let singleID2 = try #require(try await changelogEntry(registry)["id"]?.stringValue)
    for _ in 0..<2 {
      _ = try await mcpRegistryCall(
        registry, tool: "undo_ai_change", arguments: ["changelog_id": .string(singleID2)])
    }
    let again = try await mcpRegistryCall(
      registry, tool: "undo_ai_change", arguments: ["changelog_id": .string(singleID2)])
    #expect(again.isError != true)
    #expect(mcpTextContent(again).contains("Nothing to undo: the event"))
  }
}
