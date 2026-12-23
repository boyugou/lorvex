import Foundation
import GRDB
import LorvexDomain
import LorvexStore
import LorvexSync
import Testing

@testable import LorvexCore

/// A record a newer app version wrote is held until this one is updated, and
/// this device writes nothing over it. The rest of a sync page still applies.
@Suite("Sync around a held record")
struct HeldRecordInboundTests {
  private static let held = "1711234567890_0000_b1c2d3e4b1c2d3e4"
  private static let deleted = "1711234567891_0000_a1b2c3d4a1b2c3d4"

  private func hold(_ db: Database, taskID: String, version: String) throws {
    try PendingInboxDrain.holdUnknownTypeRecord(
      db,
      raw: RawEnvelopeFields(
        entityType: EntityName.task, entityId: taskID, operation: "future_upsert", version: version,
        payloadSchemaVersion: LorvexVersion.payloadSchemaVersion + 1, payload: #"{"future_shape":true}"#,
        deviceId: "newer-device"))
  }

  @Test("Deleting the list of a held task does not stop sync")
  func listDeleteWithAHeldTask() async throws {
    let service = try SwiftLorvexCoreService.inMemory()
    let list = try await service.createList(name: "Trip", description: nil)
    let heldTask = try await service.createTask(TaskCreateDraft(title: "Written by a newer app", listID: list.id))
    let other = try await service.createTask(TaskCreateDraft(title: "Plain", listID: list.id))
    try service.write { db in
      try db.execute(sql: "DELETE FROM sync_outbox")
      let synced = "1711234567000_0000_a1b2c3d4a1b2c3d4"
      try db.execute(sql: "UPDATE lists SET version = ?", arguments: [synced])
      try db.execute(
        sql: """
          UPDATE tasks SET version = ?1, content_version = ?1, schedule_version = ?1,
            lifecycle_version = ?1, archive_version = ?1
          """, arguments: [synced])
      try hold(db, taskID: heldTask.id, version: Self.held)
    }
    let delete = SyncEnvelope(
      entityType: .list, entityId: list.id, operation: .delete, version: try Hlc.parse(Self.deleted),
      payloadSchemaVersion: LorvexVersion.payloadSchemaVersion,
      payload: #"{"version":"\#(Self.deleted)"}"#, deviceId: "device-remote")

    _ = try service.applyInbound([delete], undecodable: 0)

    #expect(try await service.loadTask(id: heldTask.id).listID == "inbox")
    #expect(try await service.loadTask(id: other.id).listID == "inbox")
    #expect(try service.pendingOutbound().map(\.envelope.entityId) == [other.id])
  }

  @Test("Reopening a repeating task whose next occurrence is held does not stop sync")
  func reopenWithAHeldSuccessor() async throws {
    let phone = try SwiftLorvexCoreService.inMemory()
    let mac = try SwiftLorvexCoreService.inMemory()
    let task = try await phone.createTask(
      TaskCreateDraft(title: "Water the plants", dueDate: PlannedDayBridge.storageDate(forLocalInstant: Date())))
    _ = try await phone.setTaskRecurrence(taskID: task.id, rule: .init(freq: .weekly))
    _ = try await phone.completeTask(id: task.id)
    _ = try mac.applyInbound(try phone.pendingOutbound().map(\.envelope), undecodable: 0)
    let successor = try #require(
      try mac.read { try String.fetchOne($0, sql: "SELECT id FROM tasks WHERE spawned_from = ?", arguments: [task.id]) }
    )
    try mac.write { db in
      try hold(db, taskID: successor, version: "9000000000000_0000_b1c2d3e4b1c2d3e4")
    }

    _ = try await phone.reopenTask(id: task.id)
    _ = try mac.applyInbound(try phone.pendingOutbound().map(\.envelope), undecodable: 0)

    #expect(try await mac.loadTask(id: task.id).status == .open)
    #expect(try !mac.pendingOutbound().contains { $0.envelope.entityId == successor })
  }
}
