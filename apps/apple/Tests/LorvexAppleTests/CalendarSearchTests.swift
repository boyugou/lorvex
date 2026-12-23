import Foundation
import LorvexCore
import Testing

@testable import LorvexApple

private func searchEvent(
  id: String, title: String, startDate: String, startTime: String? = nil
) -> CalendarTimelineEvent {
  CalendarTimelineEvent(
    id: id, title: title, source: "test", editable: true,
    startDate: startDate, startTime: startTime, endDate: startDate, endTime: nil,
    allDay: startTime == nil, location: nil, color: nil, eventType: "event", timezone: nil,
    isRecurring: false)
}

@Test("A search lists days from today on first, earliest first, then past days, most recent first")
func calendarSearchDaysOrderUpcomingBeforePast() {
  let events = [
    searchEvent(id: "a", title: "Past old", startDate: "2026-04-01", startTime: "09:00"),
    searchEvent(id: "b", title: "Later", startDate: "2026-06-30", startTime: "09:00"),
    searchEvent(id: "c", title: "Past recent", startDate: "2026-05-20", startTime: "09:00"),
    searchEvent(id: "d", title: "Today", startDate: "2026-05-25", startTime: "09:00"),
  ]

  let days = CalendarSearchDay.days(for: events, todayKey: "2026-05-25")

  #expect(days.map(\.key) == ["2026-05-25", "2026-06-30", "2026-05-20", "2026-04-01"])
}

@Test("A search day lists all-day events first, then timed events by start, then by title")
func calendarSearchDayOrdersEventsLikeTheAgenda() {
  let events = [
    searchEvent(id: "late", title: "Late call", startDate: "2026-06-01", startTime: "16:00"),
    searchEvent(id: "b", title: "Beta sync", startDate: "2026-06-01", startTime: "09:00"),
    searchEvent(id: "a", title: "Alpha sync", startDate: "2026-06-01", startTime: "09:00"),
    searchEvent(id: "all", title: "Offsite", startDate: "2026-06-01"),
  ]

  let day = CalendarSearchDay.days(for: events, todayKey: "2026-05-25").first

  #expect(day?.events.map(\.id) == ["all", "a", "b", "late"])
}

@Test("A search with no events lists no days")
func calendarSearchDaysForNoEventsAreEmpty() {
  #expect(CalendarSearchDay.days(for: [], todayKey: "2026-05-25").isEmpty)
}

@MainActor
@Test("The Mac calendar search finds events on any date, not only in the loaded window")
func macCalendarSearchFindsEventsOutsideTheLoadedWindow() async throws {
  let core = try await makeSeededInMemoryCore()
  let store = AppStore(core: core)
  let today = store.logicalTodayDateString
  let future = try #require(LorvexDateFormatters.ymdUTCAddingDays(today, days: 400))
  let past = try #require(LorvexDateFormatters.ymdUTCAddingDays(today, days: -400))
  _ = try await core.createCalendarEvent(
    title: "Zeppelin inspection", startDate: future, endDate: nil, startTime: "10:00",
    endTime: "11:00", allDay: false, location: "Hangar 4", notes: nil)
  _ = try await core.createCalendarEvent(
    title: "Zeppelin retrospective", startDate: past, endDate: nil, startTime: nil,
    endTime: nil, allDay: true, location: nil, notes: nil)
  #expect(store.calendarTimeline == nil)

  let days = try await store.searchCalendarDays(matching: "  zeppelin ")

  #expect(days.map(\.key) == [future, past])
  #expect(try await store.searchCalendarDays(matching: "hangar").count == 1)
  #expect(try await store.searchCalendarDays(matching: "   ").isEmpty)
  #expect(try await store.searchCalendarDays(matching: "quokka").isEmpty)
}

@MainActor
@Test("Opening a recurring series from a search result opens its occurrence in the loaded window")
func calendarSearchResultOfASeriesOpensItsOccurrence() async throws {
  let core = try await makeSeededInMemoryCore()
  let store = AppStore(core: core)
  let today = store.logicalTodayDateString
  let series = try await core.createCalendarEvent(
    title: "Zeppelin standup", startDate: today, endDate: nil, startTime: "09:00",
    endTime: "09:15", allDay: false, location: nil, notes: nil,
    recurrence: TaskRecurrenceRule(freq: .daily), timezone: nil, url: nil, color: nil,
    eventType: nil, personName: nil, attendees: nil)
  let row = try #require(
    try await store.searchCalendarDays(matching: "zeppelin").first?.events.first)
  // Search resolves the actual occurrence even before the grid loads it.
  #expect(row.eventID == series.id)
  #expect(row.occurrenceDate == today)

  // The window is not loaded yet, so there is nothing to open.
  store.selectCalendarEvent(row)
  #expect(store.selectedCalendarEvent == nil)
  #expect(store.isCalendarEventSelected(row))

  // The loaded grid keeps the search result on the same occurrence.
  try await store.refreshCalendarTimeline(ingestingEventKit: false)
  let open = try #require(store.selectedCalendarEvent)
  #expect(open.id == row.id)
  #expect(open.eventID == series.id)
  #expect(open.startDate == today)
  #expect(store.selectedCalendarEventID == open.id)
  #expect(store.isCalendarEventSelected(row))

  // With the window already loaded, the selection resolves at once.
  store.clearSelectedCalendarEvent()
  store.selectCalendarEvent(row)
  #expect(store.selectedCalendarEvent?.id == open.id)
}

