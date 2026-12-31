import Foundation
import LorvexCore
import SwiftUI
import Testing

@testable import LorvexMobile

@Test
func calendarDayCountAdaptsToActualAvailableWidth() {
  #expect(MobileCalendarDayView.adaptiveDayCount(for: 600, isRegularWidth: true) == 1)
  #expect(MobileCalendarDayView.adaptiveDayCount(for: 900, isRegularWidth: true) == 2)
  #expect(MobileCalendarDayView.adaptiveDayCount(for: 1_100, isRegularWidth: true) == 3)
  #expect(MobileCalendarDayView.adaptiveDayCount(for: 1_100, isRegularWidth: false) == 1)

  #expect(!MobileCalendarDayView.usesAgendaPanel(for: 820, isRegularWidth: true))
  #expect(MobileCalendarDayView.usesAgendaPanel(for: 900, isRegularWidth: true))
  #expect(!MobileCalendarDayView.usesAgendaPanel(for: 1_100, isRegularWidth: false))
}

@MainActor
@Test
func multiDayHeaderIncludesTheMonthAboveTheLastColumn() throws {
  var calendar = Calendar(identifier: .gregorian)
  calendar.timeZone = try #require(TimeZone(identifier: "Pacific/Auckland"))
  let first = try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 30)))
  let english = Locale(identifier: "en_US")
  let within = MobileCalendarDayView.visibleMonths(starting: first, dayCount: 2, calendar: calendar, locale: english)
  #expect(within.title == "December 2026")
  #expect(within.compact == "Dec 2026")
  let across = MobileCalendarDayView.visibleMonths(starting: first, dayCount: 3, calendar: calendar, locale: english)
  for text in [across.title, across.compact] {
    #expect(text.contains("Dec") && text.contains("Jan"))
    #expect(text.contains("2026") && text.contains("2027"))
  }
  let last = try #require(calendar.date(byAdding: .day, value: 1, to: first))
  let chinese = MobileCalendarDayView.visibleMonths(
    starting: last, dayCount: 2, calendar: calendar, locale: Locale(identifier: "zh_Hans_CN"))
  for text in [chinese.title, chinese.compact] {
    #expect(text.contains("12月") && text.contains("1月"))
    #expect(text.contains("2026") && text.contains("2027"))
  }
}

/// A phone on its side (a compact height) shows three days in Day mode, in a
/// compact width (iPhone Pro) and a regular one (iPhone Pro Max) alike, and
/// never stands the agenda beside a grid only a few hours tall.
@Test
func calendarDayModeShowsThreeDaysOnAPhoneOnItsSide() {
  #expect(
    MobileCalendarDayView.adaptiveDayCount(for: 750, isRegularWidth: false, isCompactHeight: true)
      == 3)
  #expect(
    MobileCalendarDayView.adaptiveDayCount(for: 830, isRegularWidth: true, isCompactHeight: true)
      == 3)
  #expect(
    !MobileCalendarDayView.usesAgendaPanel(for: 900, isRegularWidth: true, isCompactHeight: true))
}

