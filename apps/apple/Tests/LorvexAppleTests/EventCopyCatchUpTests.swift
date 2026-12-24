import Foundation
import GRDB
import LorvexDomain
import Testing

@testable import LorvexApple
@testable import LorvexCore

// The copies in Apple Calendar follow changes the app's own window did not
// make: by the assistant, a shortcut or another device. Each test changes the
// stored events directly, as those do, and then runs one pass.

private struct CopiedCalendar {
  let core: SwiftLorvexCoreService
  let access = FakeEventKitAccess()
  let coordinator: EventKitCoordinator

  init(enabled: @escaping @Sendable () async -> Bool = { true }) async throws {
    core = try SwiftLorvexCoreService.inMemory()
    _ = try await core.setPreference(key: "timezone", value: "UTC")
    coordinator = EventKitCoordinator(
      access: access, provider: core, loadAccessMode: { .busyOnly }, isEnabled: enabled)
  }

  @discardableResult
  func pass(at now: Date = Date()) async throws -> EventCopyCatchUpReport {
    let report = await coordinator.catchUpEventCopies(now: now)
    if let error = report.error { throw error }
    return report
  }

  func addEvent(
    _ title: String = "Dentist", on day: String = day(3), repeats: TaskRecurrenceRule? = nil,
    notes: String? = nil
  ) async throws -> CalendarTimelineEvent {
    try await core.createCalendarEvent(
      title: title, startDate: day, endDate: nil, startTime: "09:00", endTime: "10:00",
      allDay: false, location: nil, notes: notes, recurrence: repeats, timezone: "UTC",
      url: nil, color: nil, eventType: nil, personName: nil, attendees: nil)
  }

  /// Makes the stored version of `id` one another device wrote.
  func writtenElsewhere(_ id: String) throws {
    try core.write { db in
      try db.execute(
        sql: "UPDATE calendar_events SET version = substr(version, 1, 19) || 'ffffffffffffffff' WHERE id = ?",
        arguments: [id])
    }
  }

  /// Makes every stored version, also that of a cancelled day, one another device wrote.
  func everythingWrittenElsewhere() throws {
    try core.write { db in
      try db.execute(
        sql: "UPDATE calendar_events SET version = substr(version, 1, 19) || 'ffffffffffffffff'")
    }
  }

  func retitle(_ id: String, _ title: String) async throws {
    _ = try await core.updateCalendarEvent(
      id: id, title: title, startDate: nil, endDate: nil, startTime: nil, endTime: nil,
      allDay: nil, location: nil, notes: nil)
  }

  func edit(
    _ id: String, on day: String, _ scope: CalendarEventEditScope, _ updates: ScopedCalendarEventUpdates
  ) async throws -> CalendarTimelineEvent {
    let result = try await core.editScopedCalendarEvent(
      eventID: id, occurrenceDate: day, scope: scope.rawValue, updates: updates)
    return try #require(result.replacementEvent)
  }

  var created: [String] { get async { await access.creations.map(\.lorvexID) } }
  var updated: [String] { get async { await access.recordedWrites().map(\.lorvexID) } }
  var skipped: [String] {
    get async {
      await access.recordedOccurrenceRemovals().map {
        LorvexDateFormatters.ymdUTC.string(from: $0.occurrenceDate)
      }
    }
  }
}

private func day(_ offset: Int) -> String {
  LorvexDateFormatters.ymdUTC.string(from: Date().addingTimeInterval(Double(offset) * 86400))
}

private let everyDay = TaskRecurrenceRule(freq: .daily)

@Test func theFirstPassOnlyRecordsTheEvents() async throws {
  let calendar = try await CopiedCalendar()
  let event = try await calendar.addEvent()
  try await calendar.pass()
  #expect(await calendar.created.isEmpty)

  // Without a copy, a later change writes none.
  try await calendar.retitle(event.id, "Dentist, downtown")
  try await calendar.pass()
  #expect(await calendar.created.isEmpty)
  #expect(await calendar.updated.isEmpty)
}

