import CloudKit
import Foundation
@testable import LorvexCore
import LorvexDomain
import LorvexSync
import Testing

@testable import LorvexCloudSync

// MARK: - Harness

private struct Harness {
  let core: SwiftLorvexCoreService
  let controller: CloudSyncController
  let engines: FakeCloudSyncEngineBox
  let identities: InMemoryCloudSyncAccountIdentityStore
  let pause: InMemoryCloudSyncPauseStateStore
  let fields: InMemoryCloudSyncRecordSystemFieldsStore
  let account: MutableAccountIdentifier

  init(
    storedAccount: String? = nil, currentAccount: String? = "account-a",
    recreateZone: @escaping @Sendable (CKRecordZone.ID) async throws -> Void = { _ in },
    accountChecker: any CloudKitAccountStatusChecking = StubAccountStatusChecker(),
    systemFieldsStore: (any CloudSyncRecordSystemFieldsStoring)? = nil
  ) async throws {
    core = try SwiftLorvexCoreService.inMemory()
    engines = FakeCloudSyncEngineBox()
    identities = InMemoryCloudSyncAccountIdentityStore()
    if let storedAccount { await identities.saveLastAccountIdentifier(storedAccount) }
    pause = InMemoryCloudSyncPauseStateStore()
    fields = InMemoryCloudSyncRecordSystemFieldsStore()
    account = MutableAccountIdentifier(currentAccount)
    controller = CloudSyncController(
      store: core,
      accountChecker: accountChecker,
      accountIdentifier: account,
      accountIdentityStore: identities,
      pauseStore: pause,
      systemFieldsStore: systemFieldsStore ?? fields,
      recreateZone: recreateZone, makeEngine: engines.factory)
  }

  var engine: FakeCloudSyncEngine {
    get throws { try #require(engines.latest) }
  }

  func zoneCheckpoint() throws -> String? {
    try core.cloudSyncEngineCheckpoint(.zoneEstablished)
  }

  /// The batch the engine would send now, decoded by record name.
  func batch() async -> [CKRecord] {
    await controller.nextBatch(scope: .all)
  }
}

private struct GatedOutboundSystemFields: CloudSyncRecordSystemFieldsStoring {
  var read: ReviewGate?
  var write: ReviewGate?

  func systemFields(accountIdentifier: String, zoneName: String, recordName: String) async -> Data? {
    await read?.hold()
    return nil
  }

  func store(_ systemFields: Data, accountIdentifier: String, zoneName: String, recordName: String) async {
    await write?.hold()
  }

  func remove(accountIdentifier: String, zoneName: String, recordName: String) async {}
  func removeAll(accountIdentifier: String, zoneName: String) async {}
  func removeAll() async {}
}

/// Captures a controller state reported from inside an engine callback.
private actor ObservedState {
  private(set) var value: CloudSyncControllerState?
  func set(_ state: CloudSyncControllerState) { value = state }
}

private let lorvexZone = CKRecordZone.ID(
  zoneName: CloudSyncController.zoneName, ownerName: CKCurrentUserDefaultName)

private func envelope(of record: CKRecord) throws -> SyncEnvelope {
  guard case .decoded(let envelope) = CloudSyncEnvelopeRecord.decode(record) else {
    throw CancellationError()
  }
  return envelope
}

/// A server copy of `envelope` whose HLC is `offsetMs` later (or earlier) and
/// whose title is `title`.
private func serverRecord(
  from envelope: SyncEnvelope, title: String, offsetMs: Int64
) throws -> CKRecord {
  var payload = try #require(
    try JSONSerialization.jsonObject(with: Data(envelope.payload.utf8)) as? [String: Any])
  payload["title"] = title
  let data = try JSONSerialization.data(withJSONObject: payload, options: [.sortedKeys])
  let version = try Hlc(
    physicalMs: UInt64(Int64(envelope.version.physicalMs) + offsetMs),
    counter: envelope.version.counter,
    deviceSuffix: "ffffffffffffffff")
  let server = SyncEnvelope(
    entityType: envelope.entityType, entityId: envelope.entityId,
    operation: envelope.operation, version: version,
    payloadSchemaVersion: envelope.payloadSchemaVersion,
    payload: String(decoding: data, as: UTF8.self), deviceId: "peer-device")
  return CloudSyncEnvelopeRecord.makeRecord(server, zoneID: lorvexZone)
}

/// A clock the test moves by hand.
private final class HandClock: @unchecked Sendable {
  private let lock = NSLock()
  private var current = Date(timeIntervalSince1970: 1_800_000_000)
  var now: Date { lock.withLock { current } }
  func advance(by seconds: TimeInterval) { lock.withLock { current += seconds } }
}

private func conflict(client: CKRecord, server: CKRecord) -> CKError {
  CKError(
    .serverRecordChanged,
    userInfo: [
      CKRecordChangedErrorServerRecordKey: server,
      CKRecordChangedErrorClientRecordKey: client,
    ])
}

/// An account checker that holds every status lookup until the test opens it,
/// so a test can act while an evaluation awaits the network.
private final class GatedAccountStatusChecker: CloudKitAccountStatusChecking, @unchecked Sendable {
  private let lock = NSLock()
  private var entered = false
  private var entryWaiters: [CheckedContinuation<Void, Never>] = []
  private var held: [CheckedContinuation<Void, Never>] = []
  private var isOpen = false

  func checkAccountStatus() async throws -> CloudKitAccountAvailability {
    await withCheckedContinuation { continuation in
      let waiters: [CheckedContinuation<Void, Never>] = lock.withLock {
        entered = true
        if isOpen {
          continuation.resume()
        } else {
          held.append(continuation)
        }
        defer { entryWaiters = [] }
        return entryWaiters
      }
      waiters.forEach { $0.resume() }
    }
    return .available
  }

  func waitForLookup() async {
    await withCheckedContinuation { continuation in
      let resumeNow = lock.withLock {
        if entered { return true }
        entryWaiters.append(continuation)
        return false
      }
      if resumeNow { continuation.resume() }
    }
  }

  func open() {
    let waiting = lock.withLock {
      isOpen = true
      defer { held = [] }
      return held
    }
    waiting.forEach { $0.resume() }
  }
}

// MARK: - Start and account

@Suite struct CloudSyncControllerLifecycleTests {
  @Test func firstStartBindsTheAccountAndQueuesTheWholeDatabase() async throws {
    let h = try await Harness()
    _ = try await h.core.createTask(title: "Existing", notes: "")

    let state = await h.controller.start()

    #expect(state == .running)
    #expect(await h.identities.loadLastAccountIdentifier() == "account-a")
    #expect(try h.zoneCheckpoint() == "0")
    let engine = try h.engine
    #expect(engine.queuesZoneSave)
    #expect(engine.pendingSaveNames == (try h.core.unsyncedOutboundRecordNames()))
    #expect(!engine.pendingSaveNames.isEmpty)
  }

  @Test func restartDoesNotQueueTheBackfillAgain() async throws {
    let h = try await Harness()
    _ = await h.controller.start()
    let before = try h.core.unsyncedOutboundRecordNames()
    await h.controller.stop()
    _ = await h.controller.start()
    #expect(try h.core.unsyncedOutboundRecordNames() == before)
    #expect(h.engines.engines.count == 2)
  }

  @Test func aDifferentAccountPausesWithoutAnEngine() async throws {
    let h = try await Harness(storedAccount: "account-a", currentAccount: "account-b")
    let state = await h.controller.start()
    #expect(state == .paused(.accountChanged))
    #expect(h.engines.engines.isEmpty)
    #expect(await h.pause.loadPauseReason() == .accountChanged)
  }

  @Test func switchingBackToTheBoundAccountResumes() async throws {
    let h = try await Harness(storedAccount: "account-a", currentAccount: "account-b")
    _ = await h.controller.start()
    await h.account.set("account-a")
    let state = await h.controller.handleAccountChange()
    #expect(state == .running)
    #expect(await h.pause.loadPauseReason() == nil)
  }

  @Test func adoptingTheNewAccountResetsZoneStateAndUploadsAgain() async throws {
    let h = try await Harness(storedAccount: "account-a", currentAccount: "account-b")
    try h.core.setCloudSyncEngineCheckpoint(.zoneEstablished, value: "1")
    try h.core.setCloudSyncEngineCheckpoint(.engineState, value: "c3RhdGU=")
    _ = await h.controller.start()

    let state = try await h.controller.adoptCurrentAccount()

    #expect(state == .running)
    #expect(await h.identities.loadLastAccountIdentifier() == "account-b")
    #expect(try h.zoneCheckpoint() == "0")
    #expect(try h.engine.initialState == nil)
    #expect(try h.engine.queuesZoneSave)
  }

