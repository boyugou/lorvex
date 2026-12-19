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
    _ = try await core.createCalendarEvent(
      title: title, startDate: first, endDate: second,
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

@MainActor
@Test("Changing an event while writing a review preserves the note and refreshes the day's agenda")
func reviewNoteSurvivesCalendarEdit() async throws {
  let core = try makeInMemoryCore()
  let today = try #require(try await core.loadToday().logicalDay)
  let yesterday = try #require(LorvexDateFormatters.ymdUTCAddingDays(today, days: -1))
  let store = MobileStore(core: core, todayString: { today })
  _ = try await core.createCalendarEvent(
    title: "Planning", startDate: today, endDate: today,
    startTime: "09:00", endTime: "09:30", allDay: false, location: nil, notes: nil)
  await store.selectReviewDay(today)
  let note = "The planning meeting clarified the next step."
  store.dailyReviewDraft.summary = note
  let day = try #require(await store.loadReviewDayCalendar(date: today))
  let event = try #require(day.displayed.events.first)
  store.prepareCalendarDraft(for: event)
  store.calendarDraft.title = "Team planning"
  let revision = store.reviewReadRevision
  #expect(await store.updateCalendarEvent(event))
  #expect(store.reviewReadRevision != revision)
  #expect(store.dailyReviewDraft.summary == note)
  let updated = try #require(await store.loadReviewDayCalendar(date: today))
  #expect(updated.displayed.events.map(\.title) == ["Team planning"])
  await store.selectReviewDay(yesterday, forEditing: true)
  #expect(store.selectedReviewDate == yesterday)
  #expect(store.dailyReviewDraft.summary.isEmpty)
  #expect(try await core.loadDailyReview(date: today)?.summary == note)
  await store.returnReviewToToday()
  #expect(store.dailyReviewDraft.summary == note)
}