@Test func anEventAddedOutsideTheWindowGetsACopy() async throws {
  let calendar = try await CopiedCalendar()
  try await calendar.pass()
  let event = try await calendar.addEvent(notes: "Bring the X-rays")
  let report = try await calendar.pass()

  let creation = try #require(await calendar.access.creations.first)
  #expect(report.written == 1)
  #expect(creation.lorvexID == event.id)
  #expect(creation.export.title == "Dentist")
  #expect(creation.export.notes == "Bring the X-rays")
  #expect(creation.target == .lorvexDefault)

  let again = try await calendar.pass()
  #expect(again.written == 0)
  #expect(await calendar.access.creations.count == 1)
}

@Test func anEventAddedOnAnotherDeviceGetsNoCopy() async throws {
  let calendar = try await CopiedCalendar()
  try await calendar.pass()
  let event = try await calendar.addEvent()
  try calendar.writtenElsewhere(event.id)
  try await calendar.pass()
  #expect(await calendar.created.isEmpty)
}

@Test func aCopyFollowsAMoveAndKeepsNotesEditedInCalendar() async throws {
  let calendar = try await CopiedCalendar()
  let event = try await calendar.addEvent()
  try await calendar.pass()
  await calendar.access.setCopies([event.id])

  _ = try await calendar.core.updateCalendarEvent(
    id: event.id, title: nil, startDate: day(5), endDate: day(5), startTime: "14:00",
    endTime: "15:00", allDay: nil, location: nil, notes: nil)
  try calendar.writtenElsewhere(event.id)
  try await calendar.pass()

  #expect(await calendar.updated == [event.id])
  #expect(await calendar.access.recordedWriteTargets() == [.keepExisting])
  #expect(await calendar.access.recordedWriteNotesPatches() == [.preserve])

  _ = try await calendar.core.updateCalendarEvent(
    id: event.id, title: nil, startDate: nil, endDate: nil, startTime: nil, endTime: nil,
    allDay: nil, location: nil, notes: "Second floor")
  try await calendar.pass()
  #expect(await calendar.access.recordedWriteNotesPatches().last == .replace("Second floor"))
}

@Test func aDeletedEventTakesItsCopyWithIt() async throws {
  let calendar = try await CopiedCalendar()
  let copied = try await calendar.addEvent("Dentist")
  let uncopied = try await calendar.addEvent("Lunch")
  try await calendar.pass()
  await calendar.access.setCopies([copied.id])

  try await calendar.core.deleteCalendarEvent(id: copied.id)
  try await calendar.core.deleteCalendarEvent(id: uncopied.id)
  let report = try await calendar.pass()
  #expect(report.removed == 1)
  #expect(await calendar.access.recordedDeletes() == [copied.id])

  try await calendar.pass()
  #expect(await calendar.access.recordedDeletes() == [copied.id])
}

@Test func anEventThatIsOnlyMissingKeepsItsCopy() async throws {
  let calendar = try await CopiedCalendar()
  let event = try await calendar.addEvent()
  try await calendar.pass()
  await calendar.access.setCopies([event.id])
  try calendar.core.write { db in
    try db.execute(sql: "DELETE FROM calendar_events WHERE id = ?", arguments: [event.id])
  }
  try await calendar.pass()
  #expect(await calendar.access.recordedDeletes().isEmpty)
}

@Test func aCopyAPersonDeletedStaysDeleted() async throws {
  let calendar = try await CopiedCalendar()
  try await calendar.pass()
  let event = try await calendar.addEvent()
  try await calendar.pass()
  await calendar.access.setCopies([])
  for title in ["One", "Two"] {
    try await calendar.retitle(event.id, title)
    try await calendar.pass()
  }
  #expect(await calendar.created == [event.id])
  #expect(await calendar.updated.isEmpty)
  // Once it is known to be gone, it is not searched for again.
  #expect(await calendar.access.copySearches.count == 2)
}

@Test func aCancelledOccurrenceLeavesTheCopyAndCanReturn() async throws {
  let calendar = try await CopiedCalendar()
  try await calendar.pass()
  let series = try await calendar.addEvent("Standup", repeats: everyDay)
  try await calendar.pass()

  _ = try await calendar.core.addCalendarEventException(eventID: series.id, date: day(5))
  try await calendar.pass()
  #expect(await calendar.skipped == [day(5)])
  #expect(await calendar.updated.isEmpty)

  _ = try await calendar.core.addCalendarEventException(eventID: series.id, date: day(6))
  try await calendar.pass()
  #expect(await calendar.skipped == [day(5), day(6)])

  // Calendar cannot give a day back, so the copy is written anew. What a person
  // wrote in its notes stays.
  _ = try await calendar.core.removeCalendarEventException(eventID: series.id, date: day(5))
  try await calendar.pass()
  #expect(await calendar.access.rewrites.map(\.lorvexID) == [series.id])
  #expect(await calendar.access.rewrites.map(\.notes) == [.preserve])
  #expect(await calendar.access.recordedDeletes().isEmpty)
  #expect(await calendar.created == [series.id])
  #expect(await calendar.access.skippedCopyDays[series.id] == [day(6)])

  try await calendar.pass()
  #expect(await calendar.access.rewrites.count == 1)
}

