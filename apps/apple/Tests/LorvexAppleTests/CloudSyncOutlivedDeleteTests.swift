import CloudKit
import Foundation
import LorvexDomain
import LorvexSync
import Testing

@testable import LorvexCloudSync
@testable import LorvexCore

/// Applying a CloudKit record can queue records of this device's own, or show
/// that it needs records the zone already delivered. No local edit follows to
/// announce either, so the controller has to act on its own.
@Suite struct CloudSyncOutlivedDeleteTests {
  private struct Device {
    let core: SwiftLorvexCoreService
    let sync: TestCloudSync

    init() async throws {
      core = try SwiftLorvexCoreService.inMemory()
      sync = TestCloudSync(store: core)
      _ = await sync.controller.start()
    }

    /// Everything waiting to be sent, taken as saved by CloudKit.
    func upload() async -> [CKRecord] {
      await sync.controller.noteLocalChanges()
      let records = await sync.controller.nextBatch(scope: .all)
      await sync.controller.handleSentRecords(saved: records, failed: [])
      return records
    }

    /// Takes the saved names off the engine's list, as `CKSyncEngine` does.
    func forgetPending() throws {
      let engine = try sync.engine
      engine.remove(pendingRecordZoneChanges: engine.pendingRecordZoneChanges)
    }
  }

  private func name(_ kind: EntityKind, _ id: String) -> String {
    CloudSyncEnvelopeRecord.recordName(entityType: kind.asString, entityId: id)
  }

  /// A task with a checklist item on two devices. `other` deletes it, then
  /// `device` renames it: the delete has lost, but took the item along.
  private func outlivedDelete() async throws -> (
    device: Device, task: String, item: String, deletes: [CKRecord]
  ) {
    let device = try await Device()
    let other = try await Device()
    let task = try await device.core.createTask(title: "Paint the wall", notes: "")
    let item = try #require(
      try await device.core.addTaskChecklistItem(taskID: task.id, text: "Tape the edges")
        .checklistItems.first)
    await other.sync.controller.handleFetchedRecords(await device.upload())
    _ = await other.upload()
    try other.forgetPending()

