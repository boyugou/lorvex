import Foundation
import LorvexDomain
import XCTest

@testable import LorvexCore

/// Habits, events and memories a daily backup brings back as copies. ``DailyBackupTests``
/// covers tasks and what invalidates a selection.
final class BackupItemRecoveryTests: XCTestCase {
  private let day = "2026-11-23"
  private var directory: URL!
  private var core: SwiftLorvexCoreService!

  override func setUp() async throws {
    directory = FileManager.default.temporaryDirectory.appendingPathComponent(
      "lorvex-recovery-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    let schemaURL = URL(fileURLWithPath: #filePath)
      .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
      .deletingLastPathComponent().deletingLastPathComponent()
      .appendingPathComponent("schema/schema.sql")
    core = SwiftLorvexCoreService(
      databasePath: directory.appendingPathComponent("lorvex.sqlite").path,
      schemaSQL: try String(contentsOf: schemaURL, encoding: .utf8))
    _ = try await core.setPreference(key: "timezone", value: "America/Los_Angeles")
  }

  override func tearDown() async throws {
    core = nil
    try? FileManager.default.removeItem(at: directory)
  }

  private func backUp() async throws {
    let backup = try await core.writeDailyBackupIfDue(day: day, appVersion: nil, now: Date())
    guard case .written = backup else { return XCTFail("Expected a written backup, received \(backup)") }
  }

  /// Recovers the only missing item, twice, as a retry after a lost answer does.
  private func recoverOnlyItem(
    _ kind: LorvexRecoverableBackupItem.Kind, _ id: String
  ) async throws -> String {
    let missing = try await core.recoverableBackupItems(day: day)
    XCTAssertEqual(missing.map(\.id), [id])
    let item = try XCTUnwrap(missing.first)
    XCTAssertEqual(item.kind, kind)
    let request = LorvexBackupItemRecoveryRequest(item: item)
    let recovered = try await core.recoverBackupItem(request)
    let again = try await core.recoverBackupItem(request)
    XCTAssertTrue(recovered)
    XCTAssertTrue(again)
    XCTAssertNotEqual(request.copyID, id)
    return request.copyID
  }

  private func series(_ title: String) async throws -> CalendarTimelineEvent {
    try await core.createCalendarEvent(
      title: title, startDate: "2026-06-01", endDate: nil, startTime: "09:00", endTime: "09:30",
      allDay: false, location: "Room 1", notes: nil, recurrence: TaskRecurrenceRule(freq: .daily),
      timezone: "America/Los_Angeles", url: nil, color: nil, eventType: nil, personName: nil,
      attendees: nil)
  }

  private func week() async throws -> [String] {
    try await core.loadCalendarTimeline(from: "2026-06-01", to: "2026-06-07").events
      .map { "\($0.startDate) \($0.title)" }.sorted()
  }

  func testAHabitComesBackWithItsHistoryAndReminders() async throws {
    let habit = try await core.createHabit(
      name: "Read", cue: "After lunch", icon: "book", color: nil, targetCount: 2, cadence: .daily,
      milestoneTarget: 30, reminderTimes: ["08:00", "20:00"])
    _ = try await core.adjustHabitCompletion(id: habit.id, date: "2026-11-20", delta: 2)
    _ = try await core.adjustHabitCompletion(id: habit.id, date: "2026-11-21", delta: 1)
    _ = try await core.skipHabit(id: habit.id, date: "2026-11-22")
    try await backUp()
    let nothing = try await core.recoverableBackupItems(day: day)
    XCTAssertTrue(nothing.isEmpty)
    _ = try await core.deleteHabit(id: habit.id)

    let copyID = try await recoverOnlyItem(.habit, habit.id)
    let habits = try await core.loadHabits(date: "2026-11-23").habits
    XCTAssertEqual(habits.map(\.id), [copyID])
    let copy = try XCTUnwrap(habits.first)
    XCTAssertEqual(copy.name, "Read")
    XCTAssertEqual(copy.cue, "After lunch")
    XCTAssertEqual(copy.targetCount, 2)
    XCTAssertEqual(copy.milestoneTarget, 30)
    let history = try await core.getHabitCompletions(id: copyID, from: nil, to: nil, limit: 10)
    XCTAssertEqual(history.completions.map(\.completedDate), ["2026-11-21", "2026-11-20"])
    XCTAssertEqual(history.completions.map(\.value), [1, 2])
    let reminders = try await core.getHabitReminderPolicies(id: copyID)
    XCTAssertEqual(reminders.map(\.reminderTime).sorted(), ["08:00", "20:00"])
    let skippedDay = try await core.loadHabits(date: "2026-11-22").habits.first
    XCTAssertEqual(skippedDay?.isSkipped, true)
  }

  func testAnArchivedHabitThatWasDeletedComesBackActive() async throws {
    let habit = try await core.createHabit(name: "Stretch", cue: nil, targetCount: 1)
    _ = try await core.updateHabit(
      id: habit.id, name: nil, cue: .unset, color: nil, icon: nil, targetCount: nil, archived: true)
    try await backUp()
    _ = try await core.deleteHabit(id: habit.id)

    let copyID = try await recoverOnlyItem(.habit, habit.id)
    let habits = try await core.loadHabits(date: "2026-11-23").habits
    XCTAssertEqual(habits.map(\.id), [copyID])
  }

  func testAHabitWhoseNameIsUsedAgainComesBackBesideTheNewOne() async throws {
    let old = try await core.createHabit(name: "Read", cue: nil, targetCount: 1)
    _ = try await core.adjustHabitCompletion(id: old.id, date: "2026-11-20", delta: 1)
    try await backUp()
    _ = try await core.deleteHabit(id: old.id)
    let new = try await core.createHabit(name: "read", cue: nil, targetCount: 1)

    let copyID = try await recoverOnlyItem(.habit, old.id)
    let habits = try await core.loadHabits(date: "2026-11-23").habits
    XCTAssertEqual(Set(habits.map(\.id)), [new.id, copyID])
    XCTAssertEqual(habits.first { $0.id == copyID }?.name, "Read 2")
    let history = try await core.getHabitCompletions(id: copyID, from: nil, to: nil, limit: 10)
    XCTAssertEqual(history.completions.map(\.completedDate), ["2026-11-20"])
  }

  func testAnArchivedTaskIsListedWithoutABackupAndComesBackAsItWas() async throws {
    let list = try await core.createList(name: "Trip", description: nil)
    let kept = try await core.createTask(title: "Pack", notes: "")
    let first = try await core.createTask(title: "Book the ferry", notes: "Window seats")
    _ = try await core.moveTask(id: first.id, toListID: list.id)
    let second = try await core.createTask(title: "Renew passport", notes: "")
    let before = try await core.loadTask(id: first.id)
    _ = try await core.archiveTask(id: first.id)
    try await Task.sleep(for: .milliseconds(5))
    _ = try await core.archiveTask(id: second.id)

    var archived = try await core.archivedTasks()
    XCTAssertEqual(archived.map(\.id), [second.id, first.id], "the last one archived comes first")
    XCTAssertEqual(archived.map(\.title), ["Renew passport", "Book the ferry"])
    XCTAssertTrue(archived.allSatisfy { $0.archivedAt != nil })
    XCTAssertFalse(archived.contains { $0.id == kept.id })

    _ = try await core.unarchiveTask(id: first.id)
    archived = try await core.archivedTasks()
    XCTAssertEqual(archived.map(\.id), [second.id])
    let after = try await core.loadTask(id: first.id)
    XCTAssertNil(after.archivedAt)
    XCTAssertEqual(after.listID, before.listID)
    XCTAssertEqual(after.notes, before.notes)
  }

  /// Two devices made the habit, and sync keeps the older one.
  func testAHabitThatSyncMergedIsNotMissing() async throws {
    let older = try await core.createHabit(name: "Read", cue: nil, targetCount: 1)
    _ = try await core.updateHabit(
      id: older.id, name: nil, cue: .unset, color: nil, icon: nil, targetCount: nil, archived: true)
    let merged = try await core.createHabit(name: "Read", cue: nil, targetCount: 1)
    try await backUp()
    try core.withWrite { db, hlc, _ in
      try db.execute(sql: "DELETE FROM habits WHERE id = ?", arguments: [merged.id])
      try db.execute(
        sql: """
          INSERT INTO sync_entity_redirects (source_type, source_id, target_id, version, created_at)
          VALUES ('habit', ?, ?, ?, ?)
          """,
        arguments: [
          merged.id, older.id, hlc.nextVersionString(), SyncTimestampFormat.syncTimestampNow(),
        ])
    }
    let missing = try await core.recoverableBackupItems(day: day)
    XCTAssertTrue(missing.isEmpty)
  }

  private func deletedMemoryID() async throws -> String {
    let missing = try await core.recoverableBackupItems(day: day)
    return try XCTUnwrap(missing.first?.id)
  }

  func testAMemoryComesBackWithItsText() async throws {
    let text = "Runs before breakfast.\n\nNo meetings on Friday. "
    _ = try await core.upsertMemory(key: "work_hours", content: text)
    try await backUp()
    let nothing = try await core.recoverableBackupItems(day: day)
    XCTAssertTrue(nothing.isEmpty)
    _ = try await core.deleteMemory(key: "work_hours")

    let title = try await core.recoverableBackupItems(day: day).first?.title
    XCTAssertEqual(title, "Work hours")
    let copyID = try await recoverOnlyItem(.memory, deletedMemoryID())
    let entries = try await core.loadMemory().entries
    XCTAssertEqual(entries.map(\.key), ["work_hours"])
    XCTAssertEqual(entries.map(\.content), [text])
    let queued = try core.read { db in
      try Int.fetchOne(
        db, sql: "SELECT COUNT(*) FROM sync_outbox WHERE entity_type = 'memory' AND entity_id = ?",
        arguments: [copyID])
    }
    XCTAssertEqual(queued, 1, "the copy reaches the other devices")
  }

  func testAMemoryWhoseKeyIsUsedAgainComesBackBesideTheNewOne() async throws {
    _ = try await core.upsertMemory(key: "routines", content: "Runs before breakfast.")
    try await backUp()
    _ = try await core.deleteMemory(key: "routines")
    _ = try await core.upsertMemory(key: "routines", content: "Swims on Monday.")
    _ = try await core.upsertMemory(key: "routines 2", content: "Reads at night.")

    _ = try await recoverOnlyItem(.memory, deletedMemoryID())
    let entries = try await core.loadMemory().entries
    XCTAssertEqual(
      Dictionary(uniqueKeysWithValues: entries.map { ($0.key, $0.content) }),
      ["routines": "Swims on Monday.", "routines 2": "Reads at night.", "routines 3": "Runs before breakfast."])
  }

  func testNumberedRecoveryMakesRoomWithoutSplittingACharacter() async throws {
    let stem = String(repeating: "a", count: ValidationLimits.kvKeyMaxChars - 3)
    let key = stem + "🇨🇦X"
    XCTAssertEqual(key.unicodeScalars.count, ValidationLimits.kvKeyMaxChars)
    _ = try await core.upsertMemory(key: key, content: "Earlier notes")
    try await backUp()
    _ = try await core.deleteMemory(key: key)
    _ = try await core.upsertMemory(key: key, content: "New notes")
    _ = try await core.upsertMemory(key: stem + " 2", content: "Another copy")

    _ = try await recoverOnlyItem(.memory, deletedMemoryID())
    let entries = try await core.loadMemory().entries
    XCTAssertEqual(
      Dictionary(uniqueKeysWithValues: entries.map { ($0.key, $0.content) }),
      [key: "New notes", stem + " 2": "Another copy", stem + " 3": "Earlier notes"])
  }

  func testAMemoryWrittenAgainWithTheSameTextIsNotMissing() async throws {
    _ = try await core.upsertMemory(key: "routines", content: "Runs before breakfast.")
    try await backUp()
    _ = try await core.deleteMemory(key: "routines")
    _ = try await core.upsertMemory(key: "routines", content: "Runs before breakfast.")
    let missing = try await core.recoverableBackupItems(day: day)
    XCTAssertTrue(missing.isEmpty)
  }

  func testARecoveredItemIsOfferedAgainOnlyOnceItsCopyIsGone() async throws {
    let habit = try await core.createHabit(name: "Read", cue: nil, targetCount: 1)
    try await backUp()
    _ = try await core.deleteHabit(id: habit.id)
    let missing = try await core.recoverableBackupItems(day: day)
    let item = try XCTUnwrap(missing.first)

    let copyID = try await recoverOnlyItem(.habit, habit.id)
    let afterwards = try await core.recoverableBackupItems(day: day)
    XCTAssertTrue(afterwards.isEmpty)
    // The page of another window still shows the item.
    let secondCopy = try await core.recoverBackupItem(LorvexBackupItemRecoveryRequest(item: item))
    XCTAssertFalse(secondCopy)
    let habits = try await core.loadHabits(date: day).habits
    XCTAssertEqual(habits.map(\.id), [copyID])

    _ = try await core.deleteHabit(id: copyID)
    _ = try await recoverOnlyItem(.habit, habit.id)
  }

  func testARepeatingEventComesBackWithItsChangedAndCancelledDays() async throws {
    let event = try await series("Standup")
    _ = try await core.deleteScopedCalendarEvent(
      eventID: event.id, occurrenceDate: "2026-06-02", scope: "this_only")
    _ = try await core.editScopedCalendarEvent(
      eventID: event.id, occurrenceDate: "2026-06-04", scope: "this_only",
      updates: ScopedCalendarEventUpdates(title: "Demo"))
    let before = try await week()
    XCTAssertEqual(before.count, 6)
    try await backUp()
    _ = try await core.deleteScopedCalendarEvent(
      eventID: event.id, occurrenceDate: "2026-06-01", scope: "all_in_series")
    let emptied = try await week()
    XCTAssertTrue(emptied.isEmpty)

    let copyID = try await recoverOnlyItem(.event, event.id)
    let after = try await week()
    XCTAssertEqual(after, before)
    let copy = try await core.getCalendarEvent(id: copyID)
    XCTAssertEqual(copy?.location, "Room 1")
  }

  func testEachPartOfASplitEventComesBackAlone() async throws {
    let event = try await series("Standup")
    let split = try await core.editScopedCalendarEvent(
      eventID: event.id, occurrenceDate: "2026-06-04", scope: "this_and_following",
      updates: ScopedCalendarEventUpdates(title: "Retro"))
    let later = try XCTUnwrap(split.replacementEvent)
    let before = try await week()
    XCTAssertEqual(before.filter { $0.hasSuffix("Standup") }.count, 3)
    XCTAssertEqual(before.filter { $0.hasSuffix("Retro") }.count, 4)
    try await backUp()

    // The part before the split ends where the part still there begins.
    _ = try await core.deleteScopedCalendarEvent(
      eventID: event.id, occurrenceDate: "2026-06-01", scope: "all_in_series")
    let laterOnly = try await week()
    XCTAssertEqual(laterOnly.count, 4)
    let firstCopyID = try await recoverOnlyItem(.event, event.id)
    let restoredFirst = try await week()
    XCTAssertEqual(restoredFirst, before)

    // And the later part comes back beside it.
    _ = try await core.deleteScopedCalendarEvent(
      eventID: later.id, occurrenceDate: "2026-06-04", scope: "all_in_series")
    let missing = try await core.recoverableBackupItems(day: day)
    XCTAssertEqual(missing.map(\.title), ["Retro"])
    XCTAssertEqual(missing.map(\.day), ["2026-06-04"])
    let retro = try XCTUnwrap(missing.first)
    let recovered = try await core.recoverBackupItem(LorvexBackupItemRecoveryRequest(item: retro))
    XCTAssertTrue(recovered)
    let restoredBoth = try await week()
    XCTAssertEqual(restoredBoth, before)
    let first = try await core.getCalendarEvent(id: firstCopyID)
    XCTAssertEqual(first?.title, "Standup")
  }

  /// The copy ends where a part that is still there begins, also when the backup is older than the split.
  func testAnEventSplitAfterTheBackupComesBackBesideItsLaterPart() async throws {
    let event = try await series("Standup")
    try await backUp()
    _ = try await core.editScopedCalendarEvent(
      eventID: event.id, occurrenceDate: "2026-06-04", scope: "this_and_following",
      updates: ScopedCalendarEventUpdates(title: "Retro"))
    let before = try await week()
    _ = try await core.deleteScopedCalendarEvent(
      eventID: event.id, occurrenceDate: "2026-06-01", scope: "all_in_series")

    _ = try await recoverOnlyItem(.event, event.id)
    let after = try await week()
    XCTAssertEqual(after, before)
  }

  /// A later part can begin before the day it took over, where it does not show.
  func testALaterPartMovedToAnEarlierDayShowsOnlyItsOwnDays() async throws {
    let event = try await series("Standup")
    let split = try await core.editScopedCalendarEvent(
      eventID: event.id, occurrenceDate: "2026-06-04", scope: "this_and_following",
      updates: ScopedCalendarEventUpdates(title: "Retro", startDate: "2026-06-02"))
    let later = try XCTUnwrap(split.replacementEvent)
    let before = try await week()
    XCTAssertEqual(before.count, 7)
    try await backUp()
    _ = try await core.deleteScopedCalendarEvent(
      eventID: later.id, occurrenceDate: "2026-06-04", scope: "all_in_series")

    let missing = try await core.recoverableBackupItems(day: day)
    XCTAssertEqual(missing.map(\.day), ["2026-06-04"])
    _ = try await recoverOnlyItem(.event, later.id)
    let after = try await week()
    XCTAssertEqual(after, before)
  }

  /// A later part that stopped repeating holds the day it took over, wherever it moved.
  func testALaterPartThatStoppedRepeatingComesBackOnTheDayItMovedTo() async throws {
    let event = try await series("Standup")
    let split = try await core.editScopedCalendarEvent(
      eventID: event.id, occurrenceDate: "2026-06-03", scope: "this_and_following",
      updates: ScopedCalendarEventUpdates(title: "Offsite"))
    let later = try XCTUnwrap(split.replacementEvent)
    _ = try await core.editScopedCalendarEvent(
      eventID: later.id, occurrenceDate: "2026-06-05", scope: "this_and_following",
      updates: ScopedCalendarEventUpdates(title: "Retro"))
    _ = try await core.editScopedCalendarEvent(
      eventID: later.id, occurrenceDate: "2026-06-03", scope: "all_in_series",
      updates: ScopedCalendarEventUpdates(startDate: "2026-06-06", recurrence: .clear))
    let before = try await week()
    XCTAssertEqual(before.filter { $0.hasSuffix("Offsite") }, ["2026-06-06 Offsite"])
    try await backUp()
    _ = try await core.deleteScopedCalendarEvent(
      eventID: later.id, occurrenceDate: "2026-06-03", scope: "all_in_series")

    let missing = try await core.recoverableBackupItems(day: day)
    XCTAssertEqual(missing.map(\.day), ["2026-06-06"])
    _ = try await recoverOnlyItem(.event, later.id)
    let after = try await week()
    XCTAssertEqual(after, before)
  }

  /// Los Angeles skips 02:30 on 14 March 2027. The day keeps the time of its series.
  func testAChangedDayAtATimeTheClockSkipsComesBack() async throws {
    let event = try await core.createCalendarEvent(
      title: "Night shift", startDate: "2027-03-12", endDate: nil, startTime: "02:30", endTime: "04:00",
      allDay: false, location: nil, notes: nil, recurrence: TaskRecurrenceRule(freq: .daily),
      timezone: "America/Los_Angeles", url: nil, color: nil, eventType: nil, personName: nil,
      attendees: nil)
    _ = try await core.editScopedCalendarEvent(
      eventID: event.id, occurrenceDate: "2027-03-14", scope: "this_only",
      updates: ScopedCalendarEventUpdates(title: "Short night"))
    try await backUp()
    _ = try await core.deleteScopedCalendarEvent(
      eventID: event.id, occurrenceDate: "2027-03-12", scope: "all_in_series")

    _ = try await recoverOnlyItem(.event, event.id)
    let titles = try await core.loadCalendarTimeline(from: "2027-03-13", to: "2027-03-15").events
      .sorted { $0.startDate < $1.startDate }.map(\.title)
    XCTAssertEqual(titles, ["Night shift", "Short night", "Night shift"])
  }
}