@Test func aCopyWrittenAnewLeavesOutDaysCancelledLongAgo() async throws {
  let calendar = try await CopiedCalendar()
  let series = try await calendar.addEvent("Standup", on: day(-90), repeats: everyDay)
  for offset in [-60, 5] {
    _ = try await calendar.core.addCalendarEventException(eventID: series.id, date: day(offset))
  }
  try await calendar.pass()
  await calendar.access.setCopies([series.id])
  await calendar.access.setSkippedCopyDays([day(-60), day(5)], of: series.id)

  _ = try await calendar.core.removeCalendarEventException(eventID: series.id, date: day(5))
  try await calendar.pass()
  #expect(await calendar.access.rewrites.count == 1)
  #expect(await calendar.access.skippedCopyDays[series.id] == [day(-60)])
}

@Test func aDayGivenBackElsewhereWaitsAndIsNotGivenBackTwice() async throws {
  let calendar = try await CopiedCalendar()
  try await calendar.pass()
  let series = try await calendar.addEvent("Standup", repeats: everyDay)
  _ = try await calendar.core.addCalendarEventException(eventID: series.id, date: day(5))
  try await calendar.pass()
  _ = try await calendar.core.removeCalendarEventException(eventID: series.id, date: day(5))
  try calendar.everythingWrittenElsewhere()

  let start = Date()
  let turn = Double(try calendar.core.eventCopyPlan().turn + 1) * EventKitCoordinator.turnLength
  #expect(try await calendar.pass(at: start).retryAfter == turn)
  #expect(await calendar.access.rewrites.isEmpty)

  // Another Mac wrote the copy anew before this one's turn.
  await calendar.access.setSkippedCopyDays([], of: series.id)
  #expect(try await calendar.pass(at: start.addingTimeInterval(turn)).retryAfter == nil)
  #expect(await calendar.access.rewrites.isEmpty)
}

@Test func aDayGivenBackElsewhereIsWrittenOnThisMacsTurn() async throws {
  let calendar = try await CopiedCalendar()
  try await calendar.pass()
  let series = try await calendar.addEvent("Standup", repeats: everyDay)
  _ = try await calendar.core.addCalendarEventException(eventID: series.id, date: day(5))
  try await calendar.pass()
  _ = try await calendar.core.removeCalendarEventException(eventID: series.id, date: day(5))
  try calendar.everythingWrittenElsewhere()
  let start = Date()
  try await calendar.pass(at: start)
  let turn = start.addingTimeInterval(9 * EventKitCoordinator.turnLength)
  let written = try await calendar.pass(at: turn)
  #expect(await calendar.access.rewrites.count == 1)

  // A Mac with the same turn may have written it too, so the next passes look.
  #expect(written.retryAfter == EventKitCoordinator.turnLength)
  #expect(await calendar.access.extraCopyChecks.isEmpty)
  let last = try await calendar.pass(at: turn.addingTimeInterval(4 * EventKitCoordinator.turnLength))
  #expect(await calendar.access.extraCopyChecks.map { Array($0.keys) } == [[series.id]])
  #expect(last.retryAfter == nil)
}

