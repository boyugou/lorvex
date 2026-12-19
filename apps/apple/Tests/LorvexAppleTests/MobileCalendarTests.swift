import Foundation
import LorvexCore
import Testing

@testable import LorvexMobile

@MainActor
@Test
func mobileStoreCreatesCalendarEventThroughCore() async throws {
  let date = Date(timeIntervalSince1970: 1_779_494_400)
  let core = try await makeSeededInMemoryCore()
  let store = MobileStore(core: core, todayString: { "2026-05-23" }, now: { date })

  await store.refresh()
  await store.refreshCalendarTimeline(around: date)
  store.calendarDraft = MobileCalendarDraft(
    title: "  Product Review  ",
    timing: CalendarEventTiming(
      start: Date(timeIntervalSince1970: 1_779_530_400),
      end: Date(timeIntervalSince1970: 1_779_534_000),
      allDay: false),
    location: "  Studio  ",
    notes: "  Bring notes  "
  )

  let created = await store.createDraftCalendarEvent()
  let event = try #require(store.calendarTimeline?.events.first { $0.title == "Product Review" })

  #expect(created)
  #expect(event.allDay == false)
  #expect(event.startTime != nil)
  #expect(event.endTime != nil)
  #expect(event.location == "Studio")
  // The draft keeps what the closing sheet shows; the next sheet sets it up again.
  #expect(store.calendarDraft.title == "  Product Review  ")
  #expect(store.errorMessage == nil)
  #expect(store.isMutatingCalendarEvent == false)
}

// A new event can run past midnight: an end time before the start time lands
// on the next day, which the create stores as the end date.
@MainActor
@Test
func mobileStoreCreatesAnOvernightCalendarEvent() async throws {
  // The store's clock and the form's controls both read in the store's zone.
  let now = try seedInstant(on: "2026-05-23", hour: 21, minute: 10)
  let core = try await makeSeededInMemoryCore()
  let store = MobileStore(core: core, todayString: { "2026-05-23" }, now: { now })
  await store.refresh()

  store.beginCreateCalendarDraft()
  store.calendarDraft.title = "Night flight"
  store.calendarDraft.timing.setEndTime(try seedInstant(on: "2026-05-23", hour: 1))
  #expect(store.calendarDraft.canSubmit)

  let created = await store.createDraftCalendarEvent()

  #expect(created)
  #expect(store.errorMessage == nil)
  let timeline = try await core.loadCalendarTimeline(from: "2026-05-23", to: "2026-05-25")
  let event = try #require(timeline.events.first { $0.title == "Night flight" })
  #expect(event.startDate == "2026-05-23")
  #expect(event.startTime == "22:00")
  #expect(event.endDate == "2026-05-24")
  #expect(event.endTime == "01:00")
}

// Ending a multi-day event on its first day stores a one-day event. The update
// contract reads a nil end date as "keep the stored one", so the edit sends the
// start date rather than leaving the old end behind.
@MainActor
@Test
func mobileStoreShortensAMultiDayEventToOneDay() async throws {
  let core = try await makeSeededInMemoryCore()
  let store = MobileStore(core: core, todayString: { "2026-05-23" })
  let event = try await core.createCalendarEvent(
    title: "Offsite", startDate: "2026-06-01", endDate: "2026-06-03",
    startTime: nil, endTime: nil, allDay: true, location: nil, notes: nil)
  await store.refresh()
  store.prepareCalendarDraft(for: event)
  store.calendarDraft.timing.setEndDay(try seedInstant(on: "2026-06-01"))

  let updated = await store.updateCalendarEvent(event)

  #expect(updated)
  #expect(store.errorMessage == nil)
  let timeline = try await core.loadCalendarTimeline(from: "2026-06-01", to: "2026-06-05")
  let shortened = try #require(timeline.events.first { $0.eventID == event.eventID })
  #expect(shortened.startDate == "2026-06-01")
  #expect(
    CalendarEventTiming.daySpan(startDate: shortened.startDate, endDate: shortened.endDate) == 0)
}

