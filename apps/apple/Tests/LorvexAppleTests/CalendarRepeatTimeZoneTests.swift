import Foundation
import LorvexCore
import Testing

@testable import LorvexApple

@MainActor
struct CalendarRepeatTimeZoneTests {
  private func fixture(recurring: Bool = false) async throws -> (
    SwiftLorvexCoreService, AppStore, CalendarTimelineEvent, CalendarEventDraft
  ) {
    let core = try SwiftLorvexCoreService.inMemory()
    _ = try await core.setPreference(key: "timezone", value: "Asia/Tokyo")
    let created = try await core.createCalendarEvent(
      title: "Late Los Angeles meeting", startDate: "2026-10-31", endDate: "2026-11-01",
      startTime: "23:30", endTime: "00:30", allDay: false, location: nil, notes: nil,
      recurrence: recurring ? TaskRecurrenceRule(freq: .daily) : nil,
      timezone: "America/Los_Angeles", url: nil, color: nil, eventType: nil,
      personName: nil, attendees: nil)
    let timeline = try await core.loadCalendarTimeline(from: "2026-11-01", to: "2026-11-01")
    let event = try #require(timeline.events.first { $0.eventID == created.id })
    let now = try #require(ISO8601DateFormatter().date(from: "2026-10-31T14:10:00Z"))
    let store = AppStore(core: core, cloudSyncMode: .off, now: { now })
    await store.refresh()
    let draft = store.calendarEventDraft(editing: event)
    #expect(draft.timing.startDate == "2026-11-01")
    return (core, store, event, draft)
  }

  @Test(arguments: [.weekly, .monthly] as [TaskRecurrenceRule.Frequency])
  func newEventRepeatsOnItsDraftDayAcrossTheMonthBoundary(
    frequency: TaskRecurrenceRule.Frequency
  ) async throws {
    let (core, store, _, _) = try await fixture()
    let draft = store.newCalendarEventDraft()
    draft.title = "Tokyo midnight"
    #expect(draft.timing.startDate == "2026-11-01")
    #expect(draft.timing.startTime == "00:00")
    let rule = CalendarEventRepeatField.ruleFor(
      frequency: frequency, from: nil, referenceTiming: draft.recurrenceTiming)
    #expect(rule.byDay == (frequency == .weekly ? ["SU"] : nil))
    #expect(rule.byMonthDay == (frequency == .monthly ? [1] : nil))
    draft.recurrence = rule

    // A settings change while the form is open cannot change its recurrence
    // defaults or the zone ultimately written with the event.
    #expect(await store.setLogicalTimeZone("America/Los_Angeles"))
    #expect(draft.recurrenceTiming.calendar.timeZone.identifier == "Asia/Tokyo")
    await store.createCalendarEvent(from: draft)
    #expect(store.errorMessage == nil)
    let matches = try await core.searchCalendarEvents(
      query: "Tokyo midnight", from: nil, to: nil, limit: 10)
    let saved = try #require(matches.first)
    #expect(saved.timezone == "Asia/Tokyo")
    #expect(saved.startDate == "2026-11-01")
    #expect(TaskRecurrenceRule.bridgeRule(from: saved.recurrenceRule)?.byDay == rule.byDay)
    #expect(TaskRecurrenceRule.bridgeRule(from: saved.recurrenceRule)?.byMonthDay == rule.byMonthDay)
  }

  @Test(arguments: [.weekly, .monthly] as [TaskRecurrenceRule.Frequency])
  func addingRepeatToAProjectedEventKeepsItsSourceCalendar(
    frequency: TaskRecurrenceRule.Frequency
  ) async throws {
    let (core, store, event, draft) = try await fixture()
    let reference = draft.recurrenceTiming
    #expect(reference.startDate == "2026-10-31")
    #expect(reference.startTime == "23:30")
    #expect(reference.calendar.timeZone.identifier == "America/Los_Angeles")
    let rule = CalendarEventRepeatField.ruleFor(
      frequency: frequency, from: nil, referenceTiming: reference)
    #expect(rule.byDay == (frequency == .weekly ? ["SA"] : nil))
    #expect(rule.byMonthDay == (frequency == .monthly ? [31] : nil))
    draft.recurrence = rule
    await store.updateCalendarEvent(from: draft)
    #expect(store.errorMessage == nil)
    let saved = try #require(await core.getCalendarEvent(id: event.eventID))
    #expect(saved.startDate == "2026-10-31")
    #expect(saved.startTime == "23:30")
    #expect(saved.timezone == "America/Los_Angeles")

    // The source keeps 23:30 through its fall-back; Tokyo sees 15:30 before
    // and 16:30 after. An explicit monthly 31 skips November, so its next
    // occurrence is December 31 in Los Angeles and January 1 in Tokyo.
    let nextDay = frequency == .weekly ? "2026-11-08" : "2027-01-01"
    let timeline = try await core.loadCalendarTimeline(from: "2026-11-01", to: nextDay)
    let occurrences = timeline.events.filter { $0.eventID == event.eventID }
    #expect(occurrences.map(\.startDate) == ["2026-11-01", nextDay])
    #expect(occurrences.map(\.startTime) == ["15:30", "16:30"])
  }