@MainActor
@Test("Opening a one-off event from a search result keeps its own id")
func calendarSearchResultOfAOneOffEventKeepsItsID() async throws {
  let core = try await makeSeededInMemoryCore()
  let store = AppStore(core: core)
  let today = store.logicalTodayDateString
  _ = try await core.createCalendarEvent(
    title: "Zeppelin inspection", startDate: today, endDate: nil, startTime: "10:00",
    endTime: "11:00", allDay: false, location: nil, notes: nil)
  let row = try #require(
    try await store.searchCalendarDays(matching: "zeppelin").first?.events.first)
  try await store.refreshCalendarTimeline(ingestingEventKit: false)

  store.selectCalendarEvent(row)

  #expect(store.selectedCalendarEvent?.id == row.id)
  #expect(store.isCalendarEventSelected(row))
}

private func series(
  _ rule: TaskRecurrenceRule, from start: String, to end: String? = nil, startTime: String? = "09:00",
  seriesID: String? = nil
) -> CalendarTimelineEvent {
  CalendarTimelineEvent(
    id: "series", seriesID: seriesID, occurrenceDate: start, title: "Standup", source: "canonical",
    editable: true, startDate: start, startTime: startTime, endDate: end ?? start, endTime: "09:15",
    allDay: false, location: nil, color: nil, eventType: "event", timezone: nil, isRecurring: true,
    recurrenceRule: rule.canonicalRecurrenceJSON())
}

@Test("A repeating series moves to its next occurrence from today on, and keeps its own fields")
func seriesMovesToItsNextOccurrence() {
  // 2026-06-01 is a Monday and 2026-06-10 a Wednesday.
  let daily = series(TaskRecurrenceRule(freq: .daily), from: "2026-06-01")
  let moved = daily.movedToNextOccurrence(from: "2026-06-10")
  #expect(moved.startDate == "2026-06-10")
  #expect(moved.endDate == "2026-06-10")
  #expect(moved.occurrenceDate == "2026-06-10")
  #expect(moved.id == daily.id)
  #expect(moved.title == daily.title)
  #expect(moved.startTime == "09:00")

  let weekly = series(TaskRecurrenceRule(freq: .weekly, byDay: ["MO"]), from: "2026-06-01")
  #expect(weekly.movedToNextOccurrence(from: "2026-06-10").startDate == "2026-06-15")
  #expect(weekly.movedToNextOccurrence(from: "2026-06-15").startDate == "2026-06-15")

  // An event that spans days keeps its span.
  let overnight = series(TaskRecurrenceRule(freq: .daily), from: "2026-06-01", to: "2026-06-02")
  let movedOvernight = overnight.movedToNextOccurrence(from: "2026-06-10")
  #expect(movedOvernight.startDate == "2026-06-10")
  #expect(movedOvernight.endDate == "2026-06-11")
}

@Test("A series that has not started, has ended, is one occurrence, or does not repeat stays where it is")
func seriesStaysWhenThereIsNoNextOccurrence() {
  let daily = series(TaskRecurrenceRule(freq: .daily), from: "2026-06-10")
  #expect(daily.movedToNextOccurrence(from: "2026-06-10") == daily)
  #expect(daily.movedToNextOccurrence(from: "2026-06-05") == daily)

  var ended = TaskRecurrenceRule(freq: .daily)
  ended.until = "2026-06-03"
  let past = series(ended, from: "2026-06-01")
  #expect(past.movedToNextOccurrence(from: "2026-06-10") == past)

  let occurrence = series(TaskRecurrenceRule(freq: .daily), from: "2026-06-01", seriesID: "master")
  #expect(occurrence.movedToNextOccurrence(from: "2026-06-10") == occurrence)

  let oneOff = searchEvent(id: "one", title: "Once", startDate: "2026-06-01")
  #expect(oneOff.movedToNextOccurrence(from: "2026-06-10") == oneOff)

  var unreadable = series(TaskRecurrenceRule(freq: .daily), from: "2026-06-01")
  unreadable.recurrenceRule = "not json"
  #expect(unreadable.movedToNextOccurrence(from: "2026-06-10") == unreadable)
}

