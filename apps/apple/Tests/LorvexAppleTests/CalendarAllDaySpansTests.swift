import Foundation
import LorvexCore
import Testing

@testable import LorvexApple

@Suite("Shared all-day calendar spans")
struct CalendarAllDaySpansTests {
  @Test("A span continues across the visible days, and overlapping spans get another row")
  func laysOutVisiblePortions() throws {
    let days = try buildDays([
      event("offsite", from: "2026-12-04", through: "2026-12-08"),
      event("workshop", from: "2026-12-07", through: "2026-12-10"),
      event("retreat", from: "2026-12-11", through: "2026-12-14"),
      event("holiday", from: "2026-12-09", through: nil),
    ])
    let rows = CalendarAllDaySpans.rows(in: days)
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
    #expect(CalendarAllDaySpans.rows(in: days).isEmpty)
  }

  @Test("The visible week retains the full dates and a single accessibility stop")
  func crossWeek() throws {
    let days = try buildDays([
      event("summit", from: "2026-12-04", through: "2026-12-15"),
      event("birthday", from: "2026-12-08", through: nil),
    ])
    let plan = CalendarAllDayStripPlan(days: days, cap: 3)
    let band = try #require(plan.layout.bands.first)
    #expect(plan.layout.bands.count == 1)
    #expect(band.span.columns == 0..<7)
    #expect(plan.columns.filter(\.hasStops).map(\.id) == ["2026-12-08"])
    let endpoints = try ["2026-12-04", "2026-12-15"].map { try #require(LorvexDateFormatters.ymdUTC.date(from: $0)) }
    #expect(
      band.rangeLabel(timeZone: .gmt)
        == LorvexDateFormatters.range(
          from: endpoints[0], to: endpoints[1], template: "yMMMd", timeZone: .gmt))
    let single = CalendarAllDayStripPlan(days: [days[0]], cap: 3)
    #expect(single.layout.bands.isEmpty)
    #expect(single.columns.first?.cells == [.event(0)])
  }

  @Test("Changing the row cap preserves every event and task exactly once per date")
  func conservationAcrossResize() throws {
    let events = [
      event("conference", from: "2026-12-04", through: "2026-12-08"),
      event("workshop", from: "2026-12-07", through: "2026-12-10"),
      event("retreat", from: "2026-12-11", through: "2026-12-14"),
      event("holiday", from: "2026-12-07", through: nil),
      event("setup", from: "2026-12-07", through: "2026-12-09", allDay: false),
    ]
    let days = try buildDays(events).enumerated().map { index, day in
      CalendarGridDay(
        date: day.date, dayKey: day.dayKey, timedBlocks: [],
        allDayEvents: day.allDayEvents,
        scheduledTasks: (0..<index).map { task in
          LorvexTask(
            id: "\(index)-\(task)", title: "Draft", notes: "", priority: .p2, status: .open,
            dueDate: nil, plannedDate: day.date, plannedTime: nil, estimatedMinutes: nil, tags: [])
        })
    }
    for cap in 2...9 {
      let plan = CalendarAllDayStripPlan(days: days, cap: cap)
      #expect(plan.columns.count == days.count)
      #expect(plan.rows == plan.columns.map(\.cells.count).max())
      #expect(plan.rows <= cap)
      for (index, column) in plan.columns.enumerated() {
        let day = days[index]
        let here = plan.layout.bands.filter { $0.span.columns.contains(index) }
        #expect(here.allSatisfy { $0.span.event.allDay && column.cells[$0.row] == .space })
        #expect(Set(here.map(\.row)).count == here.count)
        let hiddenCount = column.hiddenEvents.count + column.hiddenTasks.count
        #expect(hiddenCount == (day.allDayItemCount > cap ? day.allDayItemCount - cap + 1 : 0))
        #expect(column.cells.contains(.overflow) == (hiddenCount > 0))
        if hiddenCount > 0 { #expect(column.cells.last == .overflow) }
        var eventIDs = here.map(\.span.event.id) + column.hiddenEvents.map(\.id)
        var taskIDs = column.hiddenTasks.map(\.id)
        for cell in column.cells {
          switch cell {
          case .event(let n): eventIDs.append(day.allDayEvents[n].id)
          case .task(let n): taskIDs.append(day.scheduledTasks[n].id)
          case .overflow, .space: break
          }
        }
        #expect(eventIDs.sorted() == day.allDayEvents.map(\.id).sorted())
        #expect(taskIDs.sorted() == day.scheduledTasks.map(\.id).sorted())
      }
    }
  }

  @Test("Month lanes restart every week and keep the overflow count correct at every height")
  func monthWeeks() throws {
    let parser = LorvexDateFormatters.ymdUTC
    let start = try #require(parser.date(from: "2026-12-01"))
    var calendar = LorvexDateFormatters.gregorianCalendar(timeZone: .gmt)
    calendar.firstWeekday = 1
    let days = CalendarMonthGridModel.buildDays(
      monthAnchor: start, calendar: calendar,
      events: [
        event("offsite", from: "2026-12-04", through: "2026-12-15"),
        event("summit", from: "2026-12-07", through: "2026-12-10"),
        event("birthday", from: "2026-12-08", through: nil),
        event("workshop", from: "2026-12-07", through: "2026-12-09", allDay: false),
      ], tasks: [], dayKeyFor: { parser.string(from: $0) })
    for cap in 1...6 {
      var portions: [Range<Int>] = []
      for start in stride(from: 0, to: days.count, by: 7) {
        let week = Array(days[start..<(start + 7)])
        let plan = CalendarMonthWeekPlan(week: week, cap: cap)
        for band in plan.layout.bands {
          #expect(band.span.event.allDay)
          if band.span.event.id == "offsite" { portions.append(band.span.columns) }
        }
        for (index, cell) in plan.cells.enumerated() {
          let bands = plan.layout.bands.filter { $0.span.columns.contains(index) }
          #expect(bands.allSatisfy { cell.entries[$0.row] == nil })
          let ids = bands.map { CalendarMonthGridEntry.event($0.span.event).id } + cell.entries.compactMap { $0?.id }
          let all = week[index].entries.map(\.id)
          #expect(Set(ids).count == ids.count)
          #expect(Set(ids).isSubset(of: Set(all)))
          #expect(ids.count + cell.overflow == all.count)
          #expect(cell.overflow == (all.count > cap ? all.count - cap + 1 : 0))
          #expect(cell.entries.count + (cell.overflow > 0 ? 1 : 0) <= cap)
        }
      }
      if cap > 1 { #expect(portions == [5..<7, 0..<7, 0..<3]) }
    }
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
