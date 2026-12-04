import LorvexDomain
import LorvexStore
import XCTest

@testable import LorvexCore

final class CalendarSearchIndexTests: XCTestCase {
  func testAWindowWithOnlyAReplacementIndexesTheSeriesTitle() async throws {
    let core = try SwiftLorvexCoreService.inMemory()
    _ = try await core.setPreference(key: "timezone", value: "UTC")
    let series = try await core.createCalendarEvent(
      title: "Weekly planning", startDate: "2026-11-03", endDate: nil, startTime: "09:00",
      endTime: "10:00", allDay: false, location: nil, notes: nil,
      recurrence: TaskRecurrenceRule(freq: .weekly, count: 2), timezone: "UTC",
      url: nil, color: nil, eventType: nil, personName: nil, attendees: nil)
    _ = try await core.editScopedCalendarEvent(
      eventID: series.id, occurrenceDate: "2026-11-03",
      scope: CalendarEventEditScope.thisEvent.rawValue,
      updates: ScopedCalendarEventUpdates(title: "One-off title"))

    let onlyReplacement = try await core.loadCalendarTimeline(from: "2026-11-03", to: "2026-11-03")
    XCTAssertEqual(onlyReplacement.events.map(\.title), ["One-off title"])
    let expected = [CalendarSearchIndexEntry(eventID: series.id, title: "Weekly planning")]
    let oneDay = try await core.loadCalendarSearchIndex(from: "2026-11-03", to: "2026-11-03")
    let bothOccurrences = try await core.loadCalendarSearchIndex(from: "2026-11-03", to: "2026-11-10")
    let betweenOccurrences = try await core.loadCalendarSearchIndex(from: "2026-11-04", to: "2026-11-09")
    XCTAssertEqual(oneDay, expected)
    XCTAssertEqual(bothOccurrences, expected)
    XCTAssertTrue(betweenOccurrences.isEmpty)
  }

  func testProviderTitlesFollowCalendarAccess() async throws {
    let core = try SwiftLorvexCoreService.inMemory()
    _ = try await core.setPreference(key: "timezone", value: "UTC")
    let imported = EventKitFetchedEvent(
      key: "appointment", title: "Shared appointment", notes: "Private notes",
      startDate: "2026-11-03", startTime: "09:00", endDate: "2026-11-03", endTime: "09:30",
      allDay: false, location: "Private location", timezone: "UTC")

    for (mode, expectedTitles) in [
      (CalendarAiAccessMode.fullDetails, ["Shared appointment"]),
      (.busyOnly, ["Busy"]),
      (.off, []),
    ] {
      _ = try await core.setPreference(key: PreferenceKeys.devCalendarAiAccessMode, value: mode.asString)
      if mode.includesProvider {
        let rows = EventKitIngest.providerRows(from: [imported], scope: "device", accessMode: mode)
        _ = try core.ingestEventKitEvents(
          rows, builtAtMode: mode, windowStart: "2026-11-01", windowEnd: "2026-11-06")
      }
      let entries = try await core.loadCalendarSearchIndex(from: "2026-11-03", to: "2026-11-03")
      XCTAssertEqual(entries.map(\.title), expectedTitles, mode.asString)
    }
  }
}