  @Test func stoppingWhileAStartAwaitsTheAccountLeavesSyncStopped() async throws {
    let checker = GatedAccountStatusChecker()
    let h = try await Harness(accountChecker: checker)

    let starting = Task { await h.controller.start() }
    await checker.waitForLookup()
    await h.controller.stop()
    checker.open()

    #expect(await starting.value == .stopped, "the superseded evaluation reports stopped")
    #expect(h.engines.engines.isEmpty, "no engine starts after sync was turned off")
    #expect(await h.controller.state == .stopped)
  }

  @Test func pausingWhileAStartAwaitsTheAccountKeepsSyncPaused() async throws {
    let checker = GatedAccountStatusChecker()
    let h = try await Harness(accountChecker: checker)

    let starting = Task { await h.controller.start() }
    await checker.waitForLookup()
    try await h.controller.enterUserDeletedZonePause()
    checker.open()

    #expect(await starting.value == .stopped, "the superseded evaluation reports stopped")
    #expect(h.engines.engines.isEmpty)
    #expect(await h.controller.state == .paused(.userDeletedZone))
  }

  @Test func anEngineAccountChangeSetsTheEngineAsideBeforeChecking() async throws {
    let h = try await Harness()
    _ = await h.controller.start()
    await h.account.set("account-b")

    await h.controller.handleEngineAccountChange()
    #expect(await h.controller.engine == nil, "nothing syncs while the account is checked")

    #expect(await h.controller.start() == .paused(.accountChanged))
    #expect(h.engines.engines.count == 1, "no engine starts for the other account")
  }

  @Test func aSignInToTheBoundAccountKeepsTheEngine() async throws {
    let h = try await Harness()
    _ = await h.controller.start()

    // An engine started without saved state reports the signed-in account as
    // a sign-in; replacing it would start another engine that does the same.
    await h.controller.handleEngineAccountChange(isSignIn: true)

    #expect(await h.controller.engine != nil)
    #expect(h.engines.engines.count == 1)
    #expect(try h.engine.cancelled == false)
    #expect(await h.controller.state == .running)
  }

  @Test func sameAccountSignInRestoresPendingZoneAndOfflineTask() async throws {
    let h = try await Harness()
    let task = try await h.core.createTask(title: "Offline task", notes: "")
    _ = await h.controller.start()
    let engine = try h.engine
    engine.simulateAccountReset()
    await h.controller.handleEngineAccountChange(isSignIn: true)

    #expect(engine.queuesZoneSave)
    let batch = await h.batch()
    let peer = try await Harness()
    _ = await peer.controller.start()
    await peer.controller.handleFetchedRecords(batch)
    #expect(try await peer.core.loadTask(id: task.id).title == "Offline task")
    await h.controller.handleSentRecords(saved: batch, failed: [])
    #expect(try h.core.unsyncedOutboundRecordNames().isEmpty)
    #expect(engine.fetchCount == 0)
  }

  @Test func backgroundCallbackHoldsDatabaseAccessAndSkipsRetiredEngine() async throws {
    let h = try await Harness()
    _ = await h.controller.start()
    let engine = try h.engine
    let state = DatabaseSuspension.State { _ in }
    await DatabaseSuspension.$stateOverride.withValue(state) {
      DatabaseSuspension.suspend()
      let access = DatabaseSuspension.BackgroundAccess(
        begin: { DatabaseSuspension.resume() }, end: { DatabaseSuspension.suspend() })
      await DatabaseSuspension.$backgroundAccessOverride.withValue(access) {
        await h.controller.withEngineDatabaseAccess(for: engine) { controller in
          #expect(!DatabaseSuspension.isSuspended)
          controller.handleStateUpdate(Data([12]))
        }
        #expect(DatabaseSuspension.isSuspended)
      }
      let retiring = DatabaseSuspension.BackgroundAccess(
        begin: { await h.controller.stop() }, end: {})
      await DatabaseSuspension.$backgroundAccessOverride.withValue(retiring) {
        let delivered = await h.controller.withEngineDatabaseAccess(for: engine) { _ in true }
        #expect(delivered == nil)
      }
    }
    #expect(try h.core.cloudSyncEngineCheckpoint(.engineState) == Data([12]).base64EncodedString())
  }

  @Test func twoSilentPushesShareTheEngineFetchAndReportItsCommittedData() async throws {
    let h = try await Harness()
    let peer = try await Harness()
    _ = try await peer.core.createTask(title: "From the Mac", notes: "")
    _ = await peer.controller.start()
    let records = await peer.batch()
    #expect(await h.controller.scheduledFetchResult(within: .zero) == nil)
    _ = await h.controller.start()
    async let first = h.controller.scheduledFetchResult(within: .seconds(5))
    async let second = h.controller.scheduledFetchResult(within: .seconds(5))
    let deadline = ContinuousClock.now + .seconds(4)
    while await h.controller.pushWaiters.count < 2 && ContinuousClock.now < deadline {
      await Task.yield()
    }
    try #require(await h.controller.pushWaiters.count == 2)
    await h.controller.handleFetchedRecords(records)
    await h.controller.handleDidFetchChanges()
    let outcomes = await [first, second]
    #expect(outcomes == [.newData, .newData])
    #expect(try h.engine.fetchCount == 0)
    #expect(try h.engine.sendCount == 0)
    #expect(await h.controller.scheduledFetchResult(within: .zero) == .noData)
    #expect(await h.controller.pushWaiters.isEmpty)
  }

  @Test func aSignInToAnotherAccountSetsTheEngineAside() async throws {
    let h = try await Harness()
    _ = await h.controller.start()
    await h.account.set("account-b")

    await h.controller.handleEngineAccountChange(isSignIn: true)

    #expect(await h.controller.engine == nil)
    #expect(await h.controller.start() == .paused(.accountChanged))
  }

  @Test func anAccountChangeNotificationToAnotherAccountSetsTheEngineAside() async throws {
    let h = try await Harness()
    _ = await h.controller.start()
    await h.account.set("account-b")
    #expect(await h.controller.handleAccountChange() == .paused(.accountChanged))
    #expect(try h.engine.cancelled)
  }

  @Test func anAccountChangeNotificationForTheSameAccountKeepsTheEngine() async throws {
    let h = try await Harness()
    _ = await h.controller.start()
    let engine = try h.engine

    // macOS posts CKAccountChanged several times a day with the same account signed in.
    #expect(await h.controller.handleAccountChange() == .running)
    #expect(h.engines.engines.count == 1, "no replacement engine")
    #expect(engine.cancelled == false)
    #expect(await h.controller.engine != nil)
  }

  @Test func anAccountChangeNotificationWithICloudSignedOutStopsTheEngine() async throws {
    let h = try await Harness()
    _ = await h.controller.start()
    await h.account.set(nil)

    #expect(await h.controller.handleAccountChange() == .unavailable(.couldNotDetermine))
    #expect(try h.engine.cancelled)
    #expect(await h.controller.engine == nil)
  }

  @Test func aFailedStartRecoversOnTheNextStart() async throws {
    let h = try await Harness(currentAccount: nil)
    #expect(await h.controller.start() == .unavailable(.couldNotDetermine))
    await h.account.set("account-a")
    #expect(await h.controller.start() == .running)
  }

  @Test func aReseedMarkerQueuesTheDatabaseAgain() async throws {
    let h = try await Harness()
    _ = await h.controller.start()
    await h.controller.stop()
    try h.core.setCloudSyncEngineCheckpoint(.reseedRequired, value: "true")

    _ = await h.controller.start()
    #expect(try h.core.cloudSyncEngineCheckpoint(.reseedRequired) == nil, "a clean backfill clears it")
  }

  @Test func upgradeReplaysRecordsAnOlderPreferenceCatalogCouldNotDecode() async throws {
    let h = try await Harness()
    try h.core.setCloudSyncEngineCheckpoint(.zoneEstablished, value: "1")
    let saved = Data("old-cursor".utf8)
    try h.core.setCloudSyncEngineCheckpoint(.engineState, value: saved.base64EncodedString())
    #expect(await h.controller.start() == .running)
    #expect(try h.engine.initialState == nil)
    #expect(try h.zoneCheckpoint() == "1")
    #expect(try !h.engine.queuesZoneSave)
    await h.controller.stop()
    try h.core.setCloudSyncEngineCheckpoint(.engineState, value: saved.base64EncodedString())
    #expect(await h.controller.start() == .running)
    #expect(try h.engine.initialState == saved)
  }

