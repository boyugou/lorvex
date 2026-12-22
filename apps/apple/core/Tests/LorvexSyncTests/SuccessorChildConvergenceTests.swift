import GRDB
import LorvexDomain
import LorvexWorkflow
import XCTest

@testable import LorvexStore
@testable import LorvexSync

/// Two devices complete the same occurrence before they sync. Both make the
/// same next task, so its checklist items and reminders are the same too.
final class SuccessorChildConvergenceTests: XCTestCase {
  private static let parentId = "00000000-0000-7000-8000-000000000bc1"
  private static let itemId = "00000000-0000-7000-8000-000000000bc2"
  private static let reminderId = "00000000-0000-7000-8000-000000000bc3"
  private static let groupId = "00000000-0000-7000-8000-000000000bc4"

  private func deviceWithRepeatingTask() throws -> LorvexStore {
    let store = try SyncTestSupport.freshStore()
    try store.writer.write { db in
      try db.execute(
        sql: """
          INSERT INTO preferences (key, value, version, updated_at)
          VALUES ('timezone', '"UTC"', '0000000000000_0000_0000000000000000', '2026-01-01T00:00:00.000Z')
          """)
      try db.execute(
        sql: """
          INSERT INTO tasks (id, title, status, list_id, due_date, canonical_occurrence_date, recurrence,
            recurrence_group_id, version, created_at, updated_at)
          VALUES (?, 'Water the plants', 'open', 'inbox', '2026-03-16', '2026-03-16',
            '{"FREQ":"WEEKLY","INTERVAL":1}', ?, '0000000000000_0000_0000000000000abc',
            '2026-03-10T00:00:00.000Z', '2026-03-10T00:00:00.000Z')
          """, arguments: [Self.parentId, Self.groupId])
      try db.execute(
        sql: """
          INSERT INTO task_checklist_items (id, task_id, position, text, version, created_at, updated_at)
          VALUES (?, ?, 0, 'Balcony', '0000000000000_0000_0000000000000abc',
            '2026-03-10T00:00:00.000Z', '2026-03-10T00:00:00.000Z')
          """, arguments: [Self.itemId, Self.parentId])
      try db.execute(
        sql: """
          INSERT INTO task_reminders (id, task_id, reminder_at, version, created_at)
          VALUES (?, ?, '2026-03-16T09:00:00.000Z', '0000000000000_0000_0000000000000abc',
            '2026-03-10T00:00:00.000Z')
          """, arguments: [Self.reminderId, Self.parentId])
    }
    return store
  }

  func testCompletingOnTwoDevicesMakesTheSameChildren() throws {
    var children: [[String]] = []
    for (now, version) in [
      ("2026-03-16T10:00:00.000Z", "1711000000000_0000_dec0000a00000001"),
      ("2026-03-16T18:00:00.000Z", "1711400000000_0000_dec0000b00000002"),
    ] {
      let store = try deviceWithRepeatingTask()
      let result = try store.writer.write { db in
        try LifecycleTransitions.applyCompletionTransition(
          db, taskId: TaskId(trusted: Self.parentId), now: now, reminderVersion: version)
      }
      XCTAssertEqual(result.spawnedSuccessorChecklistItemIds.count, 1)
      XCTAssertEqual(result.spawnedSuccessorReminderIds.count, 1)
      children.append(result.spawnedSuccessorChecklistItemIds + result.spawnedSuccessorReminderIds)
    }
    XCTAssertEqual(children[0], children[1])
    XCTAssertEqual(Set(children[0] + [Self.itemId, Self.reminderId]).count, 4)
    XCTAssertTrue(children[0].allSatisfy(SyncEntityId.isCanonicalUuid))
  }
}
