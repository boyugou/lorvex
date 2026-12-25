import Foundation
import LorvexCore
import Testing
@testable import LorvexApple

struct CalendarPlanPageTests {
  @Test("Plan Task follows the week across New Year and folds matching shortcuts into dates")
  func week() throws {
    var calendar = Calendar(identifier: .gregorian)
    calendar.firstWeekday = 2
    calendar.timeZone = try #require(TimeZone(identifier: "Asia/Tokyo"))
    let today = try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 31, hour: 15)))
    let period = CalendarVisiblePeriod(mode: .week, anchor: today, calendar: calendar)
    let page = CalendarPlanPage(period: period, calendar: calendar, today: today)
    let days = try #require(page.weeks.first)
    #expect(days.map { calendar.component(.day, from: $0) } == [28, 29, 30, 31, 1, 2, 3])
    #expect(days.compactMap(page.shortcut) == [.today, .tomorrow, .inThreeDays])
    #expect(Set(days.map(page.title)).count == 7)
    #expect(page.title(for: today).contains(TaskPlanDayChoice.today.title))
    let day = CalendarPlanPage(
      period: .init(mode: .day, anchor: today, calendar: calendar), calendar: calendar, today: today)
    #expect(day.weeks == [[calendar.startOfDay(for: today)]])
  }

  @Test("Month offers every cell in grid order including spillover days and a clock change")
  func month() throws {
    var calendar = Calendar(identifier: .gregorian)
    calendar.firstWeekday = 1
    calendar.timeZone = try #require(TimeZone(identifier: "America/Los_Angeles"))
    let today = try #require(calendar.date(from: DateComponents(year: 2027, month: 3, day: 14)))
    let period = CalendarVisiblePeriod(mode: .month, anchor: today, calendar: calendar)
    let page = CalendarPlanPage(period: period, calendar: calendar, today: today)
    let days = page.weeks.flatMap { $0 }
    #expect(page.weeks.map(\.count) == [7, 7, 7, 7, 7])
    #expect(days.first.map { calendar.component(.day, from: $0) } == 28)
    #expect(days.last.map { calendar.component(.day, from: $0) } == 3)
    #expect(Set(days).count == 35)
    #expect(days.allSatisfy { calendar.component(.hour, from: $0) == 0 })
    #expect(days.compactMap(page.shortcut).isEmpty)
  }

  @MainActor
  @Test("Picking a distant date removes the right match and Undo restores it under the same filter")
  func planAndUndo() async throws {
    let core = try makeInMemoryCore()
    let item = try await core.createTask(title: "Reserve a room", notes: "Atlas")
    _ = try await core.createTask(title: item.title, notes: "Other")
    let store = AppStore(
      core: core, taskSearchIndexer: NoopTaskSearchIndexer(),
      widgetSnapshotPublisher: NoopWidgetSnapshotPublisher())
    await store.showCalendarUnplannedTasks(matching: "Atlas")
    let calendar = Calendar.current
    let anchor = try #require(calendar.date(byAdding: .month, value: 3, to: Date()))
    let period = CalendarVisiblePeriod(mode: .week, anchor: anchor, calendar: calendar)
    let page = CalendarPlanPage(period: period, calendar: calendar, today: Date())
    let day = try #require(page.weeks.first?.last)
    let undo = UndoManager()
    undo.groupsByEvent = false
    undo.beginUndoGrouping()
    await store.planTasks(ids: [item.id], on: day, time: .unchanged, undoManager: undo)
    undo.endUndoGrouping()
    let saved = try await core.loadTask(id: item.id)
    #expect(saved.plannedDate == PlannedDayBridge.storageDate(forLocalInstant: day))
    #expect(store.calendarUnplannedTasks?.isEmpty == true)
    undo.undo()
    #expect(
      try await waitForUIState(timeout: .seconds(3)) {
        store.calendarUnplannedTasks?.map(\.id) == [item.id]
      })
  }
}
