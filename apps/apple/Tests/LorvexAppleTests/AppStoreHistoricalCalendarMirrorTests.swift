@preconcurrency import EventKit
import Foundation
import LorvexCore
import Testing

@testable import LorvexApple

@MainActor
struct AppStoreHistoricalCalendarMirrorTests {
  @Test
  func movingAnOldEventRetainsTheOriginalAppleCalendarCopy() async throws {
    let (store, calendarStore, event, mirror) = try await fixture()
    let newDay = try #require(LorvexDateFormatters.ymdUTC.date(from: "2001-02-10"))
    let newStart = newDay.addingTimeInterval(15 * 3600)
    let newEnd = newStart.addingTimeInterval(1800)

    await store.rescheduleCalendarEvent(
      event,
      newStart: try gridDate(on: "2001-02-10", hour: 15),
      newEnd: try gridDate(on: "2001-02-10", hour: 15, minute: 30))

    #expect(calendarStore.savedEvents.count == 1)
    #expect(calendarStore.savedEvents.first?.0 === mirror)
    #expect(mirror.startDate == newStart)
    #expect(mirror.endDate == newEnd)
    #expect(mirror.timeZone?.secondsFromGMT(for: newStart) == 0)
    #expect(mirror.calendar?.title == "Project Calendar")
    #expect(mirror.notes == "Notes edited in Calendar\nlorvex-event-id:\(event.eventID)")
    #expect(try await store.core.getCalendarEvent(id: event.eventID)?.startDate == "2001-02-10")
  }

  @Test
  func editingAnOldEventSelectsAndKeepsItsExistingCalendar() async throws {
    let (store, calendarStore, event, mirror) = try await fixture()
    store.selectedCalendarEventID = event.id
    let draft = store.calendarEventDraft(editing: event)

    await store.resolveTargetCalendar(of: event, into: draft).value
    #expect(draft.targetCalendarID == mirror.calendar?.calendarIdentifier)

    draft.title = "Updated project plan"
    await store.updateCalendarEvent(from: draft)

    #expect(calendarStore.savedEvents.count == 1)
    #expect(calendarStore.savedEvents.first?.0 === mirror)
    #expect(mirror.title == "Updated project plan")
    #expect(mirror.calendar?.title == "Project Calendar")
  }

  @Test(arguments: [false, true])
  func savingBeforePickerLookupRespectsAnExplicitCalendarChoice(selectDefault: Bool) async throws {
    let (store, calendarStore, event, mirror) = try await fixture()
    let draft = store.calendarEventDraft(editing: event)
    if selectDefault {
      draft.targetCalendarID = nil
    }
    draft.title = "Quick edit"

    await store.updateCalendarEvent(from: draft)

    #expect(calendarStore.savedEvents.first?.0 === mirror)
    #expect(mirror.calendar?.title == (selectDefault ? "Lorvex" : "Project Calendar"))
  }

  @Test
  func deletingAnOldEventRemovesOnlyTheExactAppleCalendarCopy() async throws {
    let (store, calendarStore, event, mirror) = try await fixture()
    let unrelated = calendarStore.makeEvent()
    unrelated.startDate = mirror.startDate
    unrelated.endDate = mirror.endDate
    unrelated.notes = "lorvex-event-id:\(event.eventID)-other"
    calendarStore.fakeEvents.insert(unrelated, at: 0)

    await store.deleteCalendarEvent(event)

    #expect(try await store.core.getCalendarEvent(id: event.eventID) == nil)
    #expect(calendarStore.removedEvents.count == 1)
    #expect(calendarStore.removedEvents.first?.0 === mirror)
    #expect(calendarStore.removedEvents.first?.1 == .thisEvent)
  }

  @Test(arguments: [CalendarEventEditScope.thisEvent, .allEvents])
  func deletingAnOldSeriesFromAMovedOccurrenceCleansUpItsMirror(scope: CalendarEventEditScope)
    async throws
  {
    let (store, calendarStore, replacement, master, detached) = try await movedOccurrenceFixture()

    await store.deleteScopedCalendarEvent(replacement, scope: scope)

    #expect(try await store.core.getCalendarEvent(id: replacement.id) == nil)
    #expect(calendarStore.removedEvents.contains { $0.0 === detached && $0.1 == .thisEvent })
    if scope == .allEvents {
      #expect(try await store.core.getCalendarEvent(id: replacement.eventID) == nil)
      #expect(calendarStore.removedEvents.contains { $0.0 === master && $0.1 == .futureEvents })
    } else {
      #expect(calendarStore.removedEvents.count == 1)
    }
  }

  @Test
  func editingTheWholeSeriesFromAMovedOccurrenceKeepsTheSeriesCalendar() async throws {
    let (store, calendarStore, replacement, master, detached) = try await movedOccurrenceFixture()
    store.selectedCalendarEventID = replacement.id
    let draft = store.calendarEventDraft(editing: replacement)
    await store.resolveTargetCalendar(of: replacement, into: draft).value
    #expect(draft.targetCalendarID == detached.calendar?.calendarIdentifier)
    draft.title = "Renamed series"

    await store.saveScopedCalendarEvent(from: draft, scope: .allEvents)

    #expect(calendarStore.savedEvents.first?.0 === master)
    #expect(calendarStore.savedEvents.first?.1 == .futureEvents)
    #expect(master.calendar?.title == "Project Calendar")
    #expect(master.title == "Renamed series")
    #expect(calendarStore.removedEvents.first?.0 === detached)
  }