  @Test func aRefetchRequestStartsTheNextEngineWithoutSavedState() async throws {
    let h = try await Harness()
    _ = await h.controller.start()
    await h.controller.stop()
    let saved = Data("saved-state".utf8).base64EncodedString()
    try h.core.setCloudSyncEngineCheckpoint(.engineState, value: saved)
    try h.core.setCloudSyncEngineCheckpoint(.refetchRequired, value: "true")

    #expect(await h.controller.start() == .running)
    #expect(try h.engine.initialState == nil, "the whole zone is fetched again")
    #expect(try h.core.cloudSyncEngineCheckpoint(.refetchRequired) == nil, "the request is one-shot")

    await h.controller.stop()
    try h.core.setCloudSyncEngineCheckpoint(.engineState, value: saved)
    _ = await h.controller.start()
    #expect(try h.engine.initialState != nil, "later starts resume from saved state")
  }

  @Test func aRefetchRequestReplacesTheRunningEngineOnTheNextSync() async throws {
    let h = try await Harness()
    _ = await h.controller.start()
    let first = try h.engine
    try h.core.setCloudSyncEngineCheckpoint(
      .engineState, value: Data("saved-state".utf8).base64EncodedString())
    try h.core.setCloudSyncEngineCheckpoint(.refetchRequired, value: "true")

    _ = try await h.controller.syncNow()

    let second = try h.engine
    #expect(second !== first)
    #expect(first.cancelled)
    #expect(second.initialState == nil)
    #expect(second.fetchCount == 1)
    #expect(try h.core.cloudSyncEngineCheckpoint(.refetchRequired) == nil)
  }

  @Test func replacingTheStoreStopsAndSyncsTheNewDatabase() async throws {
    let h = try await Harness()
    _ = await h.controller.start()
    let replacement = try SwiftLorvexCoreService.inMemory()
    let task = try await replacement.createTask(title: "After reset", notes: "")

    await h.controller.replaceStore(replacement)
    #expect(await h.controller.state == .stopped)
    _ = await h.controller.start()
    await h.controller.noteLocalChanges()
    let names = await h.batch().compactMap { try? envelope(of: $0).entityId }
    #expect(names.contains(task.id))
  }

  @Test func syncNowStillSendsWhenTheFetchFails() async throws {
    let h = try await Harness()
    h.engines.configure = { engine in engine.onFetch = { throw CKError(.networkFailure) } }
    _ = await h.controller.start()
    await #expect(throws: CKError.self) { try await h.controller.syncNow() }
    #expect(try h.engine.sendCount == 1)
  }

  @Test func deletingWhileStoppedBorrowsAnEngineThatDoesNotSyncOnItsOwn() async throws {
    let h = try await Harness()
    _ = await h.controller.start()
    await h.controller.stop()
    _ = try? await h.controller.deleteAllCloudData()
    #expect(h.engines.engines.count == 2)
    #expect(try h.engine.automaticallySync == false)
    #expect(h.engines.engines[0].automaticallySync)
  }

  @Test func aStartDuringACloudDeletionDoesNotAdoptTheDeletionEngine() async throws {
    let h = try await Harness()
    let controller = h.controller
    let observed = ObservedState()
    h.engines.configure = { engine in
      engine.zones = [lorvexZone]
      engine.onSend = { await observed.set(await controller.start()) }
    }

    _ = try? await h.controller.deleteAllCloudData()

    #expect(await observed.value == .stopped, "the start leaves the state to the deletion")
    #expect(h.engines.engines.count == 1, "no sync engine starts beside the deletion engine")
  }

  @Test func signedOutICloudStopsTheEngineAndKeepsState() async throws {
    let h = try await Harness(currentAccount: nil)
    let state = await h.controller.start()
    #expect(state == .unavailable(.couldNotDetermine))
    #expect(h.engines.engines.isEmpty)
  }
}

// MARK: - Outbound

@Suite struct CloudSyncControllerOutboundTests {
  @Test func aFullBatchLeavesTheNextPageForTheNextRequest() async throws {
    let h = try await Harness()
    let batchSize = CloudSyncController.maxBatchRecords
    for index in 0..<(batchSize + 3) {
      _ = try await h.core.createTask(title: "Queued task \(index)", notes: "")
    }
    _ = await h.controller.start()
    let pending = try h.core.pendingOutbound()
    let tail = try #require(pending.last)
    try h.core.withStoreCutoverImmediateTransaction { db in
      try db.execute(
        sql: "UPDATE sync_outbox SET entity_type = 'unknown_test_entity' WHERE id = ?",
        arguments: [tail.outboxId])
    }

    let first = await h.batch()
    #expect(first.count == batchSize)
    #expect(try h.core.earliestOutboundRetry() == nil, "building the first batch never decodes its successor")
    await h.controller.handleSentRecords(saved: first, failed: [])
    try h.engine.remove(pendingRecordZoneChanges: first.map { .saveRecord($0.recordID) })

    let followUp = await h.batch()
    #expect(followUp.count == pending.count - batchSize - 1)
    #expect(Set(followUp.map(\.recordID)).isDisjoint(with: first.map(\.recordID)))
    #expect(try h.core.earliestOutboundRetry() != nil, "the next request parks the malformed row")
    await h.controller.stop()
  }

  @Test(.timeLimit(.minutes(1)))
  func replacingTheEngineWhileBuildingABatchLeavesRowsPending() async throws {
    let read = ReviewGate()
    let h = try await Harness(systemFieldsStore: GatedOutboundSystemFields(read: read))
    let task = try await h.core.createTask(title: "Pending after restart", notes: "")
    let name = SyncRecordName.opaque(entityType: EntityName.task, entityId: task.id)
    _ = await h.controller.start()
    let retired = try h.engine

    let building = Task { await h.batch() }
    await read.waitUntilHeld()
    await h.controller.stop()
    _ = await h.controller.start()
    await read.release()

    #expect(try h.engine !== retired)
    #expect(await building.value.isEmpty)
    #expect(await h.controller.inFlight.isEmpty)
    #expect(try h.core.unsyncedOutboundRecordNames().contains(name))
    #expect(await h.batch().contains { $0.recordID.recordName == name })
    await h.controller.stop()
  }

  @Test(.timeLimit(.minutes(1)))
  func retiredEngineCannotPauseUploadsAfterFinishingItsCacheWrite() async throws {
    let write = ReviewGate()
    let h = try await Harness(systemFieldsStore: GatedOutboundSystemFields(write: write))
    let task = try await h.core.createTask(title: "Retry after restart", notes: "")
    let name = SyncRecordName.opaque(entityType: EntityName.task, entityId: task.id)
    _ = await h.controller.start()
    let retired = try h.engine
    let batch = await h.batch()
    let refused = try #require(batch.first { $0.recordID.recordName == name })
    let saved = try #require(batch.first { $0.recordID != refused.recordID })

    let completing = Task {
      await h.controller.handleSentRecords(saved: [saved], failed: [(refused, CKError(.quotaExceeded))])
    }
    await write.waitUntilHeld()
    await h.controller.stop()
    _ = await h.controller.start()
    await write.release()
    await completing.value

    #expect(try h.engine !== retired)
    #expect(!(await h.controller.isHoldingSendsForFullStorage))
    #expect(!(await h.controller.takePendingReport().iCloudStorageFull))
    #expect(await h.batch().contains { $0.recordID == refused.recordID })
    await h.controller.stop()
  }

  @Test func aSavedBatchConfirmsItsOutboxRowsAndCachesSystemFields() async throws {
    let h = try await Harness()
    _ = try await h.core.createTask(title: "Send me", notes: "")
    _ = await h.controller.start()

    let records = await h.batch()
    #expect(!records.isEmpty)
    await h.controller.handleSentRecords(saved: records, failed: [])

    #expect(try h.core.unsyncedOutboundRecordNames().isEmpty)
    #expect(await h.fields.cachedRecordCount() == records.count)
  }

  @Test func onlyPendingRecordNamesAreSent() async throws {
    let h = try await Harness()
    _ = await h.controller.start()
    let engine = try h.engine
    engine.remove(pendingRecordZoneChanges: engine.pendingRecordZoneChanges)
    _ = try await h.core.createTask(title: "Not pending yet", notes: "")

    #expect(await h.batch().isEmpty)
    await h.controller.noteLocalChanges()
    #expect(!(await h.batch()).isEmpty)
  }

