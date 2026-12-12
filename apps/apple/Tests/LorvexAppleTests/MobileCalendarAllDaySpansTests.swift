import LorvexCore
import Testing

@testable import LorvexMobile

@Suite("Mobile all-day calendar spans")
struct MobileCalendarAllDaySpansTests {
  @Test("A span continues across the visible days, and overlapping spans get another row")
  func laysOutVisiblePortions() throws {
    let days = try buildDays([
      event("offsite", from: "2026-12-04", through: "2026-12-08"),
      event("workshop", from: "2026-12-07", through: "2026-12-10"),
      event("retreat", from: "2026-12-11", through: "2026-12-14"),
      event("holiday", from: "2026-12-09", through: nil),
    ])
    let rows = MobileCalendarAllDaySpans.rows(in: days)
    #expect(rows.map { $0.map(\.event.id) } == [["offsite", "retreat"], ["workshop"]])
    #expect(rows.map { $0.map(\.columns) } == [[0..<3, 5..<7], [1..<5]])
  }

  @Test("Separate recurring occurrences and long timed events keep their own day entries")
  func doesNotJoinDifferentOccurrences() throws {
    let days = try buildDays([
      event("routine-monday", series: "routine", from: "2026-12-07", through: nil),
      event("routine-tuesday", series: "routine", from: "2026-12-08", through: nil),
      event("long-timed", from: "2026-12-09", through: "2026-12-11", allDay: false),
    ])
    #expect(days[1].allDayEvents.contains { $0.id == "routine-monday" })
    #expect(days[2].allDayEvents.contains { $0.id == "routine-tuesday" })
    #expect(days[3].allDayEvents.contains { $0.id == "long-timed" })
    #expect(MobileCalendarAllDaySpans.rows(in: days).isEmpty)
  }

  private func buildDays(_ events: [CalendarTimelineEvent]) throws -> [CalendarGridDay] {
    let parser = LorvexDateFormatters.ymdUTC
    let start = try #require(parser.date(from: "2026-12-06"))
    return CalendarGridModel.buildDays(
      rangeStart: start, dayCount: 7,
      calendar: LorvexDateFormatters.gregorianCalendar(timeZone: .gmt),
      events: events, tasks: [], dayKeyFor: { parser.string(from: $0) })
  }

  private func event(
    _ id: String, series: String? = nil, from start: String, through end: String?, allDay: Bool = true
  ) -> CalendarTimelineEvent {
    CalendarTimelineEvent(
      id: id, seriesID: series, title: series ?? id, source: "lorvex", editable: true, startDate: start,
      startTime: allDay ? nil : "10:00", endDate: end, endTime: allDay ? nil : "11:00", allDay: allDay,
      location: nil, color: nil, eventType: "event", timezone: "UTC", isRecurring: series != nil)
  }
}
