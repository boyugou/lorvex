import GRDB
import LorvexDomain
import XCTest

@testable import LorvexStore
@testable import LorvexWorkflow

/// Two devices that completed one occurrence on different days can leave a
/// finished task on a day the series has not reached yet. The next occurrence
/// goes to the first day no other task of the series holds.
final class SuccessorOccurrenceKeyTests: XCTestCase {
  func testTheNextOccurrenceSkipsADayAnotherTaskOfTheSeriesHolds() throws {
    let store = try WorkflowTestSupport.freshStore()
    let group = "00000000-0000-7000-8000-0000000000aa"
    let result = try store.writer.write { db -> CompletionLifecycleTransitionResult in
      try db.execute(
        sql: """
          INSERT INTO preferences (key, value, version, updated_at)
          VALUES ('timezone', '"UTC"', '0000000000000_0000_0000000000000000', '2026-01-01T00:00:00.000Z')
          """)
      for (id, status, day) in [
        ("00000000-0000-7000-8000-0000000000a1", "completed", "2026-03-18"),
        ("00000000-0000-7000-8000-0000000000a2", "open", "2026-03-17"),
      ] {
        try db.execute(
          sql: """
            INSERT INTO tasks (id, title, status, completed_at, list_id, due_date, canonical_occurrence_date,
              recurrence, recurrence_group_id, recurrence_instance_key, recurrence_rollover_state, version,
              created_at, updated_at)
            VALUES (?1, 'Water the plants', ?2, ?3, 'inbox', ?4, ?4, '{"FREQ":"DAILY","INTERVAL":1}', ?5, ?6, ?7,
              '0000000000000_0000_0000000000000abc', '2026-03-10T00:00:00.000Z', '2026-03-10T00:00:00.000Z')
            """,
          arguments: [
            id, status, status == "completed" ? "2026-03-16T10:00:00.000Z" : nil, day, group, "\(group):\(day)",
            status == "completed" ? "ended" : "none",
          ])
      }
      return try LifecycleTransitions.applyCompletionTransition(
        db, taskId: TaskId(trusted: "00000000-0000-7000-8000-0000000000a2"), now: "2026-03-17T10:00:00.000Z",
        reminderVersion: "1711000000000_0000_dec0000a00000001")
    }
    let next = try store.writer.read { db in
      try String.fetchOne(
        db, sql: "SELECT due_date FROM tasks WHERE id = ?", arguments: [result.spawnedSuccessorId])
    }
    XCTAssertEqual(next, "2026-03-19")
  }
}