  /// A task both devices renamed; `peer`'s record is already on the server.
  /// `localEditsLast` decides whose rename carries the later HLC.
  private func contestedTask(localEditsLast: Bool = false) async throws -> (
    h: Harness, taskID: LorvexTask.ID, local: CKRecord, server: CKRecord
  ) {
    let peer = try await Harness()
    let task = try await peer.core.createTask(title: "Original", notes: "")
    _ = await peer.controller.start()
    let created = await peer.batch()
    await peer.controller.handleSentRecords(saved: created, failed: [])

    let h = try await Harness()
    _ = await h.controller.start()
    await h.controller.handleFetchedRecords(created)
    _ = await h.batch()
    await h.controller.handleSentRecords(saved: [], failed: [])
    let renameLocal = { _ = try await h.core.updateTask(TaskUpdateDraft(id: task.id, title: "Local title")) }
    let renamePeer = { _ = try await peer.core.updateTask(TaskUpdateDraft(id: task.id, title: "Server title")) }
    try await (localEditsLast ? renamePeer : renameLocal)()
    try await Task.sleep(for: .milliseconds(5))
    try await (localEditsLast ? renameLocal : renamePeer)()

    await h.controller.noteLocalChanges()
    await peer.controller.noteLocalChanges()
    let local = try #require(
      await h.batch().first { (try? envelope(of: $0).entityId) == task.id })
    let server = try #require(
      await peer.batch().first { (try? envelope(of: $0).entityId) == task.id })
    return (h, task.id, local, server)
  }

  @Test func aNewerServerEditWinsTheMerge() async throws {
    let (h, taskID, local, server) = try await contestedTask()

    await h.controller.handleSentRecords(
      saved: [], failed: [(local, conflict(client: local, server: server))])

    #expect(try await h.core.loadTask(id: taskID).title == "Server title")
    #expect(
      await h.fields.systemFields(
        accountIdentifier: "account-a", zoneName: CloudSyncController.zoneName,
        recordName: local.recordID.recordName) != nil,
      "the merged server record's system fields are cached after the commit")
  }

  @Test func anOlderServerEditLosesAndTheLocalEditGoesOutAgain() async throws {
    let (h, taskID, local, server) = try await contestedTask(localEditsLast: true)

    await h.controller.handleSentRecords(
      saved: [], failed: [(local, conflict(client: local, server: server))])

    #expect(try await h.core.loadTask(id: taskID).title == "Local title")
    #expect(try h.engine.pendingSaveNames.contains(local.recordID.recordName))
    #expect(!(try h.core.unsyncedOutboundRecordNames().isEmpty))
  }

  @Test func aSemanticReplayOfTheSameEditIsConfirmed() async throws {
    let h = try await Harness()
    _ = try await h.core.createTask(title: "Same", notes: "")
    _ = await h.controller.start()
    let records = await h.batch()
    let record = try #require(records.first)
    let copy = CloudSyncEnvelopeRecord.makeRecord(try envelope(of: record), zoneID: lorvexZone)

    await h.controller.handleSentRecords(
      saved: Array(records.dropFirst()), failed: [(record, conflict(client: record, server: copy))])

    #expect(try h.core.unsyncedOutboundRecordNames().isEmpty)
    #expect(
      await h.fields.systemFields(
        accountIdentifier: "account-a", zoneName: CloudSyncController.zoneName,
        recordName: record.recordID.recordName) != nil)
  }

  @Test func zoneNotFoundBeforeTheZoneExistsRecreatesIt() async throws {
    let h = try await Harness()
    _ = try await h.core.createTask(title: "First", notes: "")
    _ = await h.controller.start()
    let records = await h.batch()
    let error = CKError(.zoneNotFound)

    await h.controller.handleSentRecords(saved: [], failed: records.map { ($0, error) })

    #expect(await h.controller.state == .running)
    #expect(try h.engine.queuesZoneSave)
    #expect(try h.engine.pendingSaveNames.count == records.count)
  }

  @Test func zoneNotFoundAfterTheZoneExistedPausesInsteadOfReuploading() async throws {
    let h = try await Harness()
    _ = try await h.core.createTask(title: "First", notes: "")
    _ = await h.controller.start()
    try h.core.setCloudSyncEngineCheckpoint(.zoneEstablished, value: "1")
    let records = await h.batch()

    await h.controller.handleSentRecords(
      saved: [], failed: records.map { ($0, CKError(.zoneNotFound)) })

    #expect(await h.controller.state == .paused(.userDeletedZone))
    #expect(await h.pause.loadPauseReason() == .userDeletedZone)
    #expect(try h.zoneCheckpoint() == nil)
  }

  @Test func unknownItemForgetsTheCachedRecordAndSendsItAgain() async throws {
    let h = try await Harness()
    let task = try await h.core.createTask(title: "Gone on the server", notes: "")
    _ = await h.controller.start()
    await h.controller.handleSentRecords(saved: await h.batch(), failed: [])
    _ = try await h.core.updateTask(TaskUpdateDraft(id: task.id, title: "Edited"))
    await h.controller.noteLocalChanges()
    let record = try #require(
      await h.batch().first { (try? envelope(of: $0).entityId) == task.id })
    let name = record.recordID.recordName

    await h.controller.handleSentRecords(saved: [], failed: [(record, CKError(.unknownItem))])

    #expect(
      await h.fields.systemFields(
        accountIdentifier: "account-a", zoneName: CloudSyncController.zoneName,
        recordName: name) == nil,
      "a stale change tag would make every retry fail the same way")
    #expect(try h.engine.pendingSaveNames.contains(name))
    #expect(!(try h.core.unsyncedOutboundRecordNames().isEmpty))
  }

  @Test func aNewerLocalEditMadeDuringASendIsQueuedAgain() async throws {
    let h = try await Harness()
    let task = try await h.core.createTask(title: "First", notes: "")
    _ = await h.controller.start()
    let sent = await h.batch()
    let record = try #require(sent.first { (try? envelope(of: $0).entityId) == task.id })
    let name = record.recordID.recordName
    _ = try await h.core.updateTask(TaskUpdateDraft(id: task.id, title: "Second"))
    // CloudKit drops a record from the pending set once it saves it.
    try h.engine.remove(pendingRecordZoneChanges: [.saveRecord(record.recordID)])

    await h.controller.handleSentRecords(saved: sent, failed: [])

    #expect(try h.engine.pendingSaveNames.contains(name), "the newer edit still has to go out")
  }

  @Test func aBatchRefusedAsTooLargeIsSentAgainInSmallerBatches() async throws {
    let h = try await Harness()
    for index in 0..<6 { _ = try await h.core.createTask(title: "Task \(index)", notes: "Notes") }
    _ = await h.controller.start()
    let first = await h.batch()
    #expect(first.count > 3)

    await h.controller.handleSentRecords(
      saved: [], failed: first.map { ($0, CKError(.limitExceeded)) })
    #expect(await h.controller.batchRecordCap == CloudSyncController.maxBatchRecords / 2)
    #expect(try h.engine.pendingSaveNames.isSuperset(of: first.map(\.recordID.recordName)))

    // Refused again and again, the batch shrinks until it fits.
    for _ in 0..<6 {
      let again = await h.batch()
      await h.controller.handleSentRecords(
        saved: [], failed: again.map { ($0, CKError(.limitExceeded)) })
    }
    #expect(await h.controller.batchRecordCap == 1)
    #expect(await h.batch().count == 1)

    // A batch CloudKit takes lets the cap grow back.
    let one = await h.batch()
    await h.controller.handleSentRecords(saved: one, failed: [])
    #expect(await h.controller.batchRecordCap == 2)
  }

  @Test func aLostServerReplyIsSentAgain() async throws {
    let h = try await Harness()
    _ = try await h.core.createTask(title: "Lost reply", notes: "Notes")
    _ = await h.controller.start()
    let records = await h.batch()

    await h.controller.handleSentRecords(
      saved: [], failed: records.map { ($0, CKError(.serverResponseLost)) })

    #expect(try h.engine.pendingSaveNames.isSuperset(of: records.map(\.recordID.recordName)))
    #expect(try h.core.unsyncedOutboundRecordNames().isSuperset(of: records.map(\.recordID.recordName)))
  }

  @Test func quotaExceededKeepsRowsQueuedAndReportsFullStorage() async throws {
    let h = try await Harness()
    _ = try await h.core.createTask(title: "Big", notes: "")
    _ = await h.controller.start()
    let records = await h.batch()

    await h.controller.handleSentRecords(
      saved: [], failed: records.map { ($0, CKError(.quotaExceeded)) })

    #expect(!(try h.core.unsyncedOutboundRecordNames().isEmpty))
    #expect(await h.controller.takePendingReport().iCloudStorageFull)
  }

  @Test func fullStorageHoldsSendsUntilTheHoldEnds() async throws {
    let h = try await Harness()
    let clock = HandClock()
    await h.controller.setClockForTesting { clock.now }
    let big = try await h.core.createTask(title: "Big", notes: "")
    _ = await h.controller.start()
    let records = await h.batch()
    await h.controller.handleSentRecords(
      saved: [], failed: records.map { ($0, CKError(.quotaExceeded)) })
    _ = await h.controller.takePendingReport()

    // A local edit during the hold is queued, but nothing is uploaded.
    let another = try await h.core.createTask(title: "Another", notes: "")
    await h.controller.noteLocalChanges()
    #expect(await h.batch().isEmpty)
    #expect(await h.controller.takePendingReport().iCloudStorageFull, "the report says why")

    clock.advance(by: 301)
    let sent = Set(try await h.batch().map { try envelope(of: $0).entityId })
    #expect(sent.isSuperset(of: [big.id, another.id]), "both tasks go out once the hold ends")
  }

  @Test func theEndOfAStorageHoldSendsWithoutWaitingForAnEdit() async throws {
    let h = try await Harness()
    let clock = HandClock()
    await h.controller.setClockForTesting { clock.now }
    _ = try await h.core.createTask(title: "Big", notes: "")
    _ = await h.controller.start()
    let engine = try h.engine
    let records = await h.batch()
    await h.controller.handleSentRecords(
      saved: [], failed: records.map { ($0, CKError(.quotaExceeded)) })
    let sendsBefore = engine.sendCount

    // Still inside the hold: nothing is asked of the engine.
    await h.controller.resumeSendsAfterStorageHold(engineID: ObjectIdentifier(engine))
    #expect(engine.sendCount == sendsBefore)

    clock.advance(by: 301)
    await h.controller.resumeSendsAfterStorageHold(engineID: ObjectIdentifier(engine))
    #expect(engine.sendCount == sendsBefore + 1)
  }

  @Test func consecutiveStorageRefusalsDoubleTheHoldUntilASaveEndsThem() async throws {
    let h = try await Harness()
    let clock = HandClock()
    await h.controller.setClockForTesting { clock.now }
    _ = try await h.core.createTask(title: "Big", notes: "")
    _ = await h.controller.start()
    func refuse(_ records: [CKRecord]) async {
      await h.controller.handleSentRecords(
        saved: [], failed: records.map { ($0, CKError(.quotaExceeded)) })
    }
    await refuse(await h.batch())
    clock.advance(by: 301)
    await refuse(await h.batch())

    clock.advance(by: 301)
    #expect(await h.batch().isEmpty, "a second refusal holds for ten minutes")
    clock.advance(by: 300)
    let records = await h.batch()
    #expect(!records.isEmpty)

    await h.controller.handleSentRecords(saved: records, failed: [])
    _ = try await h.core.createTask(title: "Another", notes: "")
    await h.controller.noteLocalChanges()
    await refuse(await h.batch())
    clock.advance(by: 301)
    #expect(!(await h.batch().isEmpty), "the save reset the hold to five minutes")
  }

  @Test(.timeLimit(.minutes(1)), arguments: [false, true])
  func parkedEditReturnsToTheEngineWithoutAnotherLocalWrite(restart: Bool) async throws {
    let h = try await Harness()
    let task = try await h.core.createTask(title: "Offline draft", notes: "")
    _ = await h.controller.start()
    let rows = try h.core.pendingOutbound()
    let row = try #require(rows.first { $0.envelope.entityId == task.id })
    let batch = await h.batch()
    let sent = try #require(batch.first { (try? envelope(of: $0).entityId) == task.id })
    for _ in 0..<2 {
      try h.core.recordOutboundFailure(
        outboxId: row.outboxId, error: CKError(.invalidArguments).localizedDescription, kind: .perRecord)
    }

    if !restart {
      await h.controller.setClockForTesting { Date().addingTimeInterval(3599.9) }
    }
    let firstEngine = try h.engine
    firstEngine.remove(pendingRecordZoneChanges: [.saveRecord(sent.recordID)])
    let access = DatabaseSuspension.BackgroundAccess(begin: {}, end: {})
    await DatabaseSuspension.$backgroundAccessOverride.withValue(access) {
      await h.controller.handleSentRecords(
        saved: batch.filter { $0.recordID != sent.recordID },
        failed: [(sent, CKError(.invalidArguments))])
    }

    if restart {
      #expect(await h.controller.outboundRetryDeadline != nil)
      await h.controller.stop()
      #expect(await h.controller.outboundRetryWake == nil)
      let due = try #require(try h.core.earliestOutboundRetry())
      await h.controller.setClockForTesting { due.addingTimeInterval(1) }
      _ = await h.controller.start()
    }

    let current = try h.engine
    // The wake may already have completed before this actor hop.
    if let wake = await h.controller.outboundRetryWake { await wake.value }
    #expect(current.pendingSaveNames.contains(sent.recordID.recordName))
    #expect(try h.core.earliestOutboundRetry() == nil)
    #expect(await h.batch().contains { $0.recordID == sent.recordID })
    #expect(current.fetchCount == 0 && current.sendCount == 0)
    if restart { #expect(!firstEngine.pendingSaveNames.contains(sent.recordID.recordName)) }
    await h.controller.stop()
  }

  @Test func namesWithoutOutboxWorkAreDroppedFromTheEngine() async throws {
    let h = try await Harness()
    _ = await h.controller.start()
    let engine = try h.engine
    let stale = CKRecord.ID(recordName: "stale", zoneID: lorvexZone)
    engine.add(pendingRecordZoneChanges: [.saveRecord(stale)])
    _ = await h.batch()
    #expect(!engine.pendingSaveNames.contains("stale"))
  }
}