@Test func anExtraCopyThatCannotBeRemovedDoesNotStopTheOthers() async throws {
  let calendar = try await CopiedCalendar()
  try await calendar.pass()
  let series = try await calendar.addEvent("Standup", repeats: everyDay)
  _ = try await calendar.core.addCalendarEventException(eventID: series.id, date: day(5))
  try await calendar.pass()
  _ = try await calendar.core.removeCalendarEventException(eventID: series.id, date: day(5))
  try calendar.everythingWrittenElsewhere()
  let start = Date()
  try await calendar.pass(at: start)
  let turn = start.addingTimeInterval(9 * EventKitCoordinator.turnLength)
  try await calendar.pass(at: turn)
  #expect(await calendar.access.rewrites.count == 1)

  await calendar.access.refuseRemovingExtraCopies()
  let event = try await calendar.addEvent()
  let refused = await calendar.coordinator.catchUpEventCopies(
    now: turn.addingTimeInterval(EventKitCoordinator.turnLength))
  #expect(refused.error != nil)
  #expect(refused.written == 1)
  #expect(await calendar.created.contains(event.id))

  // After four turns the copy is left as it is.
  let last = await calendar.coordinator.catchUpEventCopies(
    now: turn.addingTimeInterval(4 * EventKitCoordinator.turnLength))
  #expect(last.retryAfter == nil)
  #expect(try await calendar.pass(at: turn.addingTimeInterval(5 * EventKitCoordinator.turnLength)).retryAfter == nil)
}

@MainActor
@Test func anEditOfAllEventsInTheWindowGivesAMovedDayBack() async throws {
  let calendar = try await CopiedCalendar()
  try await calendar.pass()
  let series = try await calendar.addEvent("Standup", repeats: everyDay)
  try await calendar.pass()
  _ = try await calendar.edit(
    series.id, on: day(5), .thisEvent, ScopedCalendarEventUpdates(startTime: "16:00", endTime: "17:00"))
  try await calendar.pass()
  #expect(await calendar.access.skippedCopyDays[series.id] == [day(5)])

  // The window writes the copy of the whole series itself.
  let edited = try await calendar.edit(
    series.id, on: day(4), .allEvents, ScopedCalendarEventUpdates(startTime: "11:00", endTime: "12:00"))
  let export = try #require(CalendarEventExport(event: edited, notes: nil))
  _ = try await calendar.coordinator.writeBack(
    taskID: nil, existingKey: nil, lorvexEventID: series.id, title: export.title,
    start: export.startDate, end: export.endDate, isAllDay: false, location: nil, notes: nil,
    recurrence: export.recurrence)
  try await calendar.pass()
  #expect(await calendar.access.rewrites.map(\.lorvexID) == [series.id])
  #expect(await calendar.access.skippedCopyDays[series.id] == [])
}

@Test(arguments: [true, false])
func anOldEventWithANewDayTakesItsCopyAlong(fromThisMac: Bool) async throws {
  let calendar = try await CopiedCalendar()
  let event = try await calendar.addEvent(on: day(-45))
  try calendar.core.write { db in
    try db.execute(
      sql: "UPDATE calendar_events SET created_at = ? WHERE id = ?",
      arguments: ["\(day(-60))T09:00:00.000Z", event.id])
  }
  try await calendar.pass()
  await calendar.access.setCopies([event.id])
  await calendar.access.setFoundCopyDays([event.id: day(-45)])

  _ = try await calendar.core.updateCalendarEvent(
    id: event.id, title: nil, startDate: day(5), endDate: day(5), startTime: nil, endTime: nil,
    allDay: nil, location: nil, notes: nil)
  if !fromThisMac { try calendar.writtenElsewhere(event.id) }
  try await calendar.pass()
  #expect(await calendar.created.isEmpty)
  #expect(await calendar.updated == [event.id])
  #expect(await calendar.access.recordedWriteNotesPatches() == [.preserve])
  #expect(await calendar.access.writePreviousDays.first?.contains(day(-45)) == true)
}

/// iCloud is still downloading while this Mac records the events for the first time, and a person
/// renamed the copy in Apple Calendar.
@Test func anOlderEventThatArrivesLateLeavesItsCopyAlone() async throws {
  let calendar = try await CopiedCalendar()
  try await calendar.pass()
  let series = try await calendar.addEvent("Standup", on: day(-50), repeats: everyDay)
  let single = try await calendar.addEvent(on: day(5))
  try calendar.core.write { db in
    try db.execute(sql: "UPDATE calendar_events SET created_at = ?", arguments: ["\(day(-60))T09:00:00.000Z"])
  }
  for id in [series.id, single.id] { try calendar.writtenElsewhere(id) }
  await calendar.access.setCopies([series.id, single.id])
  await calendar.access.setFoundCopyDays([series.id: day(-50), single.id: day(5)])
  await calendar.access.setLastCopyDays([series.id: day(900)])

  try await calendar.pass()
  #expect(await calendar.updated.isEmpty)
  #expect(await calendar.created.isEmpty)
  #expect(await calendar.access.rewrites.isEmpty)
  #expect(try calendar.core.eventCopyPlan().changes.isEmpty)
}

