@preconcurrency import EventKit
import Foundation
import LorvexCore
import Testing

@testable import LorvexApple

// How the live calendar access finds and creates copies of Lorvex events.

private func markedEvent(
  _ store: FakeEKEventStore, id: String, daysFromNow: Double
) -> EKEvent {
  let event = store.makeEvent()
  event.startDate = Date().addingTimeInterval(daysFromNow * 86400)
  event.endDate = event.startDate.addingTimeInterval(1800)
  event.notes = "Call first\n\(lorvexCalendarEventPrefix)\(id)"
  return event
}

private func dayLabel(_ daysFromNow: Double) -> String {
  LorvexDateFormatters.ymdUTC.string(from: Date().addingTimeInterval(daysFromNow * 86400))
}

private func export(daysFromNow: Double) -> CalendarEventExport {
  let start = Date().addingTimeInterval(daysFromNow * 86400)
  return CalendarEventExport(
    title: "Dentist", startDate: start, endDate: start.addingTimeInterval(1800), isAllDay: false)
}

@Test func copiesAreFoundNearTheirDayAndOthersOnlyWhenAskedFor() async {
  let store = FakeEKEventStore()
  store.filterEventsToPredicateWindow = true
  store.fakeEvents = [
    markedEvent(store, id: "near", daysFromNow: 10),
    markedEvent(store, id: "moved", daysFromNow: 200),
    markedEvent(store, id: "unasked", daysFromNow: 10),
  ]
  let access = LiveEventKitAccess(store: store, readAuthorizationProvider: { true })
  let days = ["near": [dayLabel(10)], "moved": [dayLabel(20)], "none": [dayLabel(10)]]

  #expect(await access.copiedLorvexEvents(near: days, searchedEverywhere: []).keys.sorted() == ["near"])
  let found = await access.copiedLorvexEvents(near: days, searchedEverywhere: ["moved"])
  #expect(found.keys.sorted() == ["moved", "near"])
}

@Test func aCopyInThePastIsFoundWithItsDay() async {
  let store = FakeEKEventStore()
  store.filterEventsToPredicateWindow = true
  let old = markedEvent(store, id: "old", daysFromNow: -200)
  store.fakeEvents = [old]
  let access = LiveEventKitAccess(store: store, readAuthorizationProvider: { true })
  let found = await access.copiedLorvexEvents(near: ["old": [dayLabel(3)]], searchedEverywhere: ["old"])
  #expect(found == ["old": LiveEventKitAccess.ymdString(from: old.startDate)])
}

/// A daily series whose copy a person gave notes, an alert and a link.
private func editedSeries(_ store: FakeEKEventStore) -> EKEvent {
  let event = markedEvent(store, id: "series", daysFromNow: 1)
  event.title = "Standup"
  event.location = "Room 4"
  event.addAlarm(EKAlarm(relativeOffset: -900))
  event.url = URL(string: "https://example.com/agenda")
  event.addRecurrenceRule(EKRecurrenceRule(recurrenceWith: .daily, interval: 1, end: nil))
  store.itemsByIdentifier[event.calendarItemIdentifier] = event
  store.fakeEvents = [event]
  return event
}

