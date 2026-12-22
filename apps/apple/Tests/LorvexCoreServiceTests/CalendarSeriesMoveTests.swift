import Foundation
import LorvexWorkflow
import Testing

@testable import LorvexCore

/// Moving one occurrence of a repeating event to another day, for all events or
/// for this and the following ones: the rule follows, and no other day is lost.
@Suite("Calendar series moves")
struct CalendarSeriesMoveTests {
  private func makeSeries(
    _ rule: TaskRecurrenceRule, from day: String, through endDay: String? = nil
  ) async throws -> (SwiftLorvexCoreService, CalendarTimelineEvent) {
    let service = try SwiftLorvexCoreService.inMemory()
    _ = try await service.setPreference(key: "timezone", value: "UTC")
    let event = try await service.createCalendarEvent(
      title: "Class", startDate: day, endDate: endDay, startTime: "09:00", endTime: "10:00", allDay: false,
      location: nil, notes: nil, recurrence: rule, timezone: "UTC", url: nil, color: nil, eventType: nil,
      personName: nil, attendees: nil)
    return (service, event)
  }

  private func days(_ service: SwiftLorvexCoreService, _ from: String, _ to: String) async throws -> [String] {
    try await service.loadCalendarTimeline(from: from, to: to).events.map(\.startDate)
  }

  private func move(
    _ service: SwiftLorvexCoreService, _ event: CalendarTimelineEvent, _ day: String, to newDay: String,
    scope: CalendarEventEditScope
  ) async throws {
    _ = try await service.editScopedCalendarEvent(
      eventID: event.eventID, occurrenceDate: day, scope: scope.rawValue,
      updates: ScopedCalendarEventUpdates(startDate: newDay, endDate: newDay, datesFollowOccurrence: true))
  }

