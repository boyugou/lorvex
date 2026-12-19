import Foundation
import LorvexCore
import Testing

@testable import LorvexMobile

@Suite("Week overlap groups")
struct MobileCalendarWeekOverlapTests {
  private let key = "2026-12-12"

  private func event(
    _ title: String, _ start: String, _ end: String?, editable: Bool = true
  ) -> CalendarTimelineEvent {
    CalendarTimelineEvent(
      id: title, title: title, source: editable ? "canonical" : "provider", editable: editable,
      startDate: key, startTime: start, endDate: nil, endTime: end, allDay: false,
      location: nil, color: nil, eventType: "event", timezone: nil, isRecurring: false)
  }

  private func task(_ minutes: Range<Int>, done: Bool = false) -> LorvexTask {
    LorvexTask(
      id: "report", title: "Report", notes: "", priority: .p2, status: done ? .completed : .open,
      dueDate: nil, plannedDate: LorvexDateFormatters.ymdUTC.date(from: key),
      plannedTime: minutes, estimatedMinutes: nil, tags: [])
  }

  private func day(_ events: [CalendarTimelineEvent], tasks: [LorvexTask] = []) throws -> CalendarGridDay {
    let start = try #require(LorvexDateFormatters.ymdUTC.date(from: key))
    return try #require(
      CalendarGridModel.buildDays(
        rangeStart: start, dayCount: 1, calendar: LorvexDateFormatters.gregorianCalendar(timeZone: .gmt),
        events: events, tasks: tasks, dayKeyFor: { _ in key }
      ).first)
  }

  @Test("The long event keeps a short nested meeting and a later task together")
  func mixed() throws {
    let events = [
      event("Call", "10:15", "10:30", editable: false), event("Workshop", "10:00", "11:30"),
      event("Lunch", "12:00", "13:00"),
    ]
    let grid = try day(events, tasks: [task(660..<720)])
    let layout = MobileCalendarWeekLayout(day: grid, dayCount: 7, width: 48, canOpen: true)
    #expect(layout.events.map(\.event.title) == ["Lunch"])
    #expect(layout.tasks.isEmpty)
    let group = try #require(layout.overlaps.first)
    #expect(group.entries.map(\.title) == ["Workshop", "Call", "Report"])
    #expect(group.start == 600 && group.end == 720)
    guard case .event(let call) = group.entries[1] else { Issue.record("Missing call"); return }
    #expect(!call.event.editable)
    let completed = try day([], tasks: [task(660..<720, done: true)])
    guard case .task(let done) = group.current(in: completed).first else {
      Issue.record("Missing completed item")
      return
    }
    #expect(done.isDone)
    let moved = try day([], tasks: [task(720..<780)])
    #expect(group.current(in: moved).isEmpty)
  }

  @Test("Touching clusters and adjacent singles stay distinct even at the minimum drawing height")
  func boundaries() throws {
    let grid = try day([
      event("One", "10:00", "10:25"), event("Two", "10:20", "10:40"),
      event("Three", "10:35", "10:45"), event("Four", "10:45", "10:50"),
      event("Five", "10:46", "10:48"), event("Six", "10:50", "11:20"),
      event("Seven", "11:20", "12:30"),
    ])
    let layout = MobileCalendarWeekLayout(day: grid, dayCount: 7, width: 39, canOpen: true)
    #expect(layout.overlaps.map { $0.entries.map(\.title) } == [["One", "Two", "Three"], ["Four", "Five"]])
    #expect(layout.overlaps.map(\.drawnEnd) == [645, 650])
    #expect(layout.events.map(\.event.title) == ["Six", "Seven"])
    let short = try #require(layout.overlaps.last)
    #expect(short.hitPadding(hourHeight: 60) == (0, 0))
  }

  @Test("A short conflict uses free space for touch without enlarging the painted time")
  func shortTargets() throws {
    let grid = try day([
      event("One", "10:00", "10:10"), event("Two", "10:05", "10:08"),
      event("Three", "10:24", "10:35"), event("Four", "10:25", "10:30"),
    ])
    let groups = MobileCalendarWeekOverlap.groups(in: grid)
    let first = try #require(groups.first)
    let second = try #require(groups.last)
    #expect(first.drawnEnd == 620 && second.start == 624)
    #expect(first.hitPadding(hourHeight: 60) == (22, 2))
    #expect(second.hitPadding(hourHeight: 60) == (2, 22))
  }

  @Test("Never hide a lane in Day, wide weeks or grids without a way to open the list")
  func regular() throws {
    let grid = try day([event("Interview", "10:45", "11:45")], tasks: [task(660..<720)])
    for (count, width, open) in [(1, 42, true), (3, 42, true), (7, 64, true), (7, 40, false)] {
      let layout = MobileCalendarWeekLayout(day: grid, dayCount: count, width: CGFloat(width), canOpen: open)
      #expect(layout.overlaps.isEmpty)
      #expect(layout.events == grid.timedBlocks)
      #expect(layout.tasks == grid.taskBlocks)
    }
  }
}