@Test("A search lists a repeating series on its next occurrence, not on the day it began")
func searchListsASeriesOnItsNextOccurrence() {
  let daily = series(TaskRecurrenceRule(freq: .daily), from: "2026-06-01")
  let earlier = searchEvent(id: "old", title: "Standup retro", startDate: "2026-06-03")
  let days = CalendarSearchDay.days(for: [daily, earlier], todayKey: "2026-06-10")
  #expect(days.map(\.key) == ["2026-06-10", "2026-06-03"])
  #expect(days.first?.events.map(\.id) == ["series"])
}

@MainActor
@Test("Opening a series that began weeks ago from a search result opens its occurrence today")
func calendarSearchResultOfAnOldSeriesOpensTodaysOccurrence() async throws {
  let core = try await makeSeededInMemoryCore()
  let store = AppStore(core: core)
  let today = store.logicalTodayDateString
  let began = try #require(
    LorvexDateFormatters.ymdUTC.date(from: today).map { $0.addingTimeInterval(-10 * 86_400) })
  let start = LorvexDateFormatters.ymdUTC.string(from: began)
  let created = try await core.createCalendarEvent(
    title: "Zeppelin standup", startDate: start, endDate: nil, startTime: "09:00",
    endTime: "09:15", allDay: false, location: nil, notes: nil,
    recurrence: TaskRecurrenceRule(freq: .daily), timezone: nil, url: nil, color: nil,
    eventType: nil, personName: nil, attendees: nil)

  let day = try #require(try await store.searchCalendarDays(matching: "zeppelin").first)
  #expect(day.key == today)
  let row = try #require(day.events.first)
  #expect(row.eventID == created.id)
  #expect(row.occurrenceDate == today)
  #expect(row.startDate == today)

  store.selectCalendarEvent(row)
  try await store.refreshCalendarTimeline(ingestingEventKit: false)
  let open = try #require(store.selectedCalendarEvent)
  #expect(open.eventID == created.id)
  #expect(open.startDate == today)
}

@Test("A series row and its occurrence are the same event only at the same recurrence slot")
func seriesRowAndOccurrenceShareASlot() {
  func recurring(id: String, seriesID: String?, slot: String) -> CalendarTimelineEvent {
    CalendarTimelineEvent(
      id: id, seriesID: seriesID, occurrenceDate: slot, title: "Standup", source: "canonical",
      editable: true, startDate: slot, startTime: "09:00", endDate: slot, endTime: nil,
      allDay: false, location: nil, color: nil, eventType: "event", timezone: nil,
      isRecurring: seriesID == nil)
  }
  let master = recurring(id: "series", seriesID: nil, slot: "2026-06-01")
  let first = recurring(id: "occurrence-1", seriesID: "series", slot: "2026-06-01")
  let second = recurring(id: "occurrence-2", seriesID: "series", slot: "2026-06-02")

  #expect(master.isSameEvent(as: first))
  #expect(first.isSameEvent(as: master))
  #expect(!master.isSameEvent(as: second))
  #expect(first.isSameEvent(as: first))
  #expect(
    !searchEvent(id: "a", title: "One", startDate: "2026-06-01")
      .isSameEvent(as: searchEvent(id: "b", title: "One", startDate: "2026-06-01")))
}

@MainActor
@Test("Find in the Calendar workspace stays there and asks for its event search")
func findInTheCalendarKeepsTheCalendar() async throws {
  let store = AppStore(core: try await makeSeededInMemoryCore())
  store.selection = .calendar

  store.beginSearch()

  #expect(store.selection == .calendar)
  #expect(store.isSearchFocusRequested)
  #expect(store.workspaceSearchPrompt(for: .calendar) != nil)
}

@MainActor
@Test("A calendar search ends when the person leaves the Calendar")
func calendarSearchEndsWithTheWorkspace() async throws {
  let store = AppStore(core: try await makeSeededInMemoryCore())
  store.selection = .calendar
  store.searchText = "dentist"
  #expect(store.hasActiveSearch)

  store.selection = .today

  #expect(store.searchText.isEmpty)
}

private func source(_ path: String) throws -> String {
  let url = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent()
    .deletingLastPathComponent()
    .deletingLastPathComponent()
    .appending(path: path)
  return try String(contentsOf: url, encoding: .utf8)
}

