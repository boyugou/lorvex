import GRDB
import LorvexDomain
import XCTest

@testable import LorvexStore
@testable import LorvexSync

/// Records attached to a parent that was deleted or merged away: what a device
/// does when their writes arrive in another order than they were made.
final class OutlivedDeleteTests: XCTestCase {
  private let task = "01966a3f-7c8b-7d4e-8f3a-000000000001"
  private let reminder = "01966a3f-7c8b-7d4e-8f3a-0000000000cc"
  // The smaller id survives when two tags of one name merge.
  private let survivingTag = "01966a3f-7c8b-7d4e-8f3a-0000000000aa"
  private let mergedTag = "01966a3f-7c8b-7d4e-8f3a-0000000000bb"
  private let registry = EntityApplierRegistry(
    appliers: EntityApplierRegistry.defaultEntityAppliers())

  private func version(_ second: Int, _ counter: Int = 0) -> String {
    "17112345\(60 + second)000_000\(counter)_a1b2c3d4a1b2c3d4"
  }

  private func envelope(
    _ kind: EntityKind, _ id: String, _ version: String, _ operation: SyncOperation = .upsert,
    payload: String = "{}"
  ) throws -> SyncEnvelope {
    try SyncTestSupport.completeEnvelope(
      entityType: kind, entityId: id, operation: operation, version: Hlc.parseCanonical(version),
      payloadSchemaVersion: LorvexVersion.payloadSchemaVersion, payload: payload,
      deviceId: "another-device")
  }

  private func taskUpsert(_ version: String) throws -> SyncEnvelope {
    try envelope(
      .task, task, version,
      payload: #"{"title":"Paint the wall","list_id":"inbox","status":"open","completed_at":null}"#)
  }

  private func reminderUpsert(_ version: String) throws -> SyncEnvelope {
    try envelope(
      .taskReminder, reminder, version,
      payload: """
        {"task_id":"\(task)","reminder_at":"2027-01-08T09:00:00.000Z","dismissed_at":null,
         "cancelled_at":null}
        """)
  }

  private func tagUpsert(_ id: String, _ version: String) throws -> SyncEnvelope {
    try envelope(.tag, id, version, payload: #"{"display_name":"home","color":null}"#)
  }

  private func edgeUpsert(_ tag: String, _ version: String) throws -> SyncEnvelope {
    try envelope(
      .taskTag, "\(task):\(tag)", version, payload: #"{"task_id":"\#(task)","tag_id":"\#(tag)"}"#)
  }

  private func alias(_ version: String) throws -> SyncEnvelope {
    try EntityRedirect.makeEnvelope(
      record: EntityRedirect.Record(
        sourceType: .tag, sourceId: mergedTag, targetId: survivingTag, version: version,
        createdAt: "2026-07-15T00:00:00.000Z"),
      deviceId: "another-device")
  }

  @discardableResult
  private func apply(_ db: Database, _ envelope: SyncEnvelope) throws -> ApplyResult {
    try Apply.applyEnvelope(db, registry: registry, envelope: envelope)
  }

  private func tags(_ db: Database) throws -> [String] {
    try String.fetchAll(db, sql: "SELECT tag_id FROM task_tags ORDER BY tag_id")
  }

  private func asksForWholeZone(_ db: Database) throws -> Bool {
    try SyncCheckpoints.get(db, key: SyncNaming.refetchRequiredCheckpointKey) == "true"
  }

  /// The reminder is newer than the delete of its task, so its tombstone
  /// carries the reminder's own version. Taking that for two writes at one
  /// version would publish a delete no one made.
  func testAReminderDroppedWithItsTaskIsNotAnsweredWhenSeenAgain() throws {
    let store = try SyncTestSupport.freshStore()
    try store.writer.write { db in
      try apply(db, taskUpsert(version(1)))
      try apply(db, reminderUpsert(version(3)))
      try apply(db, envelope(.task, task, version(2), .delete))

      guard case .skipped = try apply(db, reminderUpsert(version(3))) else {
        return XCTFail("the reminder must stay dropped without a write of this device")
      }
      XCTAssertEqual(
        try Tombstone.getTombstone(db, entityType: EntityName.taskReminder, entityId: reminder)?
          .version, version(3))
    }
  }

  /// CloudKit can deliver the merged tag's delete a page before the alias. The
  /// link was dropped with the tag by then, and only the zone still has it.
  func testAMergeLearnedAfterTheDeleteFetchesTheLinksAgain() throws {
    let store = try SyncTestSupport.freshStore()
    try store.writer.write { db in
      try apply(db, taskUpsert(version(1)))
      try apply(db, tagUpsert(mergedTag, version(1)))
      try apply(db, edgeUpsert(mergedTag, version(2)))
      try apply(db, envelope(.tag, mergedTag, version(3), .delete))
      XCTAssertEqual(try tags(db), [])

      try apply(db, tagUpsert(survivingTag, version(3)))
      try apply(db, alias(version(3)))
      XCTAssertTrue(try asksForWholeZone(db))

      try apply(db, edgeUpsert(mergedTag, version(2)))
      XCTAssertEqual(try tags(db), [survivingTag])
    }
  }

  /// In the usual order the alias comes first and nothing is lost.
  func testAMergeLearnedBeforeTheDeleteNeedsNoFetch() throws {
    let store = try SyncTestSupport.freshStore()
    try store.writer.write { db in
      try apply(db, taskUpsert(version(1)))
      try apply(db, tagUpsert(mergedTag, version(1)))
      try apply(db, edgeUpsert(mergedTag, version(2)))
      try apply(db, tagUpsert(survivingTag, version(1)))
      try apply(db, alias(version(3)))
      try apply(db, envelope(.tag, mergedTag, version(3), .delete))

      XCTAssertEqual(try tags(db), [survivingTag])
      XCTAssertFalse(try asksForWholeZone(db))
    }
  }
}