/// The calendar opens in Day mode until the user switches, then in the mode
/// last switched to. Showing a mode directly (as the DEBUG route does) is not
/// remembered, and a stored value no mode names reads as Day.
@MainActor
@Test
func mobileCalendarOpensInTheModeLastSwitchedTo() async throws {
  let suiteName = "MobileCalendarModeTests.\(UUID().uuidString)"
  let defaults = try #require(UserDefaults(suiteName: suiteName))
  defer { defaults.removePersistentDomain(forName: suiteName) }
  let core = try await makeSeededInMemoryCore()

  let store = MobileStore(core: core, defaults: defaults)
  #expect(store.calendarPresentationMode == .grid)
  #expect(MobileCalendarPresentationMode.allCases == [.grid, .week, .month])

  #expect(store.calendarPendingDay(in: .current) == nil)
  store.switchCalendarPresentationMode(to: .month, onDayKey: "2026-10-05")
  #expect(store.calendarPresentationMode == .month)
  #expect(store.calendarPendingDayKey == "2026-10-05")
  var tokyo = Calendar(identifier: .gregorian)
  tokyo.timeZone = try #require(TimeZone(identifier: "Asia/Tokyo"))
  #expect(
    store.calendarPendingDay(in: tokyo)
      == tokyo.date(from: DateComponents(year: 2026, month: 10, day: 5)))
  #expect(MobileStore(core: core, defaults: defaults).calendarPresentationMode == .month)

  store.switchCalendarPresentationMode(to: .month, onDayKey: "2026-10-09")
  #expect(store.calendarPendingDayKey == "2026-10-05")

  store.calendarPresentationMode = .week
  #expect(MobileStore(core: core, defaults: defaults).calendarPresentationMode == .month)

  defaults.set("year", forKey: MobileCalendarPresentationMode.defaultsKey)
  #expect(MobileStore(core: core, defaults: defaults).calendarPresentationMode == .grid)
}

@Test("A calendar search lists upcoming days first, then past days, newest first")
func calendarSearchListsUpcomingDaysThenPastDays() throws {
  var calendar = Calendar(identifier: .gregorian)
  calendar.timeZone = try #require(TimeZone(identifier: "America/Los_Angeles"))
  let events = [
    makeAgendaEvent(id: "old", title: "Old", startDate: "2026-05-10", startTime: "09:00"),
    makeAgendaEvent(id: "last-week", title: "Last week", startDate: "2026-05-20", startTime: "09:00"),
    makeAgendaEvent(id: "later", title: "Later", startDate: "2026-06-02", startTime: "09:00"),
    makeAgendaEvent(id: "today", title: "Today", startDate: "2026-05-25", startTime: "09:00"),
    makeAgendaEvent(id: "today-late", title: "Today late", startDate: "2026-05-25", startTime: "15:00"),
  ]

  let days = MobileCalendarAgendaDay.searchResults(events, todayKey: "2026-05-25", calendar: calendar)

  #expect(days.map(\.key) == ["2026-05-25", "2026-06-02", "2026-05-20", "2026-05-10"])
  #expect(days.map { $0.events.map(\.id) } == [["today", "today-late"], ["later"], ["last-week"], ["old"]])
  #expect(days.allSatisfy { $0.tasks.isEmpty })
  #expect(days[0].date == calendar.date(from: DateComponents(year: 2026, month: 5, day: 25)))
}

@Test("A calendar search orders a day's events like the agenda: all-day, then by time, then title")
func calendarSearchOrdersEachDayLikeTheAgenda() throws {
  let events = [
    makeAgendaEvent(id: "nine-b", title: "B sync", startDate: "2026-05-26", startTime: "09:00"),
    makeAgendaEvent(id: "eight", title: "Breakfast", startDate: "2026-05-26", startTime: "08:00"),
    makeAgendaEvent(id: "allday", title: "Holiday", startDate: "2026-05-26"),
    makeAgendaEvent(id: "nine-a", title: "A sync", startDate: "2026-05-26", startTime: "09:00"),
  ]

  let days = MobileCalendarAgendaDay.searchResults(
    events, todayKey: "2026-05-25", calendar: Calendar(identifier: .gregorian))

  #expect(days.count == 1)
  #expect(days[0].events.map(\.id) == ["allday", "eight", "nine-a", "nine-b"])
}

@Test("A calendar search with nothing found lists no days")
func calendarSearchWithNoEventsListsNoDays() {
  #expect(
    MobileCalendarAgendaDay.searchResults(
      [], todayKey: "2026-05-25", calendar: Calendar(identifier: .gregorian)
    ).isEmpty)
}

