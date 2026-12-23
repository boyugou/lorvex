import Foundation
import LorvexCore
import LorvexDomain
import MCP
import Testing

@testable import LorvexMCPHost

@Suite("Apple Calendar cache coverage through MCP")
struct MCPEventKitCacheCoverageTests {
  private let zone = "America/Los_Angeles"
  private let springForward = "2030-03-10"

  private func logicalWindow(_ from: String, _ to: String) throws -> DateInterval {
    let range = try #require(
      PlannedDayBridge.instantRange(
        fromLogicalDay: from, throughLogicalDay: to, timezoneName: zone))
    return DateInterval(start: range.start, end: range.endExclusive)
  }

  private func cache(_ result: CallTool.Result) throws -> [String: Value] {
    #expect(result.isError != true)
    return try #require(result.structuredContent?.objectValue?["eventkit_cache"]?.objectValue)
  }

  @Test("Successful empty fetches cover only their actual instants")
  func emptyWindows() async throws {
    let (registry, service) = try mcpInMemoryRegistryWithService()
    _ = try await service.setPreference(key: "timezone", value: zone)
    try service.setEventKitScopeEnabled(true)
    let from = "2030-03-09"
    let to = "2030-03-11"

    func timeline() async throws -> CallTool.Result {
      try await mcpRegistryCall(
        registry, tool: "get_calendar_timeline",
        arguments: ["from": .string(from), "to": .string(to)])
    }

    #expect(try cache(await timeline())["status"]?.stringValue == "unknown")
    let springDay = try logicalWindow(springForward, springForward)
    #expect(springDay.duration == 23 * 60 * 60)
    let before = try logicalWindow(from, from)
    for (day, window) in [(from, before), (springForward, springDay)] {
      try service.ingestEventKitEvents(
        [], builtAtMode: .fullDetails, windowStart: day, windowEnd: day,
        fetchedWindow: window, calendarFilter: .all)
    }

    let loaded = try await timeline()
    let covered = try cache(loaded)
    #expect(covered["status"]?.stringValue == "partial")
    #expect(
      covered["observed"]?.arrayValue == [
        .object([
          "start_at": .string("2030-03-09T08:00:00.000Z"),
          "end_before": .string("2030-03-11T07:00:00.000Z"),
        ])
      ])
    #expect(loaded.structuredContent?.objectValue?["events"]?.arrayValue?.isEmpty == true)
    #expect(mcpTextContent(loaded).contains("incomplete cached Apple Calendar coverage"))

    let coveredPlan = try await mcpRegistryCall(
      registry, tool: "propose_daily_schedule", arguments: ["date": .string(springForward)])
    #expect(try cache(coveredPlan)["status"]?.stringValue == "cached")
    let unknownPlan = try await mcpRegistryCall(
      registry, tool: "propose_daily_schedule", arguments: ["date": .string(to)])
    #expect(try cache(unknownPlan)["status"]?.stringValue == "unknown")
    #expect(mcpTextContent(unknownPlan).contains("incomplete cached Apple Calendar coverage"))
    let excluded = try await mcpRegistryCall(
      registry, tool: "propose_daily_schedule",
      arguments: ["date": .string(to), "include_calendar_events": .bool(false)])
    #expect(try cache(excluded)["status"]?.stringValue == "excluded")
  }

  @Test("Calendar selection changes and scope disable invalidate old observations")
  func invalidation() async throws {
    let (registry, service) = try mcpInMemoryRegistryWithService()
    _ = try await service.setPreference(key: "timezone", value: zone)
    let next = "2030-03-11"
    try service.ingestEventKitEvents(
      [], builtAtMode: .fullDetails, windowStart: springForward, windowEnd: springForward,
      fetchedWindow: logicalWindow(springForward, springForward), calendarFilter: .all)
    let changed = EventKitCalendarFilter(includedCalendarIDs: ["example"], excludedCalendarIDs: [])
    try service.ingestEventKitEvents(
      [], builtAtMode: .fullDetails, windowStart: next, windowEnd: next,
      fetchedWindow: logicalWindow(next, next), calendarFilter: changed)

    func status(for date: String) async throws -> String? {
      let result = try await mcpRegistryCall(
        registry, tool: "get_calendar_timeline",
        arguments: ["from": .string(date), "to": .string(date)])
      return try cache(result)["status"]?.stringValue
    }
    #expect(try await status(for: springForward) == "unknown")
    #expect(try await status(for: next) == "cached")
    try service.setEventKitScopeEnabled(false)
    #expect(try await status(for: next) == "unavailable")
    func gap() async throws -> String? {
      let result = try await mcpRegistryCall(
        registry, tool: "get_calendar_timeline",
        arguments: ["from": .string(next), "to": .string(next)])
      return try cache(result)["reason"]?.stringValue
    }
    #expect(try await gap() == "not_connected")
    _ = try await service.setPreference(
      key: PreferenceKeys.devCalendarAiAccessMode, value: CalendarAiAccessMode.off.asString)
    #expect(try await gap() == "not_shared")
    _ = try await service.setPreference(
      key: PreferenceKeys.devCalendarAiAccessMode, value: CalendarAiAccessMode.fullDetails.asString)
    try service.setEventKitScopeEnabled(true)
    #expect(try await status(for: next) == "unknown")
  }
}