// MARK: - Inbound and state

@Suite struct CloudSyncControllerInboundTests {
  @Test func fetchedRecordsApplyAndEstablishTheZone() async throws {
    let source = try await Harness()
    let task = try await source.core.createTask(title: "From a peer", notes: "")
    _ = await source.controller.start()
    let records = await source.batch()

    let h = try await Harness()
    _ = await h.controller.start()
    await h.controller.handleFetchedRecords(records)

    #expect(try await h.core.loadTask(id: task.id).title == "From a peer")
    #expect(try h.zoneCheckpoint() == "1")
    let report = await h.controller.takePendingReport()
    #expect(report.fetchedRecordCount == records.count)
    #expect(report.inbound.appliedEntityTypes.contains(.task))
    #expect(report.inbound.canonicalStateChanged)
  }

  @Test func recordsFetchedAgainChangeNothing() async throws {
    let source = try await Harness()
    _ = try await source.core.createTask(title: "From a peer", notes: "")
    _ = await source.controller.start()
    let records = await source.batch()
    let h = try await Harness()
    _ = await h.controller.start()
    await h.controller.handleFetchedRecords(records)
    _ = await h.controller.takePendingReport()

    // The same records again, as a device's own pushes come back on its next
    // fetch: all held already, so the report gives no surface a reason to
    // reload.
    await h.controller.handleFetchedRecords(records)

    let report = await h.controller.takePendingReport()
    #expect(report.fetchedRecordCount == records.count)
    #expect(report.inbound.appliedEntityTypes.isEmpty)
    #expect(!report.inbound.canonicalStateChanged)
  }

  @Test func recordsOutsideTheLorvexZoneAreIgnored() async throws {
    let h = try await Harness()
    _ = await h.controller.start()
    let other = CKRecordZone.ID(zoneName: "LorvexGeneration-e1-1", ownerName: CKCurrentUserDefaultName)
    let record = CKRecord(
      recordType: CloudSyncEnvelopeRecord.recordType, recordID: .init(recordName: "x", zoneID: other))
    await h.controller.handleFetchedRecords([record])
    #expect(await h.controller.takePendingReport() == .empty)
  }