@MainActor
@Test("The calendar search reads every date, not only the loaded window")
func calendarSearchFindsEventsOutsideTheLoadedWindow() async throws {
  let core = try await makeSeededInMemoryCore()
  _ = try await core.createCalendarEvent(
    title: "Zeppelin inspection", startDate: "2027-03-02", endDate: nil, startTime: "10:00",
    endTime: "11:00", allDay: false, location: "Hangar 4", notes: nil)
  _ = try await core.createCalendarEvent(
    title: "Zeppelin retrospective", startDate: "2026-01-12", endDate: nil, startTime: nil,
    endTime: nil, allDay: true, location: nil, notes: nil)
  let store = MobileStore(core: core, todayString: { "2026-05-25" })
  #expect(store.calendarTimeline == nil)
  let calendar = Calendar(identifier: .gregorian)

  let days = try await store.searchCalendarAgenda(matching: "  zeppelin ", calendar: calendar)

  #expect(days.map(\.key) == ["2027-03-02", "2026-01-12"])
  #expect(days.flatMap(\.events).map(\.title) == ["Zeppelin inspection", "Zeppelin retrospective"])
  #expect(try await store.searchCalendarAgenda(matching: "hangar", calendar: calendar).count == 1)
  #expect(try await store.searchCalendarAgenda(matching: "   ", calendar: calendar).isEmpty)
  #expect(try await store.searchCalendarAgenda(matching: "quokka", calendar: calendar).isEmpty)
}

@MainActor
@Test("Grouped calendar agenda uses the canonical planned-first task day")
func mobileCalendarAgendaUsesPlannedFirstTaskDays() async throws {
  let store = MobileStore(
    core: try await makeSeededInMemoryCore(),
    todayString: { "2026-05-25" })
  let view = MobileCalendarDayView(store: store, weekMode: true)
  let visibleDayKeys = view.agendaDays(dayCount: 3, from: view.visibleDate).map {
    MobileCalendarDayView.keyFormatter.string(from: $0.date)
  }
  #expect(visibleDayKeys.count == 3)
  store.calendarScheduledTasks = [
    makeAgendaTask(
      id: "due-only",
      dueDate: LorvexDateFormatters.ymdUTC.date(from: visibleDayKeys[0])),
    makeAgendaTask(
      id: "planned-only",
      plannedDate: LorvexDateFormatters.ymdUTC.date(from: visibleDayKeys[1])),
    makeAgendaTask(
      id: "planned-wins",
      dueDate: LorvexDateFormatters.ymdUTC.date(from: visibleDayKeys[0]),
      plannedDate: LorvexDateFormatters.ymdUTC.date(from: visibleDayKeys[2])),
  ]

  let days = view.agendaDays(dayCount: 3, from: view.visibleDate)

  #expect(days[0].tasks.map(\.id) == ["due-only"])
  #expect(days[1].tasks.map(\.id) == ["planned-only"])
  #expect(days[2].tasks.map(\.id) == ["planned-wins"])
}

@Test
func weekModeCreateDateUsesTodayOnlyForTheCurrentWeek() throws {
  var calendar = Calendar(identifier: .gregorian)
  calendar.timeZone = try #require(TimeZone(secondsFromGMT: 0))
  calendar.firstWeekday = 2
  let today = try #require(calendar.date(from: DateComponents(year: 2026, month: 5, day: 27)))
  let currentWeekStart = try #require(
    calendar.date(from: DateComponents(year: 2026, month: 5, day: 25)))
  let futureWeekStart = try #require(
    calendar.date(from: DateComponents(year: 2026, month: 6, day: 1)))

  #expect(
    calendar.isDate(
      MobileCalendarDayView.defaultCreateDate(
        weekMode: true,
        visibleDate: currentWeekStart,
        today: today,
        calendar: calendar),
      inSameDayAs: today))
  #expect(
    calendar.isDate(
      MobileCalendarDayView.defaultCreateDate(
        weekMode: true,
        visibleDate: futureWeekStart,
        today: today,
        calendar: calendar),
      inSameDayAs: futureWeekStart))
  #expect(
    calendar.isDate(
      MobileCalendarDayView.defaultCreateDate(
        weekMode: false,
        visibleDate: futureWeekStart,
        today: today,
        calendar: calendar),
      inSameDayAs: futureWeekStart))
}

