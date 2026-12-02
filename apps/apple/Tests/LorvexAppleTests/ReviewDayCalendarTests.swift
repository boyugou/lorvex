import LorvexCore
import Testing

@testable import LorvexMobile

@MainActor
@Test("The phone journal shows events on the days they occupy, including a meeting that crosses midnight")
func reviewCalendarUsesTheSelectedDay() async throws {
  let core = try SwiftLorvexCoreService.inMemory()
  let store = MobileStore(core: core)
  let first = "2026-11-18"
  let second = "2026-11-19"
  for (title, start, end) in [("Ends at midnight", "20:00", "00:00"), ("Overnight", "23:00", "01:30")] {
    _ = try await core.createCalendarEvent(title: title, startDate: first, endDate: second,
      startTime: start, endTime: end, allDay: false, location: nil, notes: nil)
  }
  let firstDay = try #require(await store.loadReviewDayCalendar(date: first))
  #expect(firstDay.displayed.events.map(\.title) == ["Ends at midnight", "Overnight"])
  let nextDay = try #require(await store.loadReviewDayCalendar(date: second))
  #expect(nextDay.displayed.from == second)
  #expect(nextDay.displayed.events.map(\.title) == ["Overnight"])
  let quietDay = try #require(await store.loadReviewDayCalendar(date: "2026-11-20"))
  #expect(quietDay.displayed.events.isEmpty)
}