  @Test func stateIsPersistedUntilAnApplyFails() async throws {
    let h = try await Harness()
    _ = await h.controller.start()
    await h.controller.handleStateUpdate(Data("first".utf8))
    #expect(try h.core.cloudSyncEngineCheckpoint(.engineState) == Data("first".utf8).base64EncodedString())

    await h.controller.markInboundApplyFailedForTesting()
    await h.controller.handleStateUpdate(Data("second".utf8))
    #expect(try h.core.cloudSyncEngineCheckpoint(.engineState) == Data("first".utf8).base64EncodedString())

    await h.controller.setEngineAsideAfterInboundFailure()
    #expect(await h.controller.engine == nil, "the failed engine stops fetching at once")
    #expect(await h.controller.state == .running)

    _ = try? await h.controller.syncNow()
    #expect(h.engines.engines.count == 2, "the next sync rebuilds the engine")
    #expect(try h.engine.initialState == Data("first".utf8))
  }

  @Test func aRebuiltEngineIsGivenTheOutboxAgain() async throws {
    let h = try await Harness()
    _ = await h.controller.start()
    await h.controller.markInboundApplyFailedForTesting()
    await h.controller.setEngineAsideAfterInboundFailure()

    // A local edit lands while the engine is set aside.
    _ = try await h.core.createTask(title: "Written while set aside", notes: "")
    await h.controller.rebuildEngineIfNeeded()

    #expect(h.engines.engines.count == 2)
    #expect(try h.engine.pendingSaveNames.isEmpty == false)
  }

  @Test func aFailedApplyInASyncSetsTheEngineAside() async throws {
    let h = try await Harness()
    _ = await h.controller.start()
    let controller = h.controller
    try h.engine.onFetch = { await controller.markInboundApplyFailedForTesting() }

    await #expect(throws: CloudSyncInboundApplyFailure.self) {
      _ = try await h.controller.syncNow()
    }

