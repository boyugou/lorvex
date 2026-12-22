import GRDB
import LorvexDomain
import LorvexStore
import XCTest

@testable import LorvexWorkflow

/// The reminders the next occurrence of a repeating task starts with.
extension LifecycleSpawnSuccessorTests {
  /// A deferral moves the reminders with the planned day. The next occurrence
  /// is back on its own day, and so are its reminders: the one still ahead when
  /// the task was deferred, the one that had already rung, and the one that
  /// rang on the day a first deferral had moved the task to.
  func testPostponedOccurrenceDoesNotDelayTheNextReminders() throws {
    let store = try freshStore()
    try seedTimezonePreference(store.writer, "UTC")
    try seedTask(
      store.writer,
      SeedTask(
        id: "late", dueDate: "2026-04-06", plannedDate: "2026-04-08", canonicalOccurrenceDate: "2026-04-06",
        recurrence: #"{"FREQ":"WEEKLY","INTERVAL":1}"#, recurrenceGroupId: "grp-late"))
    try store.writer.write { db in
      try db.execute(
        sql: "UPDATE tasks SET defer_count = 2, last_deferred_at = '2026-04-07T10:00:00.000Z' WHERE id = 'late'")
    }
    for (id, at) in [
      ("rang-on-its-day", "2026-04-06T07:00:00.000Z"), ("rang-after-one-deferral", "2026-04-07T09:00:00.000Z"),
      ("still-ahead", "2026-04-08T18:00:00.000Z"), ("day-before", "2026-04-07T20:00:00.000Z"),
    ] {
      try seedActiveReminder(store.writer, id: id, taskId: "late", reminderAt: at)
    }
    let result = try runCompletion(
      store, taskId: "late", now: "2026-04-08T12:00:00Z", version: "0000000000000_0000_0000000000000051")
    let reminders = try store.writer.read { db in
      try String.fetchAll(
        db, sql: "SELECT reminder_at FROM task_reminders WHERE task_id = ?1 ORDER BY reminder_at",
        arguments: [result.spawnedSuccessorId])
    }
    XCTAssertEqual(
      reminders.map { $0.prefix(16) },
      ["2026-04-12T20:00", "2026-04-13T07:00", "2026-04-13T09:00", "2026-04-13T18:00"])
  }

  /// A reminder the evening before has already passed when the task is
  /// completed later that evening. The next occurrence keeps it as one that
  /// rang, so the occurrences after it still ring.
  func testReminderAlreadyPastIsKeptForLaterOccurrences() throws {
    let store = try freshStore()
    try seedTimezonePreference(store.writer, "UTC")
    try seedTask(
      store.writer,
      SeedTask(
        id: "evening-before", dueDate: "2026-04-06", canonicalOccurrenceDate: "2026-04-06",
        recurrence: #"{"FREQ":"WEEKLY","INTERVAL":1}"#, recurrenceGroupId: "grp-evening"))
    try seedActiveReminder(
      store.writer, id: "evening", taskId: "evening-before", reminderAt: "2026-04-05T20:00:00.000Z")

    let second = try XCTUnwrap(
      runCompletion(
        store, taskId: "evening-before", now: "2026-04-12T21:00:00Z",
        version: "0000000000000_0000_0000000000000051"
      ).spawnedSuccessorId)
    XCTAssertEqual(try reminderStates(store, of: second), ["2026-04-12T20:00 delivered"])
    XCTAssertEqual(
      try store.writer.read {
        try TaskRepo.Reminders.getDueTaskReminders($0, now: "2026-04-12T21:00:00.000Z", limit: 10).rows.count
      }, 0)

    let third = try XCTUnwrap(
      runCompletion(
        store, taskId: second, now: "2026-04-13T09:00:00Z",
        version: "0000000000000_0000_0000000000000052"
      ).spawnedSuccessorId)
    XCTAssertEqual(try reminderStates(store, of: third), ["2026-04-19T20:00 pending"])
  }

  func testCompletingAgainAfterTheReminderPassedKeepsIt() throws {
    let store = try freshStore()
    try seedTimezonePreference(store.writer, "UTC")
    try seedTask(
      store.writer,
      SeedTask(
        id: "again", dueDate: "2026-04-06", canonicalOccurrenceDate: "2026-04-06",
        recurrence: #"{"FREQ":"WEEKLY","INTERVAL":1}"#, recurrenceGroupId: "grp-again"))
    try seedActiveReminder(
      store.writer, id: "evening", taskId: "again", reminderAt: "2026-04-05T20:00:00.000Z")
    let first = try runCompletion(
      store, taskId: "again", now: "2026-04-12T19:00:00Z", version: "0000000000000_0000_0000000000000051")
    _ = try runReopen(
      store, taskId: "again", oldStatus: .completed, now: "2026-04-12T19:30:00Z",
      version: "0000000000000_0000_0000000000000052")
    let second = try runCompletion(
      store, taskId: "again", now: "2026-04-12T21:00:00Z", version: "0000000000000_0000_0000000000000053")
    XCTAssertEqual(second.spawnedSuccessorId, first.spawnedSuccessorId)
    XCTAssertEqual(
      try reminderStates(store, of: XCTUnwrap(second.spawnedSuccessorId)),
      ["2026-04-12T20:00 delivered"])
  }

  /// The active reminders of a task, each as its minute and delivery state.
  private func reminderStates(_ store: LorvexStore, of taskId: String) throws -> [String] {
    try store.writer.read { db in
      try String.fetchAll(
        db,
        sql: """
          SELECT substr(r.reminder_at, 1, 16) || ' ' || COALESCE(d.delivery_state, 'pending')
          FROM task_reminders r LEFT JOIN task_reminder_delivery_state d ON d.reminder_id = r.id
          WHERE r.task_id = ?1 AND r.cancelled_at IS NULL AND r.dismissed_at IS NULL
          ORDER BY r.reminder_at
          """, arguments: [taskId])
    }
  }
}
