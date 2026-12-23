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

  #expect(await access.copiedLorvexEventIDs(near: days, searchedEverywhere: []) == ["near"])
  #expect(
    await access.copiedLorvexEventIDs(near: days, searchedEverywhere: ["moved"])
      == ["near", "moved"])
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