    #expect(await h.controller.engine == nil, "set aside without waiting for didFetchChanges")
    #expect(await h.controller.state == .running)
  }

  @Test func aStoppedControllerNeitherPersistsNorApplies() async throws {
    let source = try await Harness()
    _ = try await source.core.createTask(title: "From a peer", notes: "")
    _ = await source.controller.start()
    let records = await source.batch()

    // Stopped is how a controller runs a borrowed deletion engine: events that
    // engine reports must not touch local data.
    let h = try await Harness()
    await h.controller.handleStateUpdate(Data("state".utf8))
    await h.controller.handleFetchedRecords(records)
    #expect(try h.core.cloudSyncEngineCheckpoint(.engineState) == nil)
    #expect(await h.controller.takePendingReport() == .empty)
  }

  @Test func appliedRecordsCacheTheirSystemFields() async throws {
    let source = try await Harness()
    _ = try await source.core.createTask(title: "From a peer", notes: "")
    _ = await source.controller.start()
    let records = await source.batch()

    let h = try await Harness()
    _ = await h.controller.start()
    await h.controller.handleFetchedRecords(records)
    let name = try #require(records.first?.recordID.recordName)
    let cached = await h.fields.systemFields(
      accountIdentifier: "account-a", zoneName: CloudSyncController.zoneName, recordName: name)
    #expect(cached != nil)
  }

  /// A task this device edited, then a peer edited later; the peer's record is fetched before
  /// this device sends. `localEditsLast` flips who edits last.
  private func fetchedOverAnUnsentEdit(localEditsLast: Bool) async throws -> (
    h: Harness, taskID: LorvexTask.ID, name: String
  ) {
    let peer = try await Harness()
    let task = try await peer.core.createTask(title: "Original", notes: "Notes")
    _ = await peer.controller.start()
    let created = await peer.batch()
    await peer.controller.handleSentRecords(saved: created, failed: [])

    let h = try await Harness()
    _ = await h.controller.start()
    await h.controller.handleFetchedRecords(created)
    let renameLocal = { _ = try await h.core.updateTask(TaskUpdateDraft(id: task.id, title: "Local title")) }
    let renamePeer = { _ = try await peer.core.updateTask(TaskUpdateDraft(id: task.id, title: "Server title")) }
    try await (localEditsLast ? renamePeer : renameLocal)()
    try await Task.sleep(for: .milliseconds(5))
    try await (localEditsLast ? renameLocal : renamePeer)()

    await peer.controller.noteLocalChanges()
    let server = try #require(
      await peer.batch().first { (try? envelope(of: $0).entityId) == task.id })
    await peer.controller.handleSentRecords(saved: [server], failed: [])
    let name = server.recordID.recordName
    #expect(try h.core.unsyncedOutboundRecordNames().contains(name))

    await h.controller.handleFetchedRecords([server])
    return (h, task.id, name)
  }

  @Test func aFetchedRecordNewerThanAnUnsentEditLendsItNoChangeTag() async throws {
    let (h, taskID, name) = try await fetchedOverAnUnsentEdit(localEditsLast: false)

    #expect(try await h.core.loadTask(id: taskID).title == "Server title")
    // The older local row would otherwise go out on the fetched tag and replace the
    // newer server record; with no tag its save conflicts and the HLC merge decides.
    #expect(
      await h.fields.systemFields(
        accountIdentifier: "account-a", zoneName: CloudSyncController.zoneName,
        recordName: name) == nil)
  }

  @Test func aFetchedRecordOlderThanAnUnsentEditCachesItsChangeTag() async throws {
    let (h, taskID, name) = try await fetchedOverAnUnsentEdit(localEditsLast: true)

    #expect(try await h.core.loadTask(id: taskID).title == "Local title")
    #expect(
      await h.fields.systemFields(
        accountIdentifier: "account-a", zoneName: CloudSyncController.zoneName,
        recordName: name) != nil)
  }

  @Test func aServerWinnerLendsNoChangeTagToAnOlderEditMadeDuringTheSend() async throws {
    let peer = try await Harness()
    let list = try await peer.core.createList(name: "Original", description: nil)
    _ = await peer.controller.start()
    let created = await peer.batch()
    await peer.controller.handleSentRecords(saved: created, failed: [])

    let h = try await Harness()
    _ = await h.controller.start()
    await h.controller.handleFetchedRecords(created)
    let rename = { (core: SwiftLorvexCoreService, name: String) in
      _ = try await core.updateList(id: list.id, name: name, description: .unset, color: nil, icon: nil)
    }
    try await rename(h.core, "Sent")
    await h.controller.noteLocalChanges()
    let sent = try #require(await h.batch().first { (try? envelope(of: $0).entityId) == list.id })
    // While that save is in flight: an edit here, then a later one on the peer that wins.
    try await rename(h.core, "During the send")
    try await Task.sleep(for: .milliseconds(5))
    try await rename(peer.core, "Server")
    await peer.controller.noteLocalChanges()
    let server = try #require(
      await peer.batch().first { (try? envelope(of: $0).entityId) == list.id })
    await h.fields.clear()

    await h.controller.handleSentRecords(
      saved: [], failed: [(sent, conflict(client: sent, server: server))])

    let name = sent.recordID.recordName
    let newest = try #require(try h.core.newestUnsyncedOutboundVersions()[name])
    #expect(newest < (try envelope(of: server)).version, "the edit made during the send is older")
    // Sent on the server's tag, that older edit would replace the server's record.
    #expect(
      await h.fields.systemFields(
        accountIdentifier: "account-a", zoneName: CloudSyncController.zoneName,
        recordName: name) == nil)
  }

  @Test func aTaskWithAnEmptyNoteIsNotSentBackByTheDeviceThatFetchesIt() async throws {
    let peer = try await Harness()
    let task = try await peer.core.createTask(title: "Quick capture", notes: "")
    _ = await peer.controller.start()
    let created = await peer.batch()

    let h = try await Harness()
    _ = await h.controller.start()
    await h.controller.handleSentRecords(saved: await h.batch(), failed: [])
    await h.controller.handleFetchedRecords(created)

    // The receiver stores the empty note as NULL; the record it fetched says the same.
    let name = try #require(created.first { (try? envelope(of: $0).entityId) == task.id })
      .recordID.recordName
    #expect(!(try h.core.unsyncedOutboundRecordNames().contains(name)))
  }

  @Test(arguments: [false, true])
  func aFetchedRecordThatIsTheQueuedWriteConfirmsItInsteadOfSendingIt(waitingToRetry: Bool) async throws {
    let h = try await Harness()
    let task = try await h.core.createTask(title: "Already up", notes: "Notes")
    _ = await h.controller.start()
    let records = await h.batch()
    let name = try #require(records.first { (try? envelope(of: $0).entityId) == task.id })
      .recordID.recordName
    #expect(try h.core.unsyncedOutboundRecordNames().contains(name))

    if waitingToRetry {
      let pending = try #require(try h.core.pendingOutbound().first { $0.envelope.entityId == task.id })
      for _ in 0..<3 {
        try h.core.recordOutboundFailure(outboxId: pending.outboxId, error: "Record rejected", kind: .perRecord)
      }
      #expect(try h.core.pendingOutbound().allSatisfy { $0.outboxId != pending.outboxId })
      #expect(try h.core.unsyncedOutboundRecordNames().contains(name))
      await h.controller.noteLocalChanges()
      let due = try #require(try h.core.earliestOutboundRetry())
      #expect(await h.controller.outboundRetryDeadline == due)
      #expect(await h.controller.outboundRetryWake != nil)
    }

    // The save landed but its reply was lost, or a full re-upload queued what the zone has:
    // the next fetch brings back exactly the queued write.
    await h.controller.handleFetchedRecords(records)

    #expect(!(try h.core.unsyncedOutboundRecordNames().contains(name)))
    #expect(await h.controller.outboundRetryWake == nil)
    #expect(await h.batch().allSatisfy { $0.recordID.recordName != name })
  }

  @Test(arguments: [false, true])
  func aFetchedRecordWithTheQueuedClockButDamagedContentKeepsTheLocalEdit(onlyVersionField: Bool) async throws {
    let h = try await Harness()
    let task = try await h.core.createTask(title: "Keep my offline draft", notes: "Original")
    _ = await h.controller.start()
    let original = try #require(await h.batch().first { (try? envelope(of: $0).entityId) == task.id })
    let queued = try envelope(of: original)
    var damaged = queued
    if onlyVersionField {
      // Replay comparison normalizes this field. The wire contract still
      // requires it to exist and match the envelope before it can be trusted.
      var payload = try #require(JSONSerialization.jsonObject(with: Data(queued.payload.utf8)) as? [String: Any])
      payload.removeValue(forKey: "version")
      damaged.payload = String(decoding: try JSONSerialization.data(withJSONObject: payload), as: UTF8.self)
    } else {
      damaged.payload = "{}"
    }
    let server = CloudSyncEnvelopeRecord.makeRecord(damaged, zoneID: lorvexZone)
    let name = original.recordID.recordName
    await h.controller.handleFetchedRecords([server])

    #expect(try await h.core.loadTask(id: task.id).title == "Keep my offline draft")
    #expect(try h.core.unsyncedOutboundRecordNames().contains(name))
    #expect(
      await h.fields.systemFields(
        accountIdentifier: "account-a", zoneName: lorvexZone.zoneName, recordName: name) == nil)
    let retry = try #require(await h.batch().first { $0.recordID.recordName == name })
    await h.controller.handleSentRecords(saved: [], failed: [(retry, conflict(client: retry, server: server))])
    let repaired = try #require(await h.batch().first { $0.recordID.recordName == name })
    #expect(try envelope(of: repaired).version > queued.version)
    await h.controller.handleSentRecords(saved: [repaired], failed: [])
    #expect(!(try h.core.unsyncedOutboundRecordNames().contains(name)))
  }

  @Test func aFetchedOlderVersionLeavesTheNewerQueuedWriteToSend() async throws {
    let h = try await Harness()
    let task = try await h.core.createTask(title: "First", notes: "Notes")
    _ = await h.controller.start()
    let first = await h.batch()
    _ = try await h.core.updateTask(TaskUpdateDraft(id: task.id, title: "Second"))

    await h.controller.handleFetchedRecords(first)

    let name = try #require(first.first { (try? envelope(of: $0).entityId) == task.id })
      .recordID.recordName
    #expect(try h.core.unsyncedOutboundRecordNames().contains(name), "the rename still has to go")
  }

  @Test func theNewestUnsentVersionIsReportedPerRecord() async throws {
    let h = try await Harness()
    let task = try await h.core.createTask(title: "First", notes: "")
    _ = try await h.core.updateTask(TaskUpdateDraft(id: task.id, title: "Second"))
    _ = await h.controller.start()
    let records = await h.batch()
    let record = try #require(records.first { (try? envelope(of: $0).entityId) == task.id })

    let versions = try h.core.newestUnsyncedOutboundVersions()
    #expect(versions[record.recordID.recordName] == (try envelope(of: record)).version)

    await h.controller.handleSentRecords(saved: records, failed: [])
    #expect(try h.core.newestUnsyncedOutboundVersions().isEmpty)
  }

  @Test func aFetchedChangelogRecordIsNotCached() async throws {
    let peer = try await Harness()
    _ = try await peer.core.createTask(title: "From a peer", notes: "Notes")
    _ = await peer.controller.start()
    let task = try #require(await peer.batch().first { (try? envelope(of: $0).entityType) == .task })

    let h = try await Harness()
    _ = await h.controller.start()
    let changelog = SyncEnvelope(
      entityType: .aiChangelog, entityId: "00000000-0000-7000-8000-00000000c10c",
      operation: .upsert, version: try Hlc.parseCanonical("1711234567890_0000_a1b2c3d4a1b2c3d4"),
      payloadSchemaVersion: LorvexVersion.payloadSchemaVersion, payload: "{}",
      deviceId: "peer-device")
    let record = CloudSyncEnvelopeRecord.makeRecord(changelog, zoneID: lorvexZone)

    await h.controller.handleFetchedRecords([task, record])

    // A changelog record is never applied or sent from this device, so its tag is never needed.
    #expect(await h.fields.cachedRecordCount() == 1)
    #expect(
      await h.fields.systemFields(
        accountIdentifier: "account-a", zoneName: CloudSyncController.zoneName,
        recordName: record.recordID.recordName) == nil)
  }

  @Test func legacyZonesAreDeletedWhenSeen() async throws {
    let h = try await Harness()
    _ = await h.controller.start()
    let legacy = CKRecordZone.ID(zoneName: "LorvexGeneration-e3-7", ownerName: CKCurrentUserDefaultName)
    await h.controller.handleFetchedDatabaseChanges(modifiedZoneIDs: [legacy, lorvexZone], deletions: [])
    #expect(try h.engine.queuedZoneDeletes() == ["LorvexGeneration-e3-7"])
    #expect(try h.zoneCheckpoint() == "1")
  }

  @Test func aDeletedZonePausesSync() async throws {
    let h = try await Harness()
    _ = await h.controller.start()
    await h.controller.handleFetchedDatabaseChanges(
      modifiedZoneIDs: [], deletions: [(lorvexZone, .deleted)])
    #expect(await h.controller.state == .paused(.userDeletedZone))
    #expect(await h.controller.engine == nil)
  }

  @Test func anEncryptionKeyResetUploadsEverythingAgain() async throws {
    let h = try await Harness()
    _ = await h.controller.start()
    try h.core.setCloudSyncEngineCheckpoint(.zoneEstablished, value: "1")
    await h.controller.handleZoneGone(encryptedDataReset: true)
    _ = await h.controller.start()
    #expect(await h.controller.state == .running)
    #expect(try h.zoneCheckpoint() == "0")
    #expect(await h.pause.loadPauseReason() == nil)
  }

  @Test func failedRecreationLeavesDeletionPauseAndLocalTaskIntact() async throws {
    let h = try await Harness(recreateZone: { zone in
      #expect(zone == lorvexZone)
      throw CKError(.networkUnavailable)
    })
    let task = try await h.core.createTask(title: "Offline draft", notes: "")
    _ = await h.controller.start()
    await h.controller.handleZoneGone(encryptedDataReset: false)
    await #expect(throws: CKError.self) { _ = try await h.controller.reenableAfterCloudDeletion() }
    #expect(await h.controller.currentPauseReason() == .userDeletedZone)
    #expect(await h.controller.state == .paused(.userDeletedZone))
    #expect(try await h.core.loadTask(id: task.id).title == "Offline draft")
  }

  @Test func stoppingWhileRecreatingDoesNotRestartSync() async throws {
    let gate = GatedAccountStatusChecker()
    let h = try await Harness(recreateZone: { _ in _ = try await gate.checkAccountStatus() })
    _ = await h.controller.start()
    await h.controller.handleZoneGone(encryptedDataReset: false)
    let recovery = Task { try await h.controller.reenableAfterCloudDeletion() }
    await gate.waitForLookup()
    await h.controller.stop()
    gate.open()
    #expect(try await recovery.value == .stopped)
    #expect(await h.controller.currentPauseReason() == .userDeletedZone)
  }

  @Test func recreationRequiresConsentForADifferentAccount() async throws {
    let h = try await Harness(recreateZone: { _ in Issue.record("Recreated zone in a different account") })
    _ = await h.controller.start()
    await h.controller.handleZoneGone(encryptedDataReset: false)
    await h.account.set("account-b")
    #expect(try await h.controller.reenableAfterCloudDeletion() == .paused(.accountChanged))
  }

  @Test func reenablingAfterDeletionStartsAFreshZone() async throws {
    let h = try await Harness()
    _ = await h.controller.start()
    await h.controller.handleZoneGone(encryptedDataReset: false)
    let state = try await h.controller.reenableAfterCloudDeletion()
    #expect(state == .running)
    #expect(try h.zoneCheckpoint() == "0")
  }
}