  @Test("All events: every occurrence moves, the earlier ones too")
  func allEventsKeepsEarlierOccurrences() async throws {
    let (service, event) = try await makeSeries(TaskRecurrenceRule(freq: .weekly, byDay: ["TU"]), from: "2026-06-02")
    try await move(service, event, "2026-06-16", to: "2026-06-17", scope: .allEvents)
    #expect(
      try await days(service, "2026-06-01", "2026-06-30") == ["2026-06-03", "2026-06-10", "2026-06-17", "2026-06-24"])
  }

  @Test("All events: one of several weekdays moves, and the others stay")
  func allEventsMovesOneWeekday() async throws {
    let rule = TaskRecurrenceRule(freq: .weekly, byDay: ["MO", "WE", "FR"])
    let (service, event) = try await makeSeries(rule, from: "2026-06-01")
    try await move(service, event, "2026-06-10", to: "2026-06-11", scope: .allEvents)
    #expect(
      try await days(service, "2026-06-01", "2026-06-12")
        == ["2026-06-01", "2026-06-04", "2026-06-05", "2026-06-08", "2026-06-11", "2026-06-12"])

    let (other, first) = try await makeSeries(rule, from: "2026-06-01")
    try await move(other, first, "2026-06-08", to: "2026-06-09", scope: .allEvents)
    #expect(
      try await days(other, "2026-06-01", "2026-06-12")
        == ["2026-06-02", "2026-06-03", "2026-06-05", "2026-06-09", "2026-06-10", "2026-06-12"])
  }

  /// A class on Tuesdays and Thursdays from Tuesday, June 2.
  @Test(
    "All events: a weekday that moves past another one takes no occurrence with it",
    arguments: [
      ("2026-06-09", "2026-06-12", ["2026-06-04", "2026-06-05", "2026-06-11", "2026-06-12"]),
      ("2026-06-11", "2026-06-08", ["2026-06-01", "2026-06-02", "2026-06-08", "2026-06-09"]),
      ("2026-06-11", "2026-06-10", ["2026-06-02", "2026-06-03", "2026-06-09", "2026-06-10"]),
      ("2026-06-09", "2026-06-10", ["2026-06-03", "2026-06-04", "2026-06-10", "2026-06-11"]),
    ])
  func allEventsMovesPastAnotherWeekday(day: String, newDay: String, expected: [String]) async throws {
    let rule = TaskRecurrenceRule(freq: .weekly, byDay: ["TU", "TH"])
    let (service, event) = try await makeSeries(rule, from: "2026-06-02")
    try await move(service, event, day, to: newDay, scope: .allEvents)
    #expect(try await days(service, "2026-05-25", "2026-06-14") == expected)

    // The edit form sends the rule it wrote for the new day.
    let (form, first) = try await makeSeries(rule, from: "2026-06-02")
    let codes = ["MO", "TU", "WE", "TH", "FR", "SA", "SU"]
    let written = codes.filter { code in expected.contains { CalendarNormalization.weekdayCode(for: $0) == code } }
    _ = try await form.editScopedCalendarEvent(
      eventID: first.eventID, occurrenceDate: day, scope: CalendarEventEditScope.allEvents.rawValue,
      updates: ScopedCalendarEventUpdates(
        startDate: newDay, endDate: newDay, recurrence: .set(TaskRecurrenceRule(freq: .weekly, byDay: written)),
        datesFollowOccurrence: true))
    #expect(try await days(form, "2026-05-25", "2026-06-14") == expected)
  }

  @Test("All events: a series with an end date keeps its last occurrence and gains none")
  func allEventsKeepsTheLastOccurrence() async throws {
    for (until, newDay, expected) in [
      ("2026-06-16", "2026-06-10", ["2026-06-03", "2026-06-10", "2026-06-17"]),
      ("2026-06-22", "2026-06-08", ["2026-06-01", "2026-06-08", "2026-06-15"]),
    ] {
      let (service, event) = try await makeSeries(
        TaskRecurrenceRule(freq: .weekly, byDay: ["TU"], until: until), from: "2026-06-02")
      try await move(service, event, "2026-06-09", to: newDay, scope: .allEvents)
      #expect(try await days(service, "2026-05-25", "2026-06-30") == expected)
    }
    let (service, event) = try await makeSeries(
      TaskRecurrenceRule(freq: .monthly, until: "2026-08-15"), from: "2026-06-15")
    try await move(service, event, "2026-07-15", to: "2026-07-17", scope: .allEvents)
    #expect(try await days(service, "2026-06-01", "2026-09-30") == ["2026-06-17", "2026-07-17", "2026-08-17"])
  }

  @Test("A tool's all-events dates are the series' own first day")
  func toolDatesNameTheSeries() async throws {
    let (service, event) = try await makeSeries(TaskRecurrenceRule(freq: .daily), from: "2026-06-01")
    _ = try await service.editScopedCalendarEvent(
      eventID: event.eventID, occurrenceDate: "2026-06-05", scope: "all_in_series",
      updates: ScopedCalendarEventUpdates(startDate: "2026-06-03"))
    #expect(try await days(service, "2026-06-01", "2026-06-05") == ["2026-06-03", "2026-06-04", "2026-06-05"])
  }

  @Test(
    "This and following: the rule follows to a later or an earlier day",
    arguments: [
      ("2026-06-17", ["2026-06-02", "2026-06-09", "2026-06-17", "2026-06-24"]),
      ("2026-06-15", ["2026-06-02", "2026-06-09", "2026-06-15", "2026-06-22", "2026-06-29"]),
    ])
  func followingWeekly(newDay: String, expected: [String]) async throws {
    let (service, event) = try await makeSeries(TaskRecurrenceRule(freq: .weekly, byDay: ["TU"]), from: "2026-06-02")
    try await move(service, event, "2026-06-16", to: newDay, scope: .thisAndFollowing)
    #expect(try await days(service, "2026-06-01", "2026-06-30") == expected)
    // Each of the tail's days can still be changed on its own.
    let first = try #require(
      try await service.loadCalendarTimeline(from: newDay, to: newDay).events.first)
    _ = try await service.deleteScopedCalendarEvent(
      eventID: first.eventID, occurrenceDate: newDay, scope: "this_only")
    #expect(try await days(service, "2026-06-01", "2026-06-30") == expected.filter { $0 != newDay })
  }

  @Test("This and following: a monthly event keeps to its new day of the month")
  func followingMonthly() async throws {
    let (service, event) = try await makeSeries(TaskRecurrenceRule(freq: .monthly), from: "2026-01-15")
    try await move(service, event, "2026-03-15", to: "2026-03-20", scope: .thisAndFollowing)
    #expect(
      try await days(service, "2026-01-01", "2026-05-31")
        == ["2026-01-15", "2026-02-15", "2026-03-20", "2026-04-20", "2026-05-20"])
  }

  @Test("The last occurrence of a multi-day event shows until it ends, by date or by count")
  func lastOccurrenceRunsToItsEnd() async throws {
    for rule in [
      TaskRecurrenceRule(freq: .weekly, byDay: ["MO"], until: "2026-06-15"),
      TaskRecurrenceRule(freq: .weekly, byDay: ["MO"], count: 3),
    ] {
      let (service, event) = try await makeSeries(rule, from: "2026-06-01", through: "2026-06-04")
      #expect(try await days(service, "2026-06-18", "2026-06-18") == ["2026-06-15"])
      #expect(try await days(service, "2026-06-19", "2026-06-19") == [])
      #expect(try await service.getDayBlocks(on: "2026-06-17", for: event))
    }
  }
}

extension SwiftLorvexCoreService {
  fileprivate func getDayBlocks(on day: String, for event: CalendarTimelineEvent) async throws -> Bool {
    try await loadCalendarTimeline(from: day, to: day).events.contains { $0.eventID == event.eventID }
  }
}