@Test func aMovedOccurrenceIsCopiedBeforeTheSeriesLosesItsDay() async throws {
  let calendar = try await CopiedCalendar()
  try await calendar.pass()
  let series = try await calendar.addEvent("Standup", repeats: everyDay)
  try await calendar.pass()
  let moved = try await calendar.edit(
    series.id, on: day(5), .thisEvent, ScopedCalendarEventUpdates(startTime: "16:00", endTime: "17:00"))

  await calendar.access.setUpsertError(.noWritableSource)
  _ = await calendar.coordinator.catchUpEventCopies()
  #expect(await calendar.skipped.isEmpty)

  await calendar.access.setUpsertError(nil)
  try await calendar.pass()
  #expect(await calendar.created == [series.id, moved.id])
  #expect(await calendar.skipped == [day(5)])
}

@Test func aMovedOccurrenceOfAnUncopiedSeriesGetsNoCopy() async throws {
  let calendar = try await CopiedCalendar()
  let series = try await calendar.addEvent("Standup", repeats: everyDay)
  try await calendar.pass()
  _ = try await calendar.edit(
    series.id, on: day(5), .thisEvent, ScopedCalendarEventUpdates(title: "Longer standup"))
  try await calendar.pass()
  #expect(await calendar.created.isEmpty)
  #expect(await calendar.skipped.isEmpty)
}

@Test func aLaterPartIsCopiedWhereTheSeriesIsBeforeTheSeriesEnds() async throws {
  let calendar = try await CopiedCalendar()
  try await calendar.pass()
  let series = try await calendar.addEvent("Standup", repeats: everyDay)
  try await calendar.pass()
  await calendar.access.setLorvexEventCalendarID("work")

  let later = try await calendar.edit(
    series.id, on: day(10), .thisAndFollowing, ScopedCalendarEventUpdates(startTime: "08:00", endTime: "09:00"))
  try await calendar.pass()

  #expect(await calendar.created == [series.id, later.id])
  #expect(await calendar.access.creations.last?.target == .calendar(id: "work"))
  #expect(await calendar.updated == [series.id])
  let rule = try #require(await calendar.access.recordedWriteRecurrences().last ?? nil)
  #expect(rule.contains(day(9)))
}

@Test func aPartSplitOffElsewhereWaitsForThisMacsTurn() async throws {
  let calendar = try await CopiedCalendar()
  try await calendar.pass()
  let series = try await calendar.addEvent("Standup", repeats: everyDay)
  try await calendar.pass()
  let moved = try await calendar.edit(
    series.id, on: day(5), .thisEvent, ScopedCalendarEventUpdates(startTime: "16:00", endTime: "17:00"))
  try calendar.writtenElsewhere(moved.id)

  let start = Date()
  // The first turn waits too, as the device that made the change does not.
  let turn = Double(try calendar.core.eventCopyPlan().turn + 1)
  let first = try await calendar.pass(at: start)
  #expect(first.retryAfter == turn * EventKitCoordinator.turnLength)
  #expect(await calendar.created == [series.id])
  #expect(await calendar.skipped.isEmpty)
  try await calendar.pass(at: start.addingTimeInterval(turn * EventKitCoordinator.turnLength))
  #expect(await calendar.created == [series.id, moved.id])
  #expect(await calendar.skipped == [day(5)])
}

@Test func anEditThatWroteItsOwnCopyLeavesNothingToDo() async throws {
  let calendar = try await CopiedCalendar()
  try await calendar.pass()
  let event = try await calendar.addEvent()
  let export = try #require(CalendarEventExport(event: event, notes: nil))
  _ = try await calendar.coordinator.writeBack(
    taskID: nil, existingKey: nil, lorvexEventID: event.id, title: export.title,
    start: export.startDate, end: export.endDate, isAllDay: false, location: nil, notes: nil)
  let report = try await calendar.pass()
  #expect(report.written == 0)
  #expect(await calendar.created.isEmpty)

  try await calendar.core.deleteCalendarEvent(id: event.id)
  try await calendar.coordinator.removeWriteBack(taskID: nil, lorvexEventID: event.id)
  #expect(try await calendar.pass().removed == 0)
}

