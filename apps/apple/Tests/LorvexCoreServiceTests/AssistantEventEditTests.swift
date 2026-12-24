import XCTest

@testable import LorvexCore

/// Reviewing an assistant's update to a calendar event: what it compares, what can be put back, and
/// which updates the activity list offers to open.
final class AssistantEventEditTests: XCTestCase {
  private func create(
    _ service: SwiftLorvexCoreService, recurrence: TaskRecurrenceRule? = nil
  ) async throws -> CalendarTimelineEvent {
    try await service.createCalendarEvent(
      title: "Dentist", startDate: "2027-01-04", endDate: nil, startTime: "09:00", endTime: "10:00",
      allDay: false, location: "Clinic", notes: "Bring forms", recurrence: recurrence,
      timezone: "America/Los_Angeles", url: nil, color: nil, eventType: nil, personName: nil, attendees: nil)
  }

  private static func update(
    _ service: SwiftLorvexCoreService, _ id: String, title: String? = nil, startTime: String? = nil,
    endTime: String? = nil, location: String? = nil, notes: String? = nil, color: String? = nil,
    eventType: String? = nil
  ) async throws {
    _ = try await service.updateCalendarEvent(
      id: id, title: title, startDate: nil, endDate: nil, startTime: startTime, endTime: endTime,
      allDay: nil, location: location, notes: notes, recurrence: .unset, timezone: nil, url: nil,
      color: color, eventType: eventType, personName: nil, attendees: .unset)
  }

  private func assist<Value: Sendable>(_ write: @Sendable () async throws -> Value) async throws -> Value {
    try await SwiftLorvexCoreService.$currentInitiator.withValue(
      SwiftLorvexCoreService.ChangelogInitiator.assistant
    ) { try await write() }
  }

  private func newest(_ service: SwiftLorvexCoreService) async throws -> AssistantActivity {
    let entries = try await service.loadAssistantActivity(limit: 1).entries
    return try XCTUnwrap(entries.first)
  }

  func testComparesTheEventAndPutsBackWhatIsChosen() async throws {
    let service = try SwiftLorvexCoreService.inMemory()
    let event = try await create(service)
    try await assist {
      try await Self.update(
        service, event.id, title: "Dentist check-up", startTime: "11:00", endTime: "12:00",
        location: "Main Street", color: "#EF4444")
    }
    let entry = try await newest(service)
    XCTAssertEqual(entry.subject, .event)
    XCTAssertTrue(entry.items.first?.changeID != nil)
    // A person moved it to another place since.
    try await Self.update(service, event.id, location: "Harbor")

    let review = try await service.previewAssistantEdit(id: entry.id)
    XCTAssertEqual(review.fields, ["title", "schedule", "location", "color"])
    XCTAssertEqual(review.protected, ["location"])
    XCTAssertTrue(review.allowsSelection)
    XCTAssertEqual(review.before.event?.startTime, "09:00")
    XCTAssertEqual(review.after.event?.startTime, "11:00")
    XCTAssertEqual(review.current.event?.location, "Harbor")

    let outcome = try await service.undoAssistantEdit(review, fields: ["schedule"])
    XCTAssertEqual(outcome?.reverted, ["schedule"])
    XCTAssertEqual(outcome?.kept, ["title", "location", "color"])
    let stored = try await service.getCalendarEvent(id: event.id)
    XCTAssertEqual(stored?.startTime, "09:00")
    XCTAssertEqual(stored?.endTime, "10:00")
    XCTAssertEqual(stored?.title, "Dentist check-up")
    XCTAssertEqual(stored?.location, "Harbor")

    let stale = try await service.undoAssistantEdit(review, fields: ["title"])
    XCTAssertNil(stale, "the event changed after it was reviewed")
    let refreshed = try await service.previewAssistantEdit(id: entry.id)
    let rest = try await service.undoAssistantEdit(refreshed)
    XCTAssertEqual(rest?.reverted, ["title", "color"])
    XCTAssertEqual(rest?.event?.title, "Dentist")
    XCTAssertNil(rest?.event?.color)
  }

  func testComparesARepeatingEventThatKeptItsDays() async throws {
    let service = try SwiftLorvexCoreService.inMemory()
    let series = try await create(service, recurrence: TaskRecurrenceRule(freq: .weekly))
    try await assist { try await Self.update(service, series.id, title: "Weekly check-up") }
    var entry = try await newest(service)
    XCTAssertEqual(entry.action, .changed)
    XCTAssertEqual(
      entry.route(to: entry.items[0]), .event(series.id), "it opens on the next occurrence, not on its first day")
    let edit = try await service.previewAssistantEdit(id: XCTUnwrap(entry.items.first?.changeID))
    XCTAssertEqual(edit.restorable, ["title"])
    let result = try await service.undoAssistantEdit(edit)
    XCTAssertEqual(result?.event?.title, "Dentist")

    _ = try await assist {
      try await service.editScopedCalendarEvent(
        eventID: series.id, occurrenceDate: series.startDate, scope: CalendarEventEditScope.allEvents.rawValue,
        updates: ScopedCalendarEventUpdates(recurrence: .set(TaskRecurrenceRule(freq: .monthly))))
    }
    entry = try await newest(service)
    XCTAssertEqual(entry.action, .changed)
    XCTAssertNil(entry.items.first?.changeID, "other days make it another series")
  }

  func testOffersNoReviewOfWhatItDoesNotShow() async throws {
    let service = try SwiftLorvexCoreService.inMemory()

    let event = try await create(service)
    try await assist { try await Self.update(service, event.id, eventType: "birthday") }
    var entry = try await newest(service)
    XCTAssertEqual(entry.items.map(\.id), [event.id])
    XCTAssertFalse(entry.items.first?.changeID != nil, "the app does not show an event's type")

    try await assist { try await Self.update(service, event.id, notes: "") }
    entry = try await newest(service)
    XCTAssertTrue(entry.items.first?.changeID != nil)
    try await service.deleteCalendarEvent(id: event.id)
    let entries = try await service.loadAssistantActivity(limit: 10).entries
    XCTAssertFalse(entries.flatMap(\.items).contains { $0.changeID != nil }, "the event is gone")
  }

  func testAStoredEventReadsInTheCalendarsTimeZone() async throws {
    let service = try SwiftLorvexCoreService.inMemory()
    let event = try await create(service)
    let tokyo = try XCTUnwrap(TimeZone(identifier: "Asia/Tokyo"))
    let shown = event.shown(in: tokyo)
    XCTAssertEqual([shown.startDate, shown.startTime], ["2027-01-05", "02:00"])
    XCTAssertEqual([shown.endDate, shown.endTime], [nil, "03:00"])
    XCTAssertEqual(shown.shown(in: tokyo), shown)
    let home = try XCTUnwrap(TimeZone(identifier: "America/Los_Angeles"))
    XCTAssertEqual(event.shown(in: home), event)
    var allDay = event
    (allDay.allDay, allDay.startTime, allDay.endTime) = (true, nil, nil)
    XCTAssertEqual(allDay.shown(in: tokyo), allDay)
  }
}