    try await other.core.permanentlyDeleteTask(id: task.id)
    let deletes = await other.upload()
    try await Task.sleep(for: .milliseconds(5))
    _ = try await device.core.updateTask(TaskUpdateDraft(id: task.id, title: "Paint it green"))
    try device.forgetPending()
    return (device, task.id, item.id, deletes)
  }

  @Test func whatAnAutomaticFetchQueuesIsGivenToTheEngine() async throws {
    let (device, _, item, deletes) = try await outlivedDelete()

    await device.sync.controller.handleFetchedRecords(deletes)
    await device.sync.controller.handleDidFetchChanges()

    #expect(try device.sync.engine.pendingSaveNames.contains(name(.taskChecklistItem, item)))
  }

  @Test func aSaveThatMeetsAnOlderDeleteSendsTheAttachedRecordsToo() async throws {
    let (device, task, item, deletes) = try await outlivedDelete()
    await device.sync.controller.noteLocalChanges()
    let batch = await device.sync.controller.nextBatch(scope: .all)
    let taskName = name(.task, task)
    let mine = try #require(batch.first { $0.recordID.recordName == taskName })
    let theirs = try #require(deletes.first { $0.recordID.recordName == taskName })
    try device.forgetPending()

    await device.sync.controller.handleSentRecords(
      saved: [],
      failed: [
        (
          mine,
          CKError(
            .serverRecordChanged,
            userInfo: [
              CKRecordChangedErrorServerRecordKey: theirs,
              CKRecordChangedErrorClientRecordKey: mine,
            ])
        )
      ])

    let pending = try device.sync.engine.pendingSaveNames
    #expect(pending.contains(taskName))
    #expect(pending.contains(name(.taskChecklistItem, item)))
    #expect(try await device.core.loadTask(id: task).title == "Paint it green")
  }

  /// The device applied the delete while an older edit and a new checklist item
  /// of its own were still waiting. Sending the edit meets the later one that
  /// kept the task, and the item then has to be let in again.
  @Test func aSaveThatMeetsTheEditThatOutlivedTheDeleteTakesTheAttachedRecordsBack() async throws {
    let device = try await Device()
    let deleting = try await Device()
    let editing = try await Device()
    let task = try await device.core.createTask(title: "Paint the wall", notes: "")
    let created = await device.upload()
    for other in [deleting, editing] {
      await other.sync.controller.handleFetchedRecords(created)
      _ = await other.upload()
      try other.forgetPending()
    }

    _ = try await device.core.updateTask(TaskUpdateDraft(id: task.id, title: "Paint it blue"))
    let item = try #require(
      try await device.core.addTaskChecklistItem(taskID: task.id, text: "Tape the edges")
        .checklistItems.first)
    try await Task.sleep(for: .milliseconds(5))
    try await deleting.core.permanentlyDeleteTask(id: task.id)
    try await Task.sleep(for: .milliseconds(5))
    _ = try await editing.core.updateTask(TaskUpdateDraft(id: task.id, title: "Paint it green"))
    let deletes = await deleting.upload()
    let edits = await editing.upload()

    let taskName = name(.task, task.id)
    await device.sync.controller.noteLocalChanges()
    let waiting = await device.sync.controller.nextBatch(scope: .all)
    await device.sync.controller.handleSentRecords(saved: [], failed: [])
    await device.sync.controller.handleFetchedRecords(deletes)
    let mine = try #require(waiting.first { $0.recordID.recordName == taskName })
    let theirs = try #require(edits.first { $0.recordID.recordName == taskName })
    let itemRecord = try #require(
      waiting.first { $0.recordID.recordName == name(.taskChecklistItem, item.id) })
    await device.sync.controller.handleSentRecords(
      saved: [itemRecord],
      failed: [
        (
          mine,
          CKError(
            .serverRecordChanged,
            userInfo: [
              CKRecordChangedErrorServerRecordKey: theirs,
              CKRecordChangedErrorClientRecordKey: mine,
            ])
        )
      ])
    #expect(try device.core.cloudSyncEngineCheckpoint(.refetchRequired) == "true")
    await device.sync.controller.handleFetchedRecords([itemRecord])

    let kept = try await device.core.loadTask(id: task.id)
    #expect(kept.title == "Paint it green")
    #expect(kept.checklistItems.map(\.text) == ["Tape the edges"])
  }

  @Test func anAutomaticFetchThatNeedsTheWholeZoneFetchesItAgain() async throws {
    let device = try await Device()
    let first = try device.sync.engine
    try device.core.setCloudSyncEngineCheckpoint(
      .engineState, value: Data("saved-state".utf8).base64EncodedString())
    try device.core.setCloudSyncEngineCheckpoint(.refetchRequired, value: "true")

    await device.sync.controller.handleDidFetchChanges()
    await device.sync.controller.refetch?.value

    let second = try device.sync.engine
    #expect(second !== first)
    #expect(second.initialState == nil)
    #expect(second.fetchCount == 1)
    #expect(try device.core.cloudSyncEngineCheckpoint(.refetchRequired) == nil)
  }

  @Test func aSyncThatNeedsTheWholeZoneFetchesItInTheSamePass() async throws {
    let device = try await Device()
    let core = device.core
    let asked = OnceFlag()
    device.sync.engines.configure = { engine in
      engine.onFetch = {
        guard asked.claim() else { return }
        try core.setCloudSyncEngineCheckpoint(.refetchRequired, value: "true")
      }
    }
    let first = try device.sync.engine
    device.sync.engines.configure?(first)

    _ = try await device.sync.controller.syncNow()

    let second = try device.sync.engine
    #expect(second !== first)
    #expect(first.fetchCount == 1)
    #expect(first.sendCount == 0)
    #expect(second.fetchCount == 1)
    #expect(second.sendCount == 1)
    #expect(try core.cloudSyncEngineCheckpoint(.refetchRequired) == nil)
  }
}
