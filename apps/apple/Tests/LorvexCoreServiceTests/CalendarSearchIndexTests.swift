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

  func testEventsOfTheSystemCalendarStayOutOfTheIndex() async throws {
    let core = try SwiftLorvexCoreService.inMemory()
    _ = try await core.setPreference(key: "timezone", value: "UTC")
    _ = try await core.setPreference(
      key: PreferenceKeys.devCalendarAiAccessMode, value: CalendarAiAccessMode.fullDetails.asString)
    let imported = EventKitFetchedEvent(
      key: "appointment", title: "Shared appointment", notes: "Private notes",
      startDate: "2026-11-03", startTime: "09:00", endDate: "2026-11-03", endTime: "09:30",
      allDay: false, location: "Private location", timezone: "UTC")
    _ = try core.ingestEventKitEvents(
      EventKitIngest.providerRows(from: [imported], scope: "device", accessMode: .fullDetails),
      builtAtMode: .fullDetails, windowStart: "2026-11-01", windowEnd: "2026-11-06")
    let own = try await makeEvent(core, "Dentist", on: "2026-11-03")

    let shown = try await core.loadCalendarTimeline(from: "2026-11-03", to: "2026-11-03")
    XCTAssertEqual(Set(shown.events.map(\.title)), ["Shared appointment", "Dentist"])
    let entries = try await core.loadCalendarSearchIndex(from: "2026-11-03", to: "2026-11-03")
    XCTAssertEqual(entries, [CalendarSearchIndexEntry(eventID: own.id, title: "Dentist")])
  }

  func testAFoundEventOpensOnItsNextOccurrenceOrElseItsLast() async throws {
    let core = try SwiftLorvexCoreService.inMemory()
    _ = try await core.setPreference(key: "timezone", value: "UTC")
    let once = try await makeEvent(core, "Dentist", on: "2026-11-03")
    let weekly = try await makeEvent(
      core, "Weekly planning", on: "2026-11-03", recurrence: TaskRecurrenceRule(freq: .weekly, count: 3))
    let trip = try await makeEvent(core, "Trip", on: "2026-11-08", until: "2026-11-12")

    func day(_ id: String, today: String) async throws -> String? {
      try await core.foundOccurrence(ofEvent: id, today: today)?.startDate
    }
    let results = [
      try await day(once.id, today: "2026-10-30"), try await day(once.id, today: "2026-11-20"),
      try await day(weekly.eventID, today: "2026-11-10"), try await day(weekly.eventID, today: "2026-11-11"),
      try await day(weekly.eventID, today: "2026-12-01"), try await day(trip.id, today: "2026-11-11"),
      try await day("gone", today: "2026-11-03"), try await day(once.id, today: "2028-11-03"),
    ]
    XCTAssertEqual(
      results,
      [
        "2026-11-03", "2026-11-03", "2026-11-10", "2026-11-17", "2026-11-17", "2026-11-08", nil, "2026-11-03",
      ])
  }

  private func makeEvent(
    _ core: SwiftLorvexCoreService, _ title: String, on day: String, until end: String? = nil,
    recurrence: TaskRecurrenceRule? = nil
  ) async throws -> CalendarTimelineEvent {
    try await core.createCalendarEvent(
      title: title, startDate: day, endDate: end, startTime: end == nil ? "09:00" : nil,
      endTime: end == nil ? "10:00" : nil, allDay: end != nil, location: nil, notes: nil,
      recurrence: recurrence, timezone: "UTC", url: nil, color: nil, eventType: nil, personName: nil,
      attendees: nil)
  }
}
