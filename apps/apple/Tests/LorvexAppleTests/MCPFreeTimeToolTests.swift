import Foundation
import LorvexCore
import MCP
import Testing

@testable import LorvexMCPHost

@Suite("MCP get_free_time")
struct MCPFreeTimeToolTests {
  private func freeTime(
    _ registry: ToolRegistry, _ arguments: [String: Value] = [:]
  ) async throws -> [String: Value] {
    let result = try await mcpRegistryCall(registry, tool: "get_free_time", arguments: arguments)
    try #require(result.isError != true, "\(mcpTextContent(result))")
    return try #require(result.structuredContent?.objectValue)
  }

  @Test("the openings around a day's events, with the all-day ones listed")
  func openingsAroundEvents() async throws {
    let registry = try mcpInMemoryRegistry()
    for arguments: [String: Value] in [
      ["title": .string("Call"), "start_time": .string("10:00"), "end_time": .string("11:00")],
      ["title": .string("Company day off"), "all_day": .bool(true)],
    ] {
      let created = try await mcpRegistryCall(
        registry, tool: "create_calendar_event",
        arguments: arguments.merging(["start_date": .string("2030-05-21")]) { $1 })
      try #require(created.isError != true, "\(mcpTextContent(created))")
    }
    let report = try await freeTime(
      registry,
      [
        "from": .string("2030-05-20"), "to": .string("2030-05-21"),
        "working_hours_start": .string("09:00"), "working_hours_end": .string("17:00"),
      ])
    #expect(report["from"]?.stringValue == "2030-05-20" && report["to"]?.stringValue == "2030-05-21")
    #expect(
      report["working_hours"] == .object(["start": .string("09:00"), "end": .string("17:00")]))
    let days = (report["days"]?.arrayValue ?? []).compactMap(\.objectValue)
    #expect(days.map { $0["weekday"]?.stringValue } == ["Monday", "Tuesday"])
    #expect(days.map { $0["free_minutes"]?.intValue } == [480, 420])
    #expect(
      days.last?["free"]
        == .array([
          .object(["start_time": .string("09:00"), "end_time": .string("10:00"), "minutes": .int(60)]),
          .object(["start_time": .string("11:00"), "end_time": .string("17:00"), "minutes": .int(360)]),
        ]))
    #expect(
      days.last?["all_day_events"]
        == .array([.object(["title": .string(SecurityFencing.fence("Company day off"))])]))
  }

  @Test("a call without dates covers the week from today")
  func defaultsToTheWeek() async throws {
    let registry = try mcpInMemoryRegistry()
    let report = try await freeTime(registry)
    #expect(report["from"]?.stringValue == (try await registry.logicalDay(nil)))
    #expect(report["days"]?.arrayValue?.count == 7)
    #expect(report["minimum_minutes"]?.intValue == 30)
  }

  @Test(
    "a range that is past, reversed, too long or malformed is refused",
    arguments: [
      ["from": "2020-01-01"], ["from": "2030-05-20", "to": "2030-05-19"],
      ["from": "2030-05-20", "to": "2030-06-20"], ["from": "next week"], ["to": "Friday"],
      ["working_hours_start": "9"],
    ])
  func refusedRange(arguments: [String: String]) async throws {
    let result = try await mcpRegistryCall(
      try mcpInMemoryRegistry(), tool: "get_free_time", arguments: arguments.mapValues(Value.string))
    expectMCPStructuredError(result, code: "validation", tool: "get_free_time")
  }

  @Test("the longest range is 31 days, and minimum_minutes is bounded")
  func bounds() async throws {
    let registry = try mcpInMemoryRegistry()
    let report = try await freeTime(
      registry, ["from": .string("2030-05-20"), "to": .string("2030-06-19")])
    #expect(report["days"]?.arrayValue?.count == 31)
    for minutes in [0, 1441] {
      let refused = try await mcpRegistryCall(
        registry, tool: "get_free_time", arguments: ["minimum_minutes": .int(minutes)])
      expectMCPStructuredError(refused, code: "validation", tool: "get_free_time")
    }
  }
}