@Test("The Calendar workspace covers the grid with the results and ends the search when a toolbar action moves it")
func calendarWorkspaceSearchOverlaysTheGrid() throws {
  let text = try source("Sources/LorvexApple/Views/CalendarWorkspaceView.swift")

  // The results overlay the grid, so closing the search returns to the period
  // and scroll position the person left.
  let grid = try #require(text.range(of: "switch mode {"))
  let hidden = try #require(text.range(of: ".accessibilityHidden(store.hasActiveSearch)"))
  let results = try #require(text.range(of: "CalendarSearchResultsView("))
  #expect(grid.lowerBound < hidden.lowerBound)
  #expect(hidden.lowerBound < results.lowerBound)
  #expect(text.contains(".overlay {"))

  // The steps, Today button, and mode picker stay in the toolbar beside the
  // field; each ends the search instead of changing a grid nobody can see.
  #expect(text.contains(".onChange(of: anchorDate)"))
  #expect(text.contains(".onChange(of: mode)"))
}

@MainActor
@Test func calendarSearchSkipsAnOccurrenceCancelledForToday() async throws {
  let core = try await makeSeededInMemoryCore()
  let store = AppStore(core: core)
  let today = store.logicalTodayDateString
  let yesterday = try #require(LorvexDateFormatters.ymdUTCAddingDays(today, days: -1))
  let tomorrow = try #require(LorvexDateFormatters.ymdUTCAddingDays(today, days: 1))
  let master = try await core.createCalendarEvent(
    title: "Design review series", startDate: yesterday, endDate: nil, startTime: "09:00",
    endTime: "10:00", allDay: false, location: nil, notes: nil,
    recurrence: TaskRecurrenceRule(freq: .daily), timezone: "UTC", url: nil, color: nil,
    eventType: nil, personName: nil, attendees: nil)
  _ = try await core.deleteScopedCalendarEvent(
    eventID: master.eventID, occurrenceDate: today, scope: "this_only")
  let days = try await store.searchCalendarDays(matching: "Design review")
  #expect(days.map(\.key) == [tomorrow])
  #expect(days.first?.events.first?.occurrenceDate == tomorrow)
}

@MainActor
@Test(arguments: ["Vet appointment", "Team design check-in"])
func calendarSearchRespectsTheReplacementTitle(_ replacementTitle: String) async throws {
  let core = try await makeSeededInMemoryCore()
  let store = AppStore(core: core)
  let today = store.logicalTodayDateString
  let yesterday = try #require(LorvexDateFormatters.ymdUTCAddingDays(today, days: -1))
  let tomorrow = try #require(LorvexDateFormatters.ymdUTCAddingDays(today, days: 1))
  let master = try await core.createCalendarEvent(
    title: "Team design", startDate: yesterday, endDate: nil, startTime: nil,
    endTime: nil, allDay: true, location: nil, notes: nil,
    recurrence: TaskRecurrenceRule(freq: .daily), timezone: nil, url: nil, color: nil,
    eventType: nil, personName: nil, attendees: nil)
  _ = try await core.editScopedCalendarEvent(
    eventID: master.eventID, occurrenceDate: today, scope: "this_only",
    updates: ScopedCalendarEventUpdates(title: replacementTitle))

  let matchingReplacement = replacementTitle == "Team design check-in"
  let sharedResults = try await store.searchCalendarDays(matching: "Team design").flatMap(\.events)
  #expect(sharedResults.map(\.title) == [matchingReplacement ? replacementTitle : master.title])
  #expect(sharedResults.map(\.startDate) == [matchingReplacement ? today : tomorrow])

  let exactResults = try await store.searchCalendarDays(matching: replacementTitle).flatMap(\.events)
  #expect(exactResults.map(\.title) == [replacementTitle])
  #expect(exactResults.map(\.startDate) == [today])
}

@Test("Explain only the first hidden calendar match and preserve its spelling")
func calendarSearchExplainsANoteOrPerson() throws {
  var event = searchEvent(id: "date", title: "Planning", startDate: "2026-07-21")
  event.location = "Café"
  event.notes = "Planning in the café\n  Meet at the Łódź office.\n会议记录"
  event.personName = "Renée"
  #expect(event.searchExcerpt(for: "") == nil)
  #expect(event.searchExcerpt(for: "plan Cafe") == nil)
  #expect(event.searchExcerpt(for: "unrelated") == nil)
  let note = try #require(event.searchExcerpt(for: "plan cafe lodz renee"))
  #expect(note.field == .notes)
  #expect(note.matched == "Łódź")
  #expect(!note.text.contains("\n"))
  let person = try #require(event.searchExcerpt(for: "plan renee"))
  #expect(person.field == .person)
  #expect(person.matched == "Renée")
  #expect(event.searchExcerpt(for: "会议")?.matched == "会议")
  event.notes = String(repeating: "Long note. ", count: 60) + "会议记录"
  let end = try #require(event.searchExcerpt(for: "会议"))
  #expect(end.text.first == "…" && end.matched == "会议")
  #expect(end.text.count < 64)
}