@MainActor
@Test
func mobileStoreDeletesEditableCalendarEventThroughCore() async throws {
  let core = try await makeSeededInMemoryCore()
  let store = MobileStore(core: core, todayString: { "2026-05-23" })

  await store.refresh()
  let event = try await core.createCalendarEvent(
    title: "Delete from mobile",
    startDate: "2026-05-24",
    endDate: nil,
    startTime: nil,
    endTime: nil,
    allDay: true,
    location: nil,
    notes: nil
  )
  await store.refresh()

  let deleted = await store.deleteCalendarEvent(event)
  let matches = try await core.searchCalendarEvents(
    query: "Delete from mobile",
    from: "2026-05-23",
    to: "2026-06-06",
    limit: 10
  )

  #expect(deleted)
  #expect(store.calendarTimeline?.events.contains(where: { $0.id == event.id }) == false)
  #expect(matches.isEmpty)
  #expect(store.errorMessage == nil)
  #expect(store.isMutatingCalendarEvent == false)
}

@MainActor
@Test
func calendarServiceRoundTripsMultiDayEndDate() async throws {
  let core = try await makeSeededInMemoryCore()

  let created = try await core.createCalendarEvent(
    title: "Conference trip",
    startDate: "2026-06-01",
    endDate: "2026-06-03",
    startTime: nil,
    endTime: nil,
    allDay: true,
    location: nil,
    notes: nil
  )
  #expect(created.startDate == "2026-06-01")
  #expect(created.endDate == "2026-06-03")

  let extended = try await core.updateCalendarEvent(
    id: created.id,
    title: nil,
    startDate: nil,
    endDate: "2026-06-05",
    startTime: nil,
    endTime: nil,
    allDay: nil,
    location: nil,
    notes: nil
  )
  #expect(extended.endDate == "2026-06-05")
  #expect(extended.startDate == "2026-06-01")

  // A nil endDate on update leaves the existing multi-day span untouched.
  let untouched = try await core.updateCalendarEvent(
    id: created.id,
    title: "Conference trip (final)",
    startDate: nil,
    endDate: nil,
    startTime: nil,
    endTime: nil,
    allDay: nil,
    location: nil,
    notes: nil
  )
  #expect(untouched.endDate == "2026-06-05")
  #expect(untouched.title == "Conference trip (final)")
}

@MainActor
@Test
func mobileStoreUpdatesEditableCalendarEventThroughCore() async throws {
  let date = Date(timeIntervalSince1970: 1_779_494_400)
  let core = try await makeSeededInMemoryCore()
  let logicalDay = try #require(try await core.loadToday().logicalDay)
  let eventDay = try #require(LorvexDateFormatters.ymdUTCAddingDays(logicalDay, days: 1))
  let store = MobileStore(core: core, todayString: { logicalDay }, now: { date })

  let event = try await core.createCalendarEvent(
    title: "Draft review",
    startDate: eventDay,
    endDate: nil,
    startTime: nil,
    endTime: nil,
    allDay: true,
    location: "Desk",
    notes: nil
  )
  await store.refresh()
  store.prepareCalendarDraft(for: event)
  store.calendarDraft.title = "  Updated review  "
  store.calendarDraft.location = "  Studio  "

  let updated = await store.updateCalendarEvent(event)
  let eventAfterUpdate = try #require(
    store.calendarTimeline?.events.first { $0.id == event.id }
  )

  #expect(updated)
  #expect(eventAfterUpdate.title == "Updated review")
  #expect(eventAfterUpdate.location == "Studio")
  // The draft keeps what the closing sheet shows; the next sheet sets it up again.
  #expect(store.calendarDraft.title == "  Updated review  ")
  #expect(store.errorMessage == nil)
  #expect(store.isMutatingCalendarEvent == false)
}

@MainActor
@Test
func mobileStoreExportsCalendarICSThroughCore() async throws {
  let core = try await makeSeededInMemoryCore()
  let logicalDay = try #require(try await core.loadToday().logicalDay)
  let eventDay = try #require(LorvexDateFormatters.ymdUTCAddingDays(logicalDay, days: 1))
  let store = MobileStore(core: core, todayString: { logicalDay })

  await store.refresh()
  _ = try await core.createCalendarEvent(
    title: "Mobile ICS export",
    startDate: eventDay,
    endDate: nil,
    startTime: "09:00",
    endTime: "09:30",
    allDay: false,
    location: "Studio",
    notes: nil
  )
  let ics = try #require(await store.exportCalendarICS())

  #expect(ics.contains("BEGIN:VCALENDAR"))
  #expect(ics.contains("END:VCALENDAR"))
  #expect(ics.contains("Mobile ICS export"))
  #expect(store.errorMessage == nil)
  #expect(store.isExportingCalendarICS == false)
}