@Test func turningSyncOffStartsTheRecordOver() async throws {
  let enabled = Toggle()
  let calendar = try await CopiedCalendar(enabled: { await enabled.value })
  try await calendar.pass()
  await enabled.set(false)
  try await calendar.pass()
  _ = try await calendar.addEvent()
  await enabled.set(true)
  try await calendar.pass()
  #expect(await calendar.created.isEmpty)
}

@Test func withoutCalendarAccessTheChangeIsKeptForLater() async throws {
  let calendar = try await CopiedCalendar()
  try await calendar.pass()
  let event = try await calendar.addEvent()
  await calendar.access.setReadAccessGranted(false)
  try await calendar.pass()
  #expect(await calendar.created.isEmpty)
  await calendar.access.setReadAccessGranted(true)
  try await calendar.pass()
  #expect(await calendar.created == [event.id])
}

private actor Toggle {
  var value = true
  func set(_ new: Bool) { value = new }
}

@MainActor
@Test func aPassWaitsForAnEditThatWritesItsOwnCopies() async throws {
  let calendar = try await CopiedCalendar()
  try await calendar.pass()
  let event = try await calendar.addEvent()
  let store = AppStore(core: calendar.core, eventKitCoordinator: calendar.coordinator)
  await store.writingOwnCopies { await store.catchUpEventCopies() }
  #expect(await calendar.created.isEmpty)
  await store.catchUpEventCopies()
  #expect(await calendar.created == [event.id])
  #expect(store.lastCalendarExportReport.eventCount == 1)
}

@MainActor
@Test func aRetryDoesNotPutOffAPassThatFollowsAChange() async throws {
  let calendar = try await CopiedCalendar()
  try await calendar.pass()
  let series = try await calendar.addEvent("Standup", repeats: everyDay)
  _ = try await calendar.core.addCalendarEventException(eventID: series.id, date: day(5))
  try await calendar.pass()
  _ = try await calendar.core.removeCalendarEventException(eventID: series.id, date: day(5))
  try calendar.everythingWrittenElsewhere()

  let store = AppStore(core: calendar.core, eventKitCoordinator: calendar.coordinator)
  store.lifetimeObserverTasks = [Task {}]
  store.scheduleEventCopyCatchUp(after: .seconds(300))
  let waiting = try #require(store.eventCopyCatchUpTask)
  await store.catchUpEventCopies()
  #expect(!waiting.isCancelled)
  waiting.cancel()

  // With no pass waiting, the retry is scheduled.
  store.eventCopyCatchUpTask = nil
  await store.catchUpEventCopies()
  let retry = try #require(store.eventCopyCatchUpTask)
  retry.cancel()
}

/// What comparing a full calendar costs after a change that left it as it was.
/// Runs only with `LORVEX_BENCH=1`.
@Test(.enabled(if: ProcessInfo.processInfo.environment["LORVEX_BENCH"] == "1"))
func benchmarkComparingAFullCalendar() async throws {
  let calendar = try await CopiedCalendar()
  let event = try await calendar.addEvent()
  let series = try await calendar.addEvent("Standup", repeats: everyDay)
  try await calendar.core.write { db in
    for (id, count) in [(event.id, 1900), (series.id, 100)] {
      let row = try #require(
        try Row.fetchOne(db, sql: "SELECT * FROM calendar_events WHERE id = ?", arguments: [id]))
      // `table_info` leaves out generated columns, which cannot be written.
      let columns = try String.fetchAll(db, sql: "SELECT name FROM pragma_table_info('calendar_events')")
      let sql =
        "INSERT INTO calendar_events (\(columns.joined(separator: ","))) VALUES (\(columns.map { _ in "?" }.joined(separator: ",")))"
      for _ in 0..<count {
        let values = columns.map { column -> (any DatabaseValueConvertible)? in
          column == "id" ? EntityID.newEntityIDString() : row[column] as DatabaseValue
        }
        try db.execute(sql: sql, arguments: StatementArguments(values))
      }
    }
  }
  _ = try calendar.core.eventCopyPlan()
  let start = Date()
  for _ in 0..<10 { #expect(try calendar.core.eventCopyPlan().changes.isEmpty) }
  print("[BENCH] eventCopyPlan of 2,002 events: \(Date().timeIntervalSince(start) * 100) ms")
}
