import Foundation
import LorvexCore
import Testing

@testable import LorvexApple

/// Which days and rows an agenda of the days ahead lists: the menu bar panel's
/// Next 7 Days and the day review's look at tomorrow.
@Suite("Agenda of the days ahead")
struct LorvexAgendaDayTests {
  private static func event(
    _ title: String, from start: String, until end: String? = nil, _ startTime: String? = "10:00",
    _ endTime: String? = "11:00", allDay: Bool = false
  ) -> CalendarTimelineEvent {
    CalendarTimelineEvent(
      id: title, title: title, source: "canonical", editable: true,
      startDate: start, startTime: allDay ? nil : startTime, endDate: end ?? start,
      endTime: allDay ? nil : endTime, allDay: allDay, location: nil, color: nil, eventType: "event",
      timezone: nil, isRecurring: false)
  }

  private static func task(
    _ title: String, on key: String, time: Range<Int>? = nil, status: LorvexTask.Status = .open
  ) -> LorvexTask {
    LorvexTask(
      id: title, title: title, notes: "", priority: .p2, status: status, dueDate: nil,
      plannedDate: LorvexDateFormatters.ymdUTC.date(from: key), plannedTime: time,
      estimatedMinutes: 30, tags: [])
  }

  @Test("Only the seven days after today with something on them are listed")
  func listsTheBusyDaysAfterToday() {
    let days = LorvexAgendaDay.build(
      todayKey: "2026-10-01",
      events: [
        Self.event("Today's meeting", from: "2026-10-01"),
        Self.event("Customer call", from: "2026-10-02"),
        Self.event("Far away", from: "2026-10-09"),
      ],
      tasks: [Self.task("Book the venue", on: "2026-10-05")])
    #expect(days.map(\.key) == ["2026-10-02", "2026-10-05"])
    #expect(LorvexAgendaDay.build(todayKey: "2026-10-01", events: [], tasks: []).isEmpty)
  }

  @Test("Events read all-day first, then by start; a span covers each of its days")
  func eventsOrderAndSpan() {
    let days = LorvexAgendaDay.build(
      todayKey: "2026-10-01",
      events: [
        Self.event("Late", from: "2026-10-02", "15:00", "16:00"),
        Self.event("Holiday", from: "2026-10-02", allDay: true),
        Self.event("Early", from: "2026-10-02", "08:00", "09:00"),
        Self.event("Offsite", from: "2026-10-02", until: "2026-10-03", allDay: true),
        Self.event("Overnight", from: "2026-10-03", until: "2026-10-04", "22:00", "00:00"),
      ],
      tasks: [])
    #expect(days.map(\.key) == ["2026-10-02", "2026-10-03"])
    #expect(days[0].events.map(\.title) == ["Holiday", "Offsite", "Early", "Late"])
    #expect(days[1].events.map(\.title) == ["Offsite", "Overnight"])
  }

  @Test(
    "An event that began the day before leads the timed events; a day a longer event fills reads with the all-day ones")
  func eventsOrderByTheirPlaceOnTheDay() {
    let redEye = Self.event("Red-eye", from: "2026-10-02", until: "2026-10-03", "22:30", "01:30")
    let trip = Self.event("Trip", from: "2026-10-02", until: "2026-10-04", "19:00", "09:00")
    let days = LorvexAgendaDay.build(
      todayKey: "2026-10-01",
      events: [
        Self.event("Breakfast", from: "2026-10-03", "08:00", "09:00"),
        trip,
        redEye,
        Self.event("Holiday", from: "2026-10-03", allDay: true),
      ],
      tasks: [])
    #expect(days.map(\.key) == ["2026-10-02", "2026-10-03", "2026-10-04"])
    #expect(days[0].events.map(\.title) == ["Trip", "Red-eye"], "both start that evening, the trip first")
    #expect(days[1].events.map(\.title) == ["Holiday", "Trip", "Red-eye", "Breakfast"])
    #expect(days[2].events.map(\.title) == ["Trip"])
  }