@MainActor
@Test
func mobileStoreLoadsScheduledTasksForCalendarGrid() async throws {
  let core = try await makeSeededInMemoryCore()
  let logicalDay = try #require(try await core.loadToday().logicalDay)
  let store = MobileStore(core: core, todayString: { logicalDay })
  let plannedDate = try #require(
    PlannedDayBridge.storageDate(forLogicalDay: logicalDay, addingDays: 1))

  let task = try await core.importRemoteTask(
    id: UUID().uuidString.lowercased(),
    title: "Scheduled from mobile calendar",
    notes: "",
    aiNotes: nil,
    priority: .p2,
    status: .open,
    estimatedMinutes: nil,
    plannedDate: plannedDate,
    tags: [],
    dependsOn: []
  )

  await store.refresh()

  #expect(store.calendarScheduledTasks.contains { $0.id == task.id })
}

@MainActor
@Test
func mobileStorePlansDroppedTaskOntoCalendarDay() async throws {
  let core = try await makeSeededInMemoryCore()
  let store = MobileStore(core: core, todayString: { "2026-05-23" })
  let targetDay = try #require(ISO8601DateFormatter().date(from: "2026-06-02T12:00:00Z"))

  await store.refresh()
  await store.planTask(LorvexPreviewSeedID.venueTask, on: targetDay)

  #expect(store.errorMessage == nil)
  #expect(store.isMutatingTask == false)
  let planned = try await core.loadTask(id: LorvexPreviewSeedID.venueTask)
  // The planned date is storage-frame (the user's local day at UTC midnight):
  // its UTC day must equal the local day the drop targeted.
  #expect(
    planned.plannedDate.map(LorvexDateFormatters.ymdUTC.string(from:))
      == LorvexDateFormatters.ymd.string(from: targetDay))
  #expect(planned.id == LorvexPreviewSeedID.venueTask)
}

// A drop writes the planned day alone. A change another process (the MCP host,
// a sync apply) commits after the store's copy of the task was read stays; the
// stub's read returns the task as it was before that commit. Moving the task to
// another day clears the time it had on its old day, and planning it for the
// day it already has keeps its time.
@MainActor
@Test
func mobileStorePlanningADroppedTaskKeepsAChangeCommittedElsewhere() async throws {
  let preview = try await makeSeededInMemoryCore()
  let core = StubCoreService(preview: preview)
  let store = MobileStore(core: core, todayString: { "2026-05-23" })
  let id = try await preview.createTask(title: "Book the venue", notes: "").id
  try await planTask(preview, id, on: "2026-05-25", time: 9 * 60..<10 * 60)
  await store.refresh()
  core.loadTaskOverride = try await preview.loadTask(id: id)
  _ = try await preview.updateTask(
    TaskUpdateDraft(id: id, title: "Book the venue, second option", priority: .p1))
  let targetDay = try #require(ISO8601DateFormatter().date(from: "2026-06-02T12:00:00Z"))
  let targetKey = LorvexDateFormatters.ymd.string(from: targetDay)

  await store.planTask(id, on: targetDay)
  core.loadTaskOverride = nil

  #expect(store.errorMessage == nil)
  let moved = try await preview.loadTask(id: id)
  #expect(moved.title == "Book the venue, second option")
  #expect(moved.priority == .p1)
  #expect(moved.plannedDate.map(LorvexDateFormatters.ymdUTC.string(from:)) == targetKey)
  #expect(moved.plannedTime == nil)

  try await planTask(preview, id, on: targetKey, time: 14 * 60..<15 * 60)
  await store.planTask(id, on: targetDay)

  #expect(store.errorMessage == nil)
  #expect(try await preview.loadTask(id: id).plannedTime == 14 * 60..<15 * 60)
}

// MARK: - Drag-to-reschedule (iPhone day-view long-press-then-drag)

@MainActor
@Test
func mobileStoreReschedulesTimedEventPreservingDuration() async throws {
  let core = try await makeSeededInMemoryCore()
  let logicalDay = try #require(try await core.loadToday().logicalDay)
  let store = MobileStore(core: core, todayString: { logicalDay })
  await store.refresh()
  let original = try await core.createCalendarEvent(
    title: "Strategy session",
    startDate: logicalDay,
    endDate: nil,
    startTime: "09:00",
    endTime: "10:30",
    allDay: false,
    location: nil,
    notes: nil
  )
  await store.refresh()

  let newStart = try localDate(on: logicalDay, hour: 14, minute: 0)
  let newEnd = try localDate(on: logicalDay, hour: 15, minute: 30)

  let ok = await store.rescheduleCalendarEvent(original, newStart: newStart, newEnd: newEnd)
  #expect(ok)
  let updated = try #require(store.calendarTimeline?.events.first { $0.id == original.id })
  #expect(updated.startTime == "14:00")
  #expect(updated.endTime == "15:30")
  #expect(updated.title == "Strategy session")
  #expect(store.errorMessage == nil)
}

