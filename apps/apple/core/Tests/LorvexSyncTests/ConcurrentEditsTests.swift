import GRDB
import LorvexDomain
import XCTest

@testable import LorvexStore
@testable import LorvexSync

/// When a received record is combined with an unsent local edit, and when the
/// newer of the two is left to replace the other.
final class ConcurrentEditsTests: XCTestCase {
  private let list = "01966a3f-7c8b-7d4e-8f3a-000000000001"
  private let thisDevice = "this-device"
  private let registry = EntityApplierRegistry(
    appliers: EntityApplierRegistry.defaultEntityAppliers())

  private func version(_ second: Int) -> String {
    "17112345\(60 + second)000_0000_a1b2c3d4a1b2c3d4"
  }

  private func upsert(
    _ second: Int, name: String = "Garden", description: String? = nil, from device: String = "other"
  ) throws -> SyncEnvelope {
    try SyncTestSupport.completeEnvelope(
      entityType: .list, entityId: list, operation: .upsert,
      version: Hlc.parseCanonical(version(second)),
      payloadSchemaVersion: LorvexVersion.payloadSchemaVersion,
      payload: """
        {"name":"\(name)","description":\(description.map { "\"\($0)\"" } ?? "null"),
         "created_at":"2026-01-01T00:00:00.000Z"}
        """, deviceId: device)
  }

  private func delete(_ second: Int) throws -> SyncEnvelope {
    try SyncTestSupport.completeEnvelope(
      entityType: .list, entityId: list, operation: .delete,
      version: Hlc.parseCanonical(version(second)),
      payloadSchemaVersion: LorvexVersion.payloadSchemaVersion, payload: "{}", deviceId: "other")
  }

  /// A database that holds the list as iCloud had it at `shared` and an unsent
  /// description written at `edited`.
  private func withUnsentDescription(
    shared: Int = 1, edited: Int = 3, _ body: (Database) throws -> Void
  ) throws {
    let store = try SyncTestSupport.freshStore()
    try store.writer.write { db in
      let first = try upsert(shared)
      _ = try Apply.applyEnvelope(db, registry: registry, envelope: first)
      try ConcurrentEdits.recordShared(db, first)
      try db.execute(
        sql: "UPDATE lists SET description = 'Spring work', version = ? WHERE id = ?",
        arguments: [version(edited), list])
      try enqueueRow(db, version: version(edited))
      try body(db)
    }
  }

  private func enqueueRow(_ db: Database, version: String) throws {
    try OutboxEnqueue.enqueuePayloadUpsert(
      db, entityType: EntityName.list, entityId: list,
      payload: try OutboxEnqueue.readEntityPayloadSnapshot(
        db, entityType: EntityName.list, entityId: list),
      context: OutboxWriteContext(version: version, deviceId: thisDevice))
  }

  private func merged(_ db: Database, _ incoming: SyncEnvelope) throws -> [String: JSONValue]? {
    guard
      let result = try ConcurrentEdits.merge(db, incoming: incoming, deviceId: thisDevice),
      case .object(let fields)? = JSONValue.parse(result.payload)
    else { return nil }
    return fields
  }

  private func sharedVersion(_ db: Database) throws -> String? {
    try String.fetchOne(
      db, sql: "SELECT version FROM sync_shared_records WHERE entity_id = ?", arguments: [list])
  }

  func testCombinesAnEditOfAnotherField() throws {
    try withUnsentDescription { db in
      for second in [2, 4] {
        let fields = try XCTUnwrap(merged(db, upsert(second, name: "Shed")))
        XCTAssertEqual(fields["name"], .string("Shed"))
        XCTAssertEqual(fields["description"], .string("Spring work"))
        XCTAssertEqual(fields["version"], .string(version(max(second, 3))))
      }
    }
  }

  func testLeavesOneRecordWhenOnlyOneSideHasSomethingToAdd() throws {
    try withUnsentDescription { db in
      XCTAssertNil(try merged(db, upsert(2)), "the older record changed nothing")
      XCTAssertNil(
        try merged(db, upsert(4, description: "Spring work")), "the newer record holds the edit")
      XCTAssertNil(try merged(db, upsert(4, name: "Shed", description: "Beds")), "both described it")
      XCTAssertNil(try merged(db, delete(4)))
      XCTAssertNil(try merged(db, upsert(4, name: "Shed", from: thisDevice)), "its own record")
    }
  }

  func testNothingIsCombinedOnceTheEditWasSent() throws {
    try withUnsentDescription { db in
      try db.execute(sql: "UPDATE sync_outbox SET synced_at = '2026-04-01T00:00:00.000Z'")
      XCTAssertNil(try merged(db, upsert(4, name: "Shed")))
    }
  }

  /// A page fetched again brings back a record both sides already build on.
  func testARecordFromBeforeTheSharedOneIsNotAnEdit() throws {
    try withUnsentDescription(shared: 2) { db in
      XCTAssertNil(try merged(db, upsert(1, name: "Shed")))
      XCTAssertNil(try merged(db, upsert(2, name: "Shed")))
    }
  }

  /// The local row is not newer than what iCloud holds, so its difference is
  /// not an edit made on top of it.
  func testALocalRowFromBeforeTheSharedOneIsNotAnEdit() throws {
    try withUnsentDescription { db in
      try ConcurrentEdits.recordShared(db, upsert(4))
      XCTAssertNil(try merged(db, upsert(5, name: "Shed")))
    }
  }

  func testNothingIsCombinedWithoutTheSharedRecord() throws {
    try withUnsentDescription { db in
      try db.execute(sql: "DELETE FROM sync_shared_records")
      XCTAssertNil(try merged(db, upsert(4, name: "Shed")))
    }
  }

  func testWaitsWhileANewerAppsFieldsAreKept() throws {
    try withUnsentDescription { db in
      try PayloadShadow.upsertShadow(
        db, entityType: EntityName.list, entityID: list, baseVersion: version(1),
        payloadSchemaVersion: Int(LorvexVersion.payloadSchemaVersion) + 1,
        rawPayloadJSON: #"{"a_later_field":1}"#, sourceDeviceID: "other")
      XCTAssertNil(try merged(db, upsert(4, name: "Shed")))
    }
  }

  func testTheSharedRecordOnlyMovesForward() throws {
    try withUnsentDescription(shared: 2) { db in
      try ConcurrentEdits.recordShared(db, upsert(1, name: "Older"))
      XCTAssertEqual(try sharedVersion(db), version(2))
      try ConcurrentEdits.recordShared(db, delete(1))
      XCTAssertEqual(try sharedVersion(db), version(2))
      try ConcurrentEdits.recordShared(db, upsert(4))
      XCTAssertEqual(try sharedVersion(db), version(4))
      try ConcurrentEdits.recordShared(db, delete(5))
      XCTAssertNil(try sharedVersion(db))
    }
  }

  func testTheSharedRecordOfADeletedOneGoesOnceTheDeleteIsSent() throws {
    try withUnsentDescription { db in
      XCTAssertEqual(try ConcurrentEdits.removeSharedStateOfDeletedRecords(db), 0)
      try Tombstone.createTombstone(
        db, entityType: EntityName.list, entityId: list, version: version(4),
        deletedAt: "2026-04-01T00:00:00.000Z")
      XCTAssertEqual(try ConcurrentEdits.removeSharedStateOfDeletedRecords(db), 0)
      try db.execute(sql: "UPDATE sync_outbox SET synced_at = '2026-04-01T00:00:00.000Z'")
      XCTAssertEqual(try ConcurrentEdits.removeSharedStateOfDeletedRecords(db), 1)
    }
  }
}