  @Test("An event shows its time on each day it takes: its range, its start, until its end, or all day")
  func eventsReadTheirTimeOnEachDay() {
    let range = { (start: Int, end: Int?) in "\(start)-\(end.map { "\($0)" } ?? "")" }
    let redEye = Self.event("Red-eye", from: "2026-10-02", until: "2026-10-03", "22:30", "01:30")
    #expect(redEye.listTimeLabel(on: "2026-10-02", range: range) == lorvexClockTimeLabel("22:30"))
    let until = redEye.listTimeLabel(on: "2026-10-03", range: range)
    #expect(until?.contains(lorvexClockTimeLabel("01:30")) == true, "the day after reads when it ends")
    #expect(until?.contains(lorvexClockTimeLabel("22:30")) == false)

    let trip = Self.event("Trip", from: "2026-10-02", until: "2026-10-04", "19:00", "09:00")
    #expect(trip.listTimeLabel(on: "2026-10-03", range: range) == nil, "a day the trip fills reads as all day")

    #expect(
      Self.event("Breakfast", from: "2026-10-03", "08:00", "09:00").listTimeLabel(on: "2026-10-03", range: range)
        == "480-540")
    #expect(
      Self.event("Late", from: "2026-10-03", until: "2026-10-04", "21:00", "00:00").listTimeLabel(
        on: "2026-10-03", range: range)
        == "1260-1440", "an end at midnight is the end of the day")
    #expect(
      Self.event("Holiday", from: "2026-10-03", allDay: true).listTimeLabel(on: "2026-10-03", range: range) == nil)
  }

  @Test("Timed tasks come first by start, finished tasks are left out")
  func tasksOrderAndStatus() {
    let days = LorvexAgendaDay.build(
      todayKey: "2026-10-01",
      events: [],
      tasks: [
        Self.task("Untimed", on: "2026-10-02"),
        Self.task("Afternoon", on: "2026-10-02", time: 840..<870),
        Self.task("Morning", on: "2026-10-02", time: 540..<570),
        Self.task("Finished", on: "2026-10-02", status: .completed),
      ])
    #expect(days.first?.tasks.map(\.title) == ["Morning", "Afternoon", "Untimed"])
  }

  @Test("Tomorrow interleaves work and meetings like Today and keeps untimed tasks in list order")
  func reviewReadingOrder() throws {
    let key = "2026-10-02"
    let days = LorvexAgendaDay.build(
      todayKey: "2026-10-01",
      events: [
        Self.event("Evening", from: key, "19:00", "20:00"),
        Self.event("Breakfast", from: key, "08:00", "09:00"),
        Self.event("Holiday", from: key, allDay: true),
        Self.event("Overnight", from: "2026-10-01", until: key, "23:30", "02:00"),
      ],
      tasks: [
        Self.task("Untimed B", on: key), Self.task("After lunch", on: key, time: 780..<810),
        Self.task("Early work", on: key, time: 360..<390), Self.task("Untimed A", on: key),
        Self.task("Breakfast", on: key, time: 480..<510),
      ])
    let day = try #require(days.first)
    #expect(
      day.reviewItems.map(\.id) == [
        "event:Holiday", "event:Overnight", "task:Early work", "event:Breakfast", "task:Breakfast",
        "task:After lunch", "event:Evening", "task:Untimed B", "task:Untimed A",
      ])
  }

  @Test("Tomorrow is named; later days are spelled out")
  func dayTitles() {
    #expect(MenuBarCopy.dayTitle("2026-10-02", todayKey: "2026-10-01") == "Tomorrow")
    #expect(MenuBarCopy.dayTitle("2026-10-03", todayKey: "2026-10-01") != "Tomorrow")
  }

  @Test("The day after today loads as one day, empty when nothing is on it")
  func loadsTheDayAfter() async throws {
    let service = try SwiftLorvexCoreService.inMemory()
    let free = try await LorvexAgendaDay.loadDay(after: "2026-04-05", from: service)
    #expect(free == LorvexAgendaDay(key: "2026-04-06", events: [], tasks: []))

    let created = try await service.createTask(title: "Call the venue", notes: "")
    _ = try await service.updateTask(
      id: created.id, title: created.title, notes: "", priority: created.priority,
      estimatedMinutes: nil, dueDate: nil,
      plannedDate: LorvexDateFormatters.ymdUTC.date(from: "2026-04-06"), availableFrom: nil,
      tags: [], dependsOn: [])
    let day = try await LorvexAgendaDay.loadDay(after: "2026-04-05", from: service)
    #expect(day.key == "2026-04-06")
    #expect(day.tasks.map(\.title) == ["Call the venue"])
  }
}