// The drag carries the block as the day view drew it; a title or location
// changed elsewhere after that must survive the drop, which writes only times.
@MainActor
@Test
func mobileStoreRescheduleKeepsATitleAndLocationChangedAfterTheBlockWasDrawn() async throws {
  let core = try await makeSeededInMemoryCore()
  let logicalDay = try #require(try await core.loadToday().logicalDay)
  let store = MobileStore(core: core, todayString: { logicalDay })
  let created = try await core.createCalendarEvent(
    title: "Strategy session",
    startDate: logicalDay,
    endDate: nil,
    startTime: "09:00",
    endTime: "10:30",
    allDay: false,
    location: "Room 4",
    notes: nil
  )
  await store.refresh()
  let drawn = try #require(store.calendarTimeline?.events.first { $0.id == created.id })
  _ = try await core.updateCalendarEvent(
    id: created.id, title: "Strategy session, moved rooms", startDate: nil, endDate: nil,
    startTime: nil, endTime: nil, allDay: nil, location: "Room 9", notes: nil)

  let ok = await store.rescheduleCalendarEvent(
    drawn,
    newStart: try localDate(on: logicalDay, hour: 14, minute: 0),
    newEnd: try localDate(on: logicalDay, hour: 15, minute: 30))

  #expect(ok)
  #expect(store.errorMessage == nil)
  let stored = try #require(await core.getCalendarEvent(id: created.id))
  #expect(stored.startTime == "14:00")
  #expect(stored.endTime == "15:30")
  #expect(stored.title == "Strategy session, moved rooms")
  #expect(stored.location == "Room 9")
  let shown = store.calendarTimeline?.events.first { $0.id == created.id }
  #expect(shown?.title == "Strategy session, moved rooms")
}

@MainActor
@Test
func mobileStoreReschedulesEventAcrossDays() async throws {
  // Cross-column drag on the iPad 3-day variant: a Tuesday block dragged
  // onto Wednesday must land on Wednesday, not still on Tuesday. The store
  // takes raw newStart / newEnd Dates so it doesn't itself constrain to the
  // event's original date — guards against a future refactor that mistakenly
  // pins startDate to the input event.
  let core = try await makeSeededInMemoryCore()
  let logicalDay = try #require(try await core.loadToday().logicalDay)
  let targetDay = try #require(LorvexDateFormatters.ymdUTCAddingDays(logicalDay, days: 1))
  let store = MobileStore(core: core, todayString: { logicalDay })
  await store.refresh()
  let original = try await core.createCalendarEvent(
    title: "Cross-day move",
    startDate: logicalDay,
    endDate: nil,
    startTime: "09:00",
    endTime: "10:00",
    allDay: false,
    location: nil,
    notes: nil
  )
  await store.refresh()

  let newStart = try localDate(on: targetDay, hour: 14, minute: 0)
  let newEnd = try localDate(on: targetDay, hour: 15, minute: 0)

  let ok = await store.rescheduleCalendarEvent(original, newStart: newStart, newEnd: newEnd)
  #expect(ok)
  let updated = try #require(store.calendarTimeline?.events.first { $0.id == original.id })
  #expect(updated.startDate == targetDay)
  #expect(updated.startTime == "14:00")
  #expect(updated.endTime == "15:00")
}

private func localDate(on logicalDay: String, hour: Int, minute: Int) throws -> Date {
  var calendar = Calendar(identifier: .gregorian)
  calendar.timeZone = .autoupdatingCurrent
  let day = try #require(
    PlannedDayBridge.displayDate(forLogicalDay: logicalDay, timeZone: calendar.timeZone))
  return try #require(
    calendar.date(bySettingHour: hour, minute: minute, second: 0, of: day))
}