  @Test(arguments: [.allEvents, .thisAndFollowing] as [CalendarEventEditScope])
  func aLaterOccurrenceChangesFrequencyInTheSourceZone(scope: CalendarEventEditScope) async throws {
    let (core, store, first, _) = try await fixture(recurring: true)
    let timeline = try await core.loadCalendarTimeline(from: "2026-11-08", to: "2026-11-08")
    let later = try #require(timeline.events.first { $0.eventID == first.eventID })
    #expect(later.occurrenceDate == "2026-11-07")
    let draft = store.calendarEventDraft(editing: later)
    draft.recurrence = CalendarEventRepeatField.ruleFor(
      frequency: .weekly, from: draft.recurrence,
      referenceTiming: draft.recurrenceTiming)
    #expect(draft.recurrence?.byDay == ["SA"])
    await store.saveScopedCalendarEvent(from: draft, scope: scope)
    #expect(store.errorMessage == nil)
    let updated = try await core.loadCalendarTimeline(from: "2026-11-08", to: "2026-11-15")
    #expect(updated.events.map(\.startDate) == ["2026-11-08", "2026-11-15"])
    #expect(updated.events.allSatisfy { $0.startTime == "16:30" })
  }

  @Test(arguments: [false, true])
  func aCreateDraftAndAnEditDraftKeepTheirOwnRepeatZonesAndSaves(fromGrid: Bool) async throws {
    let (core, store, event, edit) = try await fixture()
    let create: CalendarEventDraft
    if fromGrid {
      let day = try #require(
        PlannedDayBridge.displayDate(
          forLogicalDay: "2026-11-01", timeZone: .current))
      create = store.newCalendarEventDraft(date: day, minutes: 9 * 60, dayCalendar: .current)
    } else {
      create = store.newCalendarEventDraft()
    }
    #expect(create !== edit)
    #expect(create.recurrenceTiming.calendar.timeZone.identifier == "Asia/Tokyo")
    #expect(create.recurrenceTiming.startDate == "2026-11-01")
    #expect(edit.timing.calendar.timeZone.identifier == "Asia/Tokyo")
    #expect(edit.recurrenceTiming.calendar.timeZone.identifier == "America/Los_Angeles")
    #expect(edit.recurrenceTiming.startDate == "2026-10-31")

    // Each draft writes its own values: neither save touches the other's event.
    create.title = "Created beside an edit"
    edit.title = "Edited beside a create"
    #expect(await store.updateCalendarEvent(from: edit))
    #expect(await store.createCalendarEvent(from: create))
    #expect(store.errorMessage == nil)
    let edited = try #require(await core.getCalendarEvent(id: event.eventID))
    #expect(edited.title == "Edited beside a create")
    #expect(edited.timezone == "America/Los_Angeles")
    #expect(edited.startDate == "2026-10-31")
    let matches = try await core.searchCalendarEvents(
      query: "Created beside an edit", from: nil, to: nil, limit: 10)
    let created = try #require(matches.first)
    #expect(created.id != event.eventID)
    #expect(created.timezone == "Asia/Tokyo")
  }

  @Test
  func allDayAndFloatingRepeatsUseTheirCivilDay() async throws {
    let (_, store, event, draft) = try await fixture()
    draft.timing.allDay = true
    let allDay = draft.recurrenceTiming
    #expect(allDay.startDate == "2026-11-01")
    #expect(
      CalendarEventRepeatField.ruleFor(
        frequency: .weekly, from: nil, referenceTiming: allDay
      ).byDay == ["SU"])
    draft.timing.allDay = false
    #expect(draft.recurrenceTiming.startDate == "2026-10-31")

    var floating = event
    floating.timezone = nil
    floating.projection = nil
    let floatingDraft = store.calendarEventDraft(editing: floating)
    #expect(floatingDraft.recurrenceTiming == floatingDraft.timing)
    #expect(floatingDraft.recurrenceTiming.startDate == "2026-11-01")
  }

  @Test
  func repeatDefaultsUseGregorianDaysInAFractionalOffsetZone() throws {
    var calendar = Calendar(identifier: .islamicCivil)
    calendar.timeZone = try #require(TimeZone(identifier: "Asia/Kathmandu"))
    let instant = try #require(ISO8601DateFormatter().date(from: "2026-10-31T18:30:00Z"))
    let timing = CalendarEventTiming.timed(startingAt: instant, calendar: calendar)
    #expect(timing.startDate == "2026-11-01")
    #expect(
      CalendarEventRepeatField.ruleFor(
        frequency: .weekly, from: nil, referenceTiming: timing
      ).byDay == ["SU"])
    #expect(
      CalendarEventRepeatField.ruleFor(
        frequency: .monthly, from: nil, referenceTiming: timing
      ).byMonthDay == [1])
  }
}