// MARK: - Retired transport

@Suite struct CloudSyncControllerLegacyCleanupTests {
  @Test func theRetiredSubscriptionsAndZonesAreRemovedOnce() async throws {
    let h = try await Harness()
    _ = await h.controller.start()
    let engine = try h.engine
    #expect(engine.deletedSubscriptions == CloudSyncController.legacySubscriptionIDs)
    try h.core.setCloudSyncEngineCheckpoint(.legacyCleanup, value: nil)
    engine.zones = [
      lorvexZone,
      CKRecordZone.ID(zoneName: "LorvexGeneration-e2-4", ownerName: CKCurrentUserDefaultName),
    ]

    await h.controller.cleanUpLegacyTransportIfNeeded()
    await h.controller.cleanUpLegacyTransportIfNeeded()

    #expect(engine.deletedSubscriptions.count == 2 * CloudSyncController.legacySubscriptionIDs.count)
    #expect(engine.queuedZoneDeletes() == ["LorvexGeneration-e2-4"])
    #expect(try h.core.cloudSyncEngineCheckpoint(.legacyCleanup) == "1")
  }
}

// MARK: - Deleting iCloud data

@Suite struct CloudSyncControllerDeletionTests {
  @Test func deletingCloudDataRemovesLorvexAndLegacyZonesThenPauses() async throws {
    let h = try await Harness()
    _ = await h.controller.start()
    let engine = try h.engine
    let legacy = CKRecordZone.ID(zoneName: "LorvexGeneration-e1-2", ownerName: CKCurrentUserDefaultName)
    let unrelated = CKRecordZone.ID(zoneName: "SomethingElse", ownerName: CKCurrentUserDefaultName)
    engine.zones = [lorvexZone, legacy, unrelated]
    let controller = h.controller
    engine.onSend = {
      await controller.handleSentDatabaseChanges(
        savedZoneIDs: [], failedZoneSaves: [], deletedZoneIDs: [lorvexZone, legacy],
        failedZoneDeletes: [:])
    }

    try await h.controller.deleteAllCloudData()

    #expect(Set(engine.queuedZoneDeletes()) == [CloudSyncController.zoneName, "LorvexGeneration-e1-2"])
    #expect(await h.controller.state == .paused(.userDeletedZone))
    #expect(await h.pause.loadPauseReason() == .userDeletedZone)
  }

  @Test func anUnconfirmedDeletionThrowsAndDoesNotPause() async throws {
    let h = try await Harness()
    _ = await h.controller.start()
    try h.engine.zones = [lorvexZone]
    await #expect(throws: CloudSyncCloudDeletionIncomplete.self) {
      try await h.controller.deleteAllCloudData()
    }
    #expect(await h.pause.loadPauseReason() == nil)
  }

  @Test func deletingWhenNothingExistsStillPauses() async throws {
    let h = try await Harness()
    try await h.controller.deleteAllCloudData()
    #expect(await h.controller.state == .paused(.userDeletedZone))
  }
}

// MARK: - Explicit sync

@Suite struct CloudSyncControllerExplicitSyncTests {
  @Test(arguments: [false, true])
  func syncNowFinishesReconciledConflicts(serverAlreadyHasEdit: Bool) async throws {
    let h = try await Harness()
    let task = try await h.core.createTask(title: "Latest title", notes: "")
    _ = await h.controller.start()
    let records = await h.batch()
    let sent = try #require(records.first { (try? envelope(of: $0).entityId) == task.id })
    let server =
      serverAlreadyHasEdit
      ? sent
      : try serverRecord(
        from: envelope(of: sent), title: "Previous title", offsetMs: -10)
    let itemError = conflict(client: sent, server: server)
    let firstSend = OnceFlag()
    let engine = try h.engine
    engine.onSend = { [weak engine] in
      if firstSend.claim() {
        await h.controller.handleSentRecords(
          saved: records.filter { $0.recordID != sent.recordID }, failed: [(sent, itemError)])
        engine?.remove(pendingRecordZoneChanges: [.saveRecord(sent.recordID)])
        throw CKError(.partialFailure, userInfo: [CKPartialErrorsByItemIDKey: [sent.recordID: itemError]])
      }
      let retry = await h.batch()
      #expect(retry.map(\.recordID) == [sent.recordID])
      await h.controller.handleSentRecords(saved: retry, failed: [])
    }

    #expect(try await h.controller.syncNow() != nil)
    #expect(try h.core.unsyncedOutboundRecordNames(includingHeld: true).isEmpty)
    #expect(engine.sendCount == (serverAlreadyHasEdit ? 1 : 2))
    #expect(engine.fetchCount == 1)
  }

  @Test(arguments: [CKError.Code.serverRecordChanged, .quotaExceeded, .batchRequestFailed])
  func syncNowPropagatesUnsettledOrUnrelatedFailures(code: CKError.Code) async throws {
    let h = try await Harness()
    _ = try await h.core.createTask(title: "Keep queued", notes: "")
    _ = await h.controller.start()
    let sent = try #require(await h.batch().first)
    let engine = try h.engine
    let first = OnceFlag()
    engine.onSend = {
      if first.claim() {
        throw CKError(.partialFailure, userInfo: [CKPartialErrorsByItemIDKey: [sent.recordID: CKError(code)]])
      }
      // The engine returns without a save acknowledgement.
    }

    await #expect(throws: CKError.self) { _ = try await h.controller.syncNow() }
    #expect(try h.core.unsyncedOutboundRecordNames(includingHeld: true).contains(sent.recordID.recordName))
    #expect(engine.sendCount == (code == .serverRecordChanged ? 2 : 1))
  }

  @Test func syncNowPreservesOtherFailuresInAConflictedBatch() async throws {
    let h = try await Harness()
    _ = try await h.core.createTask(title: "Keep local edit", notes: "")
    _ = await h.controller.start()
    let sent = try #require(await h.batch().first)
    let sibling = CKRecord.ID(recordName: "another-record", zoneID: lorvexZone)
    let engine = try h.engine
    engine.onSend = {
      throw CKError(
        .partialFailure,
        userInfo: [
          CKPartialErrorsByItemIDKey: [
            sent.recordID: CKError(.serverRecordChanged), sibling: CKError(.quotaExceeded),
          ]
        ])
    }

    await #expect(throws: CKError.self) { _ = try await h.controller.syncNow() }
    #expect(engine.sendCount == 1)
    #expect(try h.core.unsyncedOutboundRecordNames().contains(sent.recordID.recordName))
  }

  @Test func syncNowReturnsWhatItsFetchApplied() async throws {
    let source = try await Harness()
    _ = try await source.core.createTask(title: "Peer task", notes: "")
    _ = await source.controller.start()
    let records = await source.batch()

    let h = try await Harness()
    _ = await h.controller.start()
    let controller = h.controller
    try h.engine.onFetch = { await controller.handleFetchedRecords(records) }

    let report = try #require(try await h.controller.syncNow())
    #expect(report.fetchedRecordCount == records.count)
    #expect(try h.engine.fetchCount == 1)
    #expect(try h.engine.sendCount == 1)
  }

  @Test func aFailedApplyAbortsTheSyncBeforeSending() async throws {
    let h = try await Harness()
    _ = await h.controller.start()
    let controller = h.controller
    try h.engine.onFetch = { await controller.markInboundApplyFailedForTesting() }
    await #expect(throws: CloudSyncInboundApplyFailure.self) {
      _ = try await h.controller.syncNow()
    }
    #expect(h.engines.engines[0].sendCount == 0)
  }

  @Test func syncNowIsNilWhileNotRunning() async throws {
    let h = try await Harness()
    #expect(try await h.controller.syncNow() == nil)
  }
}