private func makeAgendaEvent(
  id: String,
  title: String,
  startDate: String,
  endDate: String? = nil,
  startTime: String? = nil
) -> CalendarTimelineEvent {
  CalendarTimelineEvent(
    id: id,
    title: title,
    source: "test",
    editable: true,
    startDate: startDate,
    startTime: startTime,
    endDate: endDate,
    endTime: nil,
    allDay: startTime == nil,
    location: nil,
    color: nil,
    eventType: "event",
    timezone: nil,
    isRecurring: false
  )
}

private func makeAgendaTask(
  id: String,
  dueDate: Date? = nil,
  plannedDate: Date? = nil
) -> LorvexTask {
  LorvexTask(
    id: id,
    title: id,
    notes: "",
    priority: .p3,
    status: .open,
    dueDate: dueDate,
    plannedDate: plannedDate,
    estimatedMinutes: nil,
    tags: []
  )
}

/// A multi-day event must appear on every day its span covers — including the
/// middle days — so the iPad agenda panel never disagrees with the timeline
/// grid about which day an event belongs to.
@Test
func agendaIncludesMultiDayEventOnEveryCoveredDay() {
  let trip = makeAgendaEvent(
    id: "trip", title: "Conference", startDate: "2026-05-25", endDate: "2026-05-27")

  for key in ["2026-05-25", "2026-05-26", "2026-05-27"] {
    let events = MobileCalendarAgendaDay.agendaEvents(from: [trip], on: key)
    #expect(events.map(\.id) == ["trip"], "expected the multi-day event on \(key)")
  }
}

/// Days outside the span (and single-day events on other days) stay excluded.
@Test
func agendaExcludesDaysOutsideTheSpan() {
  let trip = makeAgendaEvent(
    id: "trip", title: "Conference", startDate: "2026-05-25", endDate: "2026-05-27")
  let single = makeAgendaEvent(
    id: "single", title: "Dentist", startDate: "2026-05-26", startTime: "09:00")

  #expect(MobileCalendarAgendaDay.agendaEvents(from: [trip, single], on: "2026-05-24").isEmpty)
  #expect(MobileCalendarAgendaDay.agendaEvents(from: [trip, single], on: "2026-05-28").isEmpty)
  #expect(MobileCalendarAgendaDay.agendaEvents(from: [single], on: "2026-05-25").isEmpty)
  #expect(MobileCalendarAgendaDay.agendaEvents(from: [single], on: "2026-05-27").isEmpty)
}

/// A nil `endDate` is treated as a single-day event on its `startDate`.
@Test
func agendaTreatsMissingEndDateAsSingleDay() {
  let event = makeAgendaEvent(
    id: "e", title: "Standup", startDate: "2026-05-26", startTime: "10:00")

  #expect(MobileCalendarAgendaDay.agendaEvents(from: [event], on: "2026-05-26").map(\.id) == ["e"])
  #expect(MobileCalendarAgendaDay.agendaEvents(from: [event], on: "2026-05-27").isEmpty)
}

/// Ordering is start-time ascending, with untimed (all-day / spanning) events
/// before timed ones, then title for ties.
@Test
func agendaOrdersTimedAfterUntimedThenByStartTimeAndTitle() {
  let allDay = makeAgendaEvent(id: "allday", title: "Holiday", startDate: "2026-05-26")
  let nine = makeAgendaEvent(id: "nine", title: "Sync", startDate: "2026-05-26", startTime: "09:00")
  let nineToo = makeAgendaEvent(
    id: "nine2", title: "Alpha", startDate: "2026-05-26", startTime: "09:00")
  let eight = makeAgendaEvent(
    id: "eight", title: "Breakfast", startDate: "2026-05-26", startTime: "08:00")

  let ordered = MobileCalendarAgendaDay.agendaEvents(
    from: [nine, allDay, nineToo, eight], on: "2026-05-26")
  // Untimed first, then 08:00, then the two 09:00 events tie-broken by title
  // ("Alpha" < "Sync").
  #expect(ordered.map(\.id) == ["allday", "eight", "nine2", "nine"])
}

