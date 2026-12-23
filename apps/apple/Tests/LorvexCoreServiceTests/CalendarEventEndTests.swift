import Testing

@testable import LorvexCore

/// Where an event ends after a change that does not name its end day.
struct CalendarEventEndTests {
  struct Times: Equatable, CustomStringConvertible {
    var startDate: String
    var startTime: String?
    var endDate: String?
    var endTime: String?

    init(_ startDate: String, _ startTime: String?, _ endDate: String?, _ endTime: String?) {
      self.startDate = startDate
      self.startTime = startTime
      self.endDate = endDate == startDate ? nil : endDate
      self.endTime = endTime
    }

    init(_ event: CalendarTimelineEvent) {
      self.init(event.startDate, event.startTime, event.endDate, event.endTime)
    }

    var description: String { "\(startDate) \(startTime ?? "-") to \(endDate ?? startDate) \(endTime ?? "-")" }
  }

  struct Change: CustomStringConvertible {
    var description: String
    var stored: Times
    var startDate: String?
    var startTime: String?
    var endTime: String?
    var expected: Times
  }

  static let changes: [Change] = [
    Change(
      description: "a later start time keeps the hour",
      stored: Times("2026-12-01", "09:00", nil, "10:00"), startTime: "15:00",
      expected: Times("2026-12-01", "15:00", nil, "16:00")),
    Change(
      description: "an earlier start time does not make the event longer",
      stored: Times("2026-12-01", "09:00", nil, "10:00"), startTime: "08:00",
      expected: Times("2026-12-01", "08:00", nil, "09:00")),
    Change(
      description: "a late start runs past midnight",
      stored: Times("2026-12-01", "09:00", nil, "11:00"), startTime: "23:00",
      expected: Times("2026-12-01", "23:00", "2026-12-02", "01:00")),
    Change(
      description: "a night event moved to the morning ends that day",
      stored: Times("2026-12-01", "22:00", "2026-12-02", "01:00"), startTime: "09:00",
      expected: Times("2026-12-01", "09:00", nil, "12:00")),
    Change(
      description: "a night event moved to another day stays a night event",
      stored: Times("2026-12-01", "22:00", "2026-12-02", "01:00"), startDate: "2026-12-08",
      expected: Times("2026-12-08", "22:00", "2026-12-09", "01:00")),
    Change(
      description: "daytime hours end a night event on the day it starts",
      stored: Times("2026-12-01", "22:00", "2026-12-02", "01:00"), startTime: "09:00", endTime: "10:00",
      expected: Times("2026-12-01", "09:00", nil, "10:00")),
    Change(
      description: "a later end still ends the night event the next day",
      stored: Times("2026-12-01", "22:00", "2026-12-02", "01:00"), endTime: "02:00",
      expected: Times("2026-12-01", "22:00", "2026-12-02", "02:00")),
    Change(
      description: "an end before midnight ends the night event the same day",
      stored: Times("2026-12-01", "22:00", "2026-12-02", "01:00"), endTime: "23:30",
      expected: Times("2026-12-01", "22:00", nil, "23:30")),
    Change(
      description: "a conference moved with new hours keeps its three days",
      stored: Times("2026-12-01", "09:00", "2026-12-03", "17:00"), startDate: "2026-12-08",
      startTime: "10:00", endTime: "16:00",
      expected: Times("2026-12-08", "10:00", "2026-12-10", "16:00")),
    Change(
      description: "an open end stays open",
      stored: Times("2026-12-01", "09:00", nil, nil), startTime: "15:00",
      expected: Times("2026-12-01", "15:00", nil, nil)),
    Change(
      description: "an all-day trip keeps its days",
      stored: Times("2026-12-01", nil, "2026-12-03", nil), startDate: "2026-11-30",
      expected: Times("2026-11-30", nil, "2026-12-02", nil)),
  ]

  private func create(
    _ service: SwiftLorvexCoreService, _ times: Times, repeats: TaskRecurrenceRule? = nil
  ) async throws -> CalendarTimelineEvent {
    try await service.createCalendarEvent(
      title: "Event", startDate: times.startDate, endDate: times.endDate, startTime: times.startTime,
      endTime: times.endTime, allDay: times.startTime == nil, location: nil, notes: nil, recurrence: repeats,
      timezone: nil, url: nil, color: nil, eventType: nil, personName: nil, attendees: nil)
  }

  @Test(arguments: changes)
  func theEndFollowsAChangeOfTheEvent(_ change: Change) async throws {
    let service = try SwiftLorvexCoreService.inMemory()
    let event = try await create(service, change.stored)
    let updated = try await service.updateCalendarEvent(
      id: event.id, title: nil, startDate: change.startDate, endDate: nil, startTime: change.startTime,
      endTime: change.endTime, allDay: nil, location: nil, notes: nil)
    #expect(Times(updated) == change.expected)
  }

  @Test(arguments: changes)
  func theEndFollowsAChangeOfOneOccurrence(_ change: Change) async throws {
    let service = try SwiftLorvexCoreService.inMemory()
    let event = try await create(service, change.stored, repeats: TaskRecurrenceRule(freq: .weekly))
    let result = try await service.editScopedCalendarEvent(
      eventID: event.eventID, occurrenceDate: change.stored.startDate, scope: "this_only",
      updates: ScopedCalendarEventUpdates(
        startDate: change.startDate, startTime: change.startTime, endTime: change.endTime))
    #expect(try Times(#require(result.replacementEvent)) == change.expected)
  }

  @Test func theEndFollowsAChangeOfEveryOccurrence() async throws {
    let service = try SwiftLorvexCoreService.inMemory()
    let event = try await create(
      service, Times("2026-12-01", "09:00", nil, "10:00"), repeats: TaskRecurrenceRule(freq: .weekly))
    _ = try await service.editScopedCalendarEvent(
      eventID: event.eventID, occurrenceDate: "2026-12-08", scope: "all_in_series",
      updates: ScopedCalendarEventUpdates(startTime: "15:00"))
    let stored = try #require(try await service.getCalendarEvent(id: event.eventID))
    #expect(Times(stored) == Times("2026-12-01", "15:00", nil, "16:00"))
  }

  /// The app's editors send no days while an event keeps its number of days,
  /// even when its new hours would fit in one day.
  @Test func anOccurrenceEditedInTheAppKeepsItsDays() async throws {
    let service = try SwiftLorvexCoreService.inMemory()
    let event = try await create(
      service, Times("2026-12-01", "22:00", "2026-12-02", "21:00"), repeats: TaskRecurrenceRule(freq: .weekly))
    for scope in ["this_only", "all_in_series"] {
      let result = try await service.editScopedCalendarEvent(
        eventID: event.eventID, occurrenceDate: "2026-12-01", scope: scope,
        updates: ScopedCalendarEventUpdates(startTime: "22:00", endTime: "22:30", datesFollowOccurrence: true))
      let changed = try #require(result.replacementEvent ?? result.originalEvent)
      #expect(Times(changed) == Times("2026-12-01", "22:00", "2026-12-02", "22:30"), "\(scope)")
    }
  }
}