@Test("While the next query or scope loads, hide both earlier results and earlier errors")
func calendarSearchKeepsResultsWithTheirQuery() {
  typealias Response = CalendarSearchResponse<String, String>
  let results = Response(key: "design", days: ["Tuesday"])
  let empty = Response(key: "other", days: [])
  let failed = Response(key: "later", days: nil)
  guard case .loaded(["Tuesday"]) = results.current(for: "design"),
    case .loaded([]) = empty.current(for: "other"), case .failed = failed.current(for: "later")
  else {
    Issue.record("Lost results or reported a failed read as no matches")
    return
  }
  #expect(results.current(for: "other") == nil)
  #expect(empty.current(for: "later") == nil)
  #expect(failed.current(for: "design") == nil)
}

@MainActor
@Test("Two identically named events can be distinguished by their matching notes")
func calendarSearchShowsWhichMeetingMatched() async throws {
  let core = try await makeSeededInMemoryCore()
  let store = AppStore(core: core)
  for (time, notes) in [("09:00", "Bring the orchard plan"), ("11:00", "Confirm catering")] {
    _ = try await core.createCalendarEvent(
      title: "Project meeting", startDate: store.logicalTodayDateString, endDate: nil,
      startTime: time, endTime: nil, allDay: false, location: "Studio", notes: notes)
  }
  let events = try await store.searchCalendarDays(matching: "orchard").flatMap(\.events)
  #expect(events.count == 1)
  let found = try #require(events.first)
  #expect(found.title == "Project meeting")
  #expect(found.searchExcerpt(for: "orchard")?.text == "Bring the orchard plan")
}

#if os(macOS)
  import AppKit
  import SwiftUI

  @MainActor
  @Test(.enabled(if: ProcessInfo.processInfo.environment["LORVEX_CALENDAR_MATCH_CAPTURES"] != nil))
  func captureCalendarSearchContexts() async throws {
    let directory = try #require(ProcessInfo.processInfo.environment["LORVEX_CALENDAR_MATCH_CAPTURES"])
    let core = try await makeSeededInMemoryCore()
    let store = AppStore(core: core)
    for (time, title, place, notes) in [
      ("09:00", "Project meeting", "Main studio", "Meet at the orchard entrance by the north gate."),
      ("11:00", "Project meeting", "Small studio", "Confirm the orchard delivery and ask about the harvest."),
      ("13:00", "Orchard walk", "West entrance", "Keep this note hidden"),
      ("15:00", "Interview", "Orchard Hall", "Keep this note hidden"),
    ] {
      _ = try await core.createCalendarEvent(
        title: title, startDate: store.logicalTodayDateString, endDate: nil,
        startTime: time, endTime: nil, allDay: false, location: place, notes: notes)
    }
    store.searchText = "orchard"
    let host = NSHostingView(
      rootView: CalendarSearchResultsView(
        store: store, calendar: .current, reveal: { _ in }, edit: { _ in }, requestDelete: { _ in }))
    let window = NSWindow(
      contentRect: NSRect(x: -20000, y: -20000, width: 526, height: 380),
      styleMask: [.borderless], backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)) - 1)
    window.contentView = host
    window.orderBack(nil)
    defer { window.close() }
    for (name, appearance) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
      window.appearance = NSAppearance(named: appearance)
      try await Task.sleep(for: .milliseconds(850))
      host.layoutSubtreeIfNeeded()
      let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
      host.cacheDisplay(in: host.bounds, to: bitmap)
      let png = try #require(bitmap.representation(using: .png, properties: [:]))
      try png.write(to: URL(fileURLWithPath: directory).appending(path: "search-\(name).png"))
    }
  }
#endif

@MainActor
@Test("A failed event lookup must reach the retry state instead of an empty Mac calendar")
func macCalendarSearchDoesNotHideReadFailure() async throws {
  let core = StubCoreService(preview: try await makeSeededInMemoryCore())
  core.searchCalendarEventsError = .unsupportedOperation("Injected event search failure.")
  let store = AppStore(core: core)
  await #expect(throws: LorvexCoreError.self) {
    try await store.searchCalendarDays(matching: "meeting")
  }
}