@MainActor
@Test func pastCalendarSearchFindsActualEarlierOccurrences() async throws {
  let core = try await makeSeededInMemoryCore()
  let series = try await core.createCalendarEvent(
    title: "Daily review", startDate: "2026-05-20", endDate: nil,
    startTime: "10:00", endTime: "11:00", allDay: false,
    location: nil, notes: "Read the notes", recurrence: TaskRecurrenceRule(freq: .daily),
    timezone: "UTC", url: nil, color: nil, eventType: nil, personName: nil, attendees: nil)
  let store = MobileStore(core: core, todayString: { "2026-05-25" })

  let days = try await store.searchCalendarAgenda(
    matching: "daily notes", calendar: Calendar(identifier: .gregorian),
    pastWindow: CalendarTimelineWindow(from: "2026-05-22", to: "2026-05-24"))

  #expect(days.map(\.key) == ["2026-05-24", "2026-05-23", "2026-05-22"])
  #expect(days.flatMap(\.events).allSatisfy { $0.eventID == series.id && $0.occurrenceDate == $0.startDate })
}

@MainActor
@Test("A failed event lookup must reach the retry state instead of an empty mobile agenda")
func mobileCalendarSearchDoesNotHideReadFailure() async throws {
  let core = StubCoreService(preview: try await makeSeededInMemoryCore())
  core.searchCalendarEventsError = .unsupportedOperation("Injected event search failure.")
  let store = MobileStore(core: core, todayString: { "2026-05-25" })
  await #expect(throws: LorvexCoreError.self) {
    try await store.searchCalendarAgenda(matching: "meeting", calendar: .current)
  }
}

@MainActor @Test
func mobileCalendarAgendaClockKeepsOnlyTheSelectedDaysPlan() throws {
  let key = "2026-11-01"
  var task = makeAgendaTask(id: "Outline", plannedDate: LorvexDateFormatters.ymdUTC.date(from: key))
  #expect(MobileAgendaClock(task: task, day: key) == nil)
  task.plannedTime = 555..<610
  let clock = try #require(MobileAgendaClock(task: task, day: key))
  #expect(clock.start == 555 && clock.end == 610)
  #expect(MobileAgendaClock(task: task, day: "2026-11-02") == nil)
  task.status = .completed
  #expect(MobileAgendaClock(task: task, day: key) == nil)
}

@MainActor @Test
func mobileCalendarAgendaClockPreservesDayAndOffsetWording() throws {
  let key = "2026-11-01"
  let day = makeAgendaEvent(id: "day", title: "Away", startDate: key)
  #expect(MobileAgendaClock(event: day, day: key) == nil)
  var event = makeAgendaEvent(id: "trip", title: "Travel", startDate: key, startTime: "01:30")
  let startOnly = try #require(MobileAgendaClock(event: event, day: key))
  #expect(startOnly.start == 90 && startOnly.end == nil)
  event.endDate = "2026-11-02"
  event.endTime = "00:00"
  #expect(MobileAgendaClock(event: event, day: key)?.end == 1440)
  event.endTime = "01:30"
  #expect(MobileAgendaClock(event: event, day: key) == nil)
  #expect(MobileAgendaClock(event: event, day: "2026-11-02") == nil)

  // Two occurrences of 1:30 on the same day. The offsets distinguish them.
  event.endDate = key
  let first = try #require(ISO8601DateFormatter().date(from: "2026-11-01T08:30:00Z"))
  event.projection = CalendarEventProjection(
    timezone: "America/Los_Angeles", start: first, end: first.addingTimeInterval(3600))
  #expect(MobileAgendaClock(event: event, day: key) == nil)
}