private let dailyExport = CalendarEventExport(
  title: "Morning standup", startDate: Date().addingTimeInterval(86400),
  endDate: Date().addingTimeInterval(88200), isAllDay: false, location: "Room 4", notes: "From Lorvex",
  recurrence: #"{"FREQ":"DAILY"}"#)

@Test func aCopyWrittenAnewKeepsWhatAPersonAdded() async throws {
  let store = FakeEKEventStore()
  let old = editedSeries(store)
  let access = LiveEventKitAccess(store: store, readAuthorizationProvider: { true })
  let done = try await access.rewriteLorvexEvent(
    dailyExport, notesPatch: .preserve, lorvexEventID: "series", dayHints: [dayLabel(1)])

  #expect(done)
  let new = try #require(store.savedEvents.first?.0)
  #expect(new !== old)
  #expect(new.title == "Morning standup")
  #expect(new.notes == "Call first\n\(lorvexCalendarEventPrefix)series")
  #expect(new.alarms?.map(\.relativeOffset) == [-900])
  #expect(new.url == old.url)
  #expect(new.recurrenceRules?.count == 1)
  #expect(store.removedEvents.map(\.0) == [old])
  #expect(store.removedEvents.map(\.1) == [.futureEvents])
  // Both changes reach the calendar as one, or not at all.
  #expect(store.savedEventCommitFlags == [false])
  #expect(store.removedEventCommitFlags == [false])
  #expect(store.commitCount == 1)
}

@Test func aRefusedRewriteLeavesNothingBehind() async throws {
  let store = FakeEKEventStore()
  _ = editedSeries(store)
  store.commitError = .noWritableSource
  let access = LiveEventKitAccess(store: store, readAuthorizationProvider: { true })
  await #expect(throws: EventKitAccessError.self) {
    _ = try await access.rewriteLorvexEvent(
      dailyExport, notesPatch: .preserve, lorvexEventID: "series", dayHints: [dayLabel(1)])
  }
  #expect(store.resetCount > 0)
}

@Test func onlyACopyWrittenAtTheSameTimeIsExtra() {
  let now = Date()
  let start = now.addingTimeInterval(86400)
  let write = EventCopyWrite(day: dayLabel(1), date: now)
  func copy(
    _ id: String, calendar: String = "home", start: Date = start, created: Date? = now
  ) -> LiveEventKitAccess.WrittenCopy {
    .init(identifier: "local-\(id)", sharedIdentifier: id, calendar: calendar, start: start, created: created)
  }
  let extra = { LiveEventKitAccess.extraCopies($0, of: write) }
  #expect(extra([copy("b"), copy("a")]) == ["local-b"])
  #expect(extra([copy("a")]) == [])
  #expect(extra([copy("a"), copy("b", calendar: "work")]) == [])
  #expect(extra([copy("a"), copy("b", start: start.addingTimeInterval(3600))]) == [])
  #expect(extra([copy("a"), copy("b", created: now.addingTimeInterval(-86400))]) == [])
  #expect(extra([copy("a"), copy("b", created: nil)]) == [])
}

@Test func aCopyWrittenInTheMeantimeIsNotWrittenTwice() async throws {
  let store = FakeEKEventStore()
  store.filterEventsToPredicateWindow = true
  store.sourceList = [EKEventStore().sources.first ?? EKSource()]
  store.fakeEvents = [markedEvent(store, id: "written", daysFromNow: 3)]
  let access = LiveEventKitAccess(store: store, readAuthorizationProvider: { true })

  try await access.createLorvexEvent(
    export(daysFromNow: 3), lorvexEventID: "written", target: .lorvexDefault)
  #expect(store.savedEvents.isEmpty)
  try await access.createLorvexEvent(
    export(daysFromNow: 3), lorvexEventID: "new", target: .lorvexDefault)
  #expect(store.savedEvents.count == 1)
  #expect(store.savedEvents.first?.0.notes == "\(lorvexCalendarEventPrefix)new")
}

@Test func theLorvexCalendarOfTheAccountIsUsedAgain() async throws {
  let store = FakeEKEventStore()
  let source = EKEventStore().sources.first ?? EKSource()
  store.sourceList = [source]
  let existing = store.makeCalendar()
  existing.title = LiveEventKitAccess.lorvexCalendarTitle
  existing.source = source
  store.existingCalendars = [existing]
  let access = LiveEventKitAccess(store: store, readAuthorizationProvider: { true })

  try await access.createLorvexEvent(
    export(daysFromNow: 3), lorvexEventID: "new", target: .lorvexDefault)
  #expect(store.savedCalendars.isEmpty)
  #expect(store.savedEvents.first?.0.calendar === existing)
}