  @Test
  func anAlreadyMissingMidnightOccurrenceDoesNotRemoveTheNextDaysOccurrence() async throws {
    let calendarStore = FakeEKEventStore()
    calendarStore.filterEventsToPredicateWindow = true
    let nextOccurrence = calendarStore.makeEvent()
    nextOccurrence.startDate = try gridDate(on: "2001-01-16", hour: 0)
    nextOccurrence.endDate = nextOccurrence.startDate.addingTimeInterval(1800)
    nextOccurrence.notes = "lorvex-event-id:daily"
    calendarStore.fakeEvents = [nextOccurrence]
    let access = LiveEventKitAccess(store: calendarStore, readAuthorizationProvider: { true })

    try await access.removeLorvexEventOccurrence(
      lorvexEventID: "daily", occurrenceDate: try gridDate(on: "2001-01-15", hour: 0))

    #expect(calendarStore.removedEvents.isEmpty)
  }

  @Test
  func aReplacementInAnotherZoneStillAddressesTheOriginalSeriesDay() async throws {
    let calendarStore = FakeEKEventStore()
    calendarStore.filterEventsToPredicateWindow = true
    let tokyo = try #require(TimeZone(identifier: "Asia/Tokyo"))
    let parser = ISO8601DateFormatter()
    let original = calendarStore.makeEvent()
    original.timeZone = tokyo
    let originalStart = try #require(parser.date(from: "2001-01-22T01:00:00Z"))
    original.startDate = originalStart
    original.endDate = original.startDate.addingTimeInterval(1800)
    original.notes = "lorvex-event-id:daily"
    let next = calendarStore.makeEvent()
    next.timeZone = tokyo
    next.startDate = original.startDate.addingTimeInterval(24 * 3600)
    next.endDate = next.startDate.addingTimeInterval(1800)
    next.notes = original.notes
    calendarStore.fakeEvents = [next, original]
    let access = LiveEventKitAccess(store: calendarStore, readAuthorizationProvider: { true })
    // 23:00 on January 22 in Honolulu is already January 23 in the series zone.
    let approximateTime = try #require(parser.date(from: "2001-01-23T09:00:00Z"))

    try await access.removeLorvexEventOccurrence(
      lorvexEventID: "daily", occurrenceDate: approximateTime, occurrenceDay: "2001-01-22")

    #expect(calendarStore.removedEvents.count == 1)
    #expect(calendarStore.removedEvents.first?.0 === original)
  }

  private func movedOccurrenceFixture() async throws
    -> (AppStore, FakeEKEventStore, CalendarTimelineEvent, EKEvent, EKEvent)
  {
    let (store, calendarStore, event, master) = try await fixture(
      recurrence: .init(freq: .weekly, count: 4))
    master.recurrenceRules = [.init(recurrenceWith: .weekly, interval: 1, end: nil)]
    let result = try await store.core.editScopedCalendarEvent(
      eventID: event.eventID, occurrenceDate: "2001-01-22", scope: "this_only",
      updates: .init(title: "Moved occurrence", startDate: "2001-02-10"))
    var replacement = try #require(result.replacementEvent)
    replacement.eventID = event.eventID
    let detached = calendarStore.makeEvent()
    let detachedDay = try #require(LorvexDateFormatters.ymdUTC.date(from: "2001-02-10"))
    detached.startDate = detachedDay.addingTimeInterval(15 * 3600)
    detached.endDate = detached.startDate.addingTimeInterval(1800)
    let detachedCalendar = calendarStore.makeCalendar()
    detachedCalendar.title = "Personal Calendar"
    calendarStore.existingCalendars.append(detachedCalendar)
    detached.calendar = detachedCalendar
    detached.notes = "lorvex-event-id:\(replacement.id)"
    calendarStore.fakeEvents.append(detached)

    return (store, calendarStore, replacement, master, detached)
  }

  private func fixture(recurrence: TaskRecurrenceRule? = nil) async throws
    -> (AppStore, FakeEKEventStore, CalendarTimelineEvent, EKEvent)
  {
    let core = try await makeSeededInMemoryCore()
    var event = try await core.createCalendarEvent(
      title: "Project plan", startDate: "2001-01-15", endDate: nil,
      startTime: "15:00", endTime: "15:30", allDay: false, location: nil, notes: nil,
      recurrence: recurrence, timezone: "UTC", url: nil, color: nil, eventType: nil,
      personName: nil, attendees: nil)
    let calendarStore = FakeEKEventStore()
    calendarStore.filterEventsToPredicateWindow = true
    let defaultCalendar = calendarStore.makeCalendar()
    defaultCalendar.title = "Lorvex"
    let chosenCalendar = calendarStore.makeCalendar()
    chosenCalendar.title = "Project Calendar"
    calendarStore.existingCalendars = [defaultCalendar, chosenCalendar]
    let defaultCalendarID = defaultCalendar.calendarIdentifier
    let mirror = calendarStore.makeEvent()
    let oldDay = try #require(LorvexDateFormatters.ymdUTC.date(from: "2001-01-15"))
    mirror.startDate = oldDay.addingTimeInterval(15 * 3600)
    mirror.endDate = mirror.startDate.addingTimeInterval(1800)
    event.projection = .init(timezone: "UTC", start: mirror.startDate, end: mirror.endDate)
    mirror.calendar = chosenCalendar
    mirror.title = event.title
    mirror.notes = "Notes edited in Calendar\nlorvex-event-id:\(event.eventID)"
    calendarStore.fakeEvents = [mirror]
    let access = LiveEventKitAccess(
      store: calendarStore, loadCalendarID: { defaultCalendarID },
      readAuthorizationProvider: { true })
    let coordinator = EventKitCoordinator(
      access: access, provider: FakeEventKitProvider(), loadAccessMode: { .fullDetails },
      isEnabled: { true })
    return (AppStore(core: core, eventKitCoordinator: coordinator), calendarStore, event, mirror)
  }
}