@MainActor
@Test
func mobileStoreRescheduleSkipsMultiDayEvent() async throws {
  // An overnight event shows one piece per day, which a drag cannot move as a
  // whole, so the store skips it as the macOS store does.
  let core = try await makeSeededInMemoryCore()
  let store = MobileStore(core: core, todayString: { "2026-05-22" })
  await store.refresh()
  let multiDay = CalendarTimelineEvent(
    id: "overnight", title: "Late session", source: "lorvex", editable: true,
    startDate: "2026-05-22", startTime: "23:00", endDate: "2026-05-23", endTime: "01:00",
    allDay: false, location: nil, color: nil, eventType: "event",
    timezone: nil, isRecurring: false)
  var comps = DateComponents()
  comps.calendar = Calendar(identifier: .gregorian); comps.timeZone = .current
  comps.year = 2026; comps.month = 5; comps.day = 22; comps.hour = 11; comps.minute = 0
  let newStart = try #require(comps.date)
  comps.hour = 12; comps.minute = 0
  let newEnd = try #require(comps.date)

  let ok = await store.rescheduleCalendarEvent(multiDay, newStart: newStart, newEnd: newEnd)
  #expect(ok == false)
  #expect(store.errorMessage == nil)
}

// An event that ends at midnight is a one-day block, so a drag moves it, and
// moving it up within its day ends it on that day rather than keeping the
// stored next-day end, which would stretch it to 23:00 the following day.
@MainActor
@Test
func mobileStoreReschedulesAnEventThatEndsAtMidnight() async throws {
  let core = try await makeSeededInMemoryCore()
  let store = MobileStore(core: core, todayString: { "2026-05-22" })
  let event = try await core.createCalendarEvent(
    title: "Late session", startDate: "2026-05-22", endDate: "2026-05-23",
    startTime: "21:00", endTime: "00:00", allDay: false, location: nil, notes: nil)
  await store.refresh()
  let newStart = try localDate(on: "2026-05-22", hour: 20, minute: 0)
  let newEnd = try localDate(on: "2026-05-22", hour: 23, minute: 0)

  let ok = await store.rescheduleCalendarEvent(event, newStart: newStart, newEnd: newEnd)

  #expect(ok)
  #expect(store.errorMessage == nil)
  let moved = try #require(await core.getCalendarEvent(id: event.id))
  #expect(moved.startDate == "2026-05-22")
  #expect(moved.endDate == nil)
  #expect(moved.startTime == "20:00")
  #expect(moved.endTime == "23:00")
}

@MainActor
@Test
func mobileStoreRescheduleSkipsRecurringEvent() async throws {
  let core = try await makeSeededInMemoryCore()
  let store = MobileStore(core: core, todayString: { "2026-05-23" })
  await store.refresh()
  let recurring = CalendarTimelineEvent(
    id: "weekly", title: "Standup", source: "lorvex", editable: true,
    startDate: "2026-05-23", startTime: "09:00", endDate: nil, endTime: "09:30",
    allDay: false, location: nil, color: nil, eventType: "event",
    timezone: nil, isRecurring: true)
  var comps = DateComponents()
  comps.calendar = Calendar(identifier: .gregorian); comps.timeZone = .current
  comps.year = 2026; comps.month = 5; comps.day = 23; comps.hour = 11; comps.minute = 0
  let newStart = try #require(comps.date)
  comps.hour = 11; comps.minute = 30
  let newEnd = try #require(comps.date)

  let ok = await store.rescheduleCalendarEvent(recurring, newStart: newStart, newEnd: newEnd)
  #expect(ok == false)
  #expect(store.errorMessage == nil)
}

@MainActor
@Test("Review reflects a calendar edit and deletion before the Calendar tab has opened")
func reviewAgendaTracksEventEdits() async throws {
  let core = try makeInMemoryCore()
  let today = try #require(try await core.loadToday().logicalDay)
  let store = MobileStore(core: core, todayString: { today })
  let tomorrow = try #require(LorvexDateFormatters.ymdUTCAddingDays(today, days: 1))
  _ = try await core.createCalendarEvent(
    title: "Rehearsal", startDate: tomorrow, endDate: nil,
    startTime: "11:00", endTime: "12:00", allDay: false, location: nil, notes: nil)
  let event = try #require(await store.loadTomorrowAgenda()?.events.first)
  let dayRead = store.dayReviewReadKey
  #expect(store.calendarTimeline == nil)
  store.prepareCalendarDraft(for: event)
  store.calendarDraft.title = "Dress rehearsal"
  #expect(await store.updateCalendarEvent(event))
  #expect(dayRead != store.dayReviewReadKey)
  let edited = try #require(await store.loadTomorrowAgenda()?.events.first)
  #expect(edited.title == "Dress rehearsal")
  let weekRead = store.weekReviewReadKey
  #expect(await store.deleteCalendarEvent(edited))
  #expect(weekRead != store.weekReviewReadKey)
  #expect(await store.loadWeekAheadAgenda()?.isEmpty == true)
}
