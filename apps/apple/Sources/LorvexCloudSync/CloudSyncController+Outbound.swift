@preconcurrency import CloudKit
import Foundation
import LorvexCore
import LorvexDomain
import LorvexSync

/// Outbound: build record batches from the outbox and commit what CloudKit
/// did with them.
extension CloudSyncController {
  /// CloudKit can throw a partial failure after its delegate has already
  /// reconciled a conflict. Finish the user's send, including any later
  /// batches that the failed send never reached, before reporting its outcome.
  func sendExplicitChanges(on source: any CloudSyncEngineDriving) async throws {
    do {
      try await source.sendChanges(.init())
    } catch let error as CKError {
      try Task.checkCancellation()
      guard engine === source, acceptsSyncTraffic,
        let affected = conflictedRecordNames(in: error)
      else { throw error }

      let outstanding = try store.unsyncedOutboundRecordNames(.all)
      let sendable = try store.unsyncedOutboundRecordNames(.active)
      guard affected.intersection(outstanding).isSubset(of: sendable) else { throw error }
      guard !sendable.isEmpty else { return }

      // The engine can finish the failed send with an empty pending list
      // even though the delegate committed a successor to the outbox.
      source.add(pendingRecordZoneChanges: sendable.map { .saveRecord(recordID($0)) })
      try await source.sendChanges(.init())
      try Task.checkCancellation()
      guard engine === source, acceptsSyncTraffic,
        try affected.isDisjoint(with: store.unsyncedOutboundRecordNames(.all))
      else { throw error }
    }
  }

  private func conflictedRecordNames(in error: CKError) -> Set<String>? {
    guard error.code == .partialFailure, error.retryAfterSeconds == nil,
      let failures = error.partialErrorsByItemID
    else { return nil }
    var names = Set<String>()
    var hasConflict = false
    for (key, failure) in failures {
      guard let id = key as? CKRecord.ID, id.zoneID == zoneID,
        let item = failure as? CKError, item.retryAfterSeconds == nil
      else { return nil }
      switch item.code {
      case .serverRecordChanged: hasConflict = true
      case .batchRequestFailed: break
      default: return nil
      }
      names.insert(id.recordName)
    }
    return hasConflict ? names : nil
  }

  /// The next records to save: the newest envelope of each outbox entity whose
  /// record name the engine has pending, up to the batch limits.
  ///
  /// Only pending record names are sent. A record that failed permanently is
  /// removed from the engine's pending set and is not re-added, so one send
  /// pass cannot retry it in a loop; it is re-added when the local database
  /// next changes or the app next syncs, subject to the outbox retry policy.
  /// Device-local `ai_changelog` rows found on the way are confirmed without
  /// being sent, and pending names that no longer have outbox work are
  /// dropped from the engine.
  ///
  /// Nothing is sent while a storage-full hold lasts
  /// (``holdSendsForFullStorage()``); the pending names stay pending, and the
  /// report says why nothing went out.
  func nextBatch(scope: CKSyncEngine.SendChangesOptions.Scope) async -> [CKRecord] {
    guard state == .running, !isDeletingCloudData, let engine, let accountID else { return [] }
    var pendingNames = Set<String>()
    for change in engine.pendingRecordZoneChanges where scope.contains(change) {
      if case .saveRecord(let id) = change, id.zoneID == zoneID {
        pendingNames.insert(id.recordName)
      }
    }
    guard !pendingNames.isEmpty else { return [] }
    if isHoldingSendsForFullStorage {
      pendingReport.iCloudStorageFull = true
      return []
    }

    // Reading a page can itself park a malformed row.
    defer { refreshOutboundRetryWake(for: engine) }
    var groups: [String: CloudSyncOutboundGroup] = [:]
    var order: [String] = []
    var bytes = 0
    var localOnly: [Int64] = []
    var cursor: Int64?
    var scannedEverything = false
    let now = SyncTimestampFormat.syncTimestampNow()
    // Avoid pulling several batches' payloads into one write transaction.
    // Keep scans of sparse scopes efficient even after CloudKit shrinks a batch.
    let pageLimit = Int64(max(batchRecordCap, 64))
    scan: while true {
      let page: PendingOutboundPage
      do {
        page = try store.pendingOutboundPage(afterOutboxId: cursor, now: now, limit: pageLimit)
      } catch {
        Self.log.error("Reading the outbox failed: \(String(describing: error), privacy: .public)")
        break
      }
      for item in page.envelopes {
        if item.envelope.entityType == .aiChangelog {
          localOnly.append(item.outboxId)
          continue
        }
        let name = SyncRecordName.opaque(
          entityType: item.envelope.entityType.asString, entityId: item.envelope.entityId)
        guard pendingNames.contains(name) else { continue }
        if groups[name] != nil {
          groups[name]?.absorb(item)
          continue
        }
        groups[name] = CloudSyncOutboundGroup(item)
        order.append(name)
        bytes += item.envelope.payload.utf8.count + 512
        if order.count >= batchRecordCap || bytes >= Self.maxBatchBytes { break scan }
      }
      guard let last = page.lastScannedOutboxId else {
        scannedEverything = true
        break
      }
      cursor = last
    }

    if !localOnly.isEmpty {
      _ = try? store.reconcileOutbound(OutboundReconciliationRequest(confirmedOutboxIds: localOnly))
    }
    if scannedEverything {
      let unsynced = (try? store.unsyncedOutboundRecordNames(.active)) ?? pendingNames
      let stale = pendingNames.subtracting(groups.keys).subtracting(unsynced)
      if !stale.isEmpty {
        engine.remove(pendingRecordZoneChanges: stale.map { .saveRecord(recordID($0)) })
      }
    }

    var records: [CKRecord] = []
    records.reserveCapacity(order.count)
    for name in order {
      guard let group = groups[name] else { continue }
      let record = await record(for: group.envelope, accountID: accountID)
      // The cache lookup can outlive this engine. Teardown already cleared
      // its in-flight groups, and the next engine will read the outbox again.
      guard self.engine === engine, acceptsSyncTraffic else { return [] }
      records.append(record)
      inFlight[name] = group
    }
    return records
  }

  /// A `LorvexEntity` record for `envelope`, built on the cached system fields
  /// when there are any so an unchanged server record saves without a conflict.
  func record(for envelope: SyncEnvelope, accountID: String) async -> CKRecord {
    let fresh = CloudSyncEnvelopeRecord.makeRecord(envelope, zoneID: zoneID)
    guard
      let data = await systemFieldsStore.systemFields(
        accountIdentifier: accountID, zoneName: zoneID.zoneName,
        recordName: fresh.recordID.recordName),
      let base = CloudSyncSystemFields.restore(data, expecting: fresh.recordID)
    else { return fresh }
    CloudSyncEnvelopeRecord.restamp(from: fresh, onto: base)
    return base
  }

  /// Commit one sent batch in a single `reconcileOutbound` transaction, then
  /// cache the system fields the commit made current and re-queue the records
  /// that must go out again.
  ///
  /// A record saved, or whose conflict resolved to the server's version, while
  /// an older outbox row was in flight is sent again when a newer local edit
  /// of it is still unsynced after the commit. If the
  /// engine is replaced while this runs (an account change, a stop), the batch
  /// is not committed: its rows stay unsynced and go out on the next engine.
  func handleSentRecords(saved: [CKRecord], failed: [(CKRecord, CKError)]) async {
    guard acceptsSyncTraffic, let accountID, let sendingEngine = engine else { return }
    defer { refreshOutboundRetryWake(for: sendingEngine) }
    var request = OutboundReconciliationRequest()
    var cacheAfterCommit: [CKRecord] = []
    var collisionServerRecords: [Int64: CKRecord] = [:]
    var collisionNames: [Int64: String] = [:]
    var cacheNow: [CKRecord] = []
    var forget = Set<String>()
    var requeue = Set<String>()
    var resolvedFailureNames = Set<String>()
    var zoneMissing = false
    var storageFull = false
    var batchTooLarge = false
    var pushed = 0

    for record in saved where record.recordID.zoneID == zoneID {
      let name = record.recordID.recordName
      cacheAfterCommit.append(record)
      guard let group = inFlight.removeValue(forKey: name) else { continue }
      if CloudSyncEnvelopeRecord.versionString(from: record) == group.envelope.version.description {
        request.confirmedOutboxIds += group.outboxIds
        request.savedEnvelopes.append(group.envelope)
        pushed += 1
      }
    }

    for (record, error) in failed where record.recordID.zoneID == zoneID {
      let name = record.recordID.recordName
      let group = inFlight.removeValue(forKey: name)
      switch error.code {
      case .serverRecordChanged:
        guard let group, let server = error.serverRecord else {
          requeue.insert(name)
          continue
        }
        let client = error.clientRecord ?? record
        switch CloudSyncConflictClassifier.classify(client: client, server: server) {
        case .confirm:
          request.confirmedOutboxIds += group.outboxIds
          request.savedEnvelopes.append(group.envelope)
          cacheAfterCommit.append(server)
          resolvedFailureNames.insert(name)
        case .applyServer(let envelope):
          request.serverWinnerEnvelopes.append(envelope)
          request.confirmedOutboxIds += group.outboxIds
          cacheAfterCommit.append(server)
          resolvedFailureNames.insert(name)
        case .resave:
          requeue.insert(name)
          // Core skips the older delete and sends what is attached to the
          // record again, since the deleting device deleted that too. An older
          // edit of other fields is combined with the one being sent. Until
          // that is saved here the next send must be refused again, so the
          // server's tag waits for it.
          if case .decoded(let envelope) = CloudSyncEnvelopeRecord.decode(server),
            envelope.operation == .delete || ConcurrentEdits.covers(envelope.entityType)
          {
            request.serverWinnerEnvelopes.append(envelope)
            cacheAfterCommit.append(server)
          } else {
            cacheNow.append(server)
          }
        case .collision(let kind):
          request.collisions.append(OutboundCollisionRecord(outboxId: group.sentOutboxId, kind: kind))
          request.confirmedOutboxIds += group.supersededOutboxIds
          collisionServerRecords[group.sentOutboxId] = server
          collisionNames[group.sentOutboxId] = name
        case .park(let raw):
          request.deferredUnknownTypeRecords.append(raw)
          request.failures += group.outboxIds.map {
            OutboundFailureRecord(
              outboxId: $0, error: "waiting for a build that understands a newer server record",
              kind: .transient)
          }
        case .fail(let message):
          request.failures += group.outboxIds.map {
            OutboundFailureRecord(outboxId: $0, error: message, kind: .perRecord)
          }
        }
      case .zoneNotFound, .userDeletedZone:
        if (try? store.cloudSyncEngineCheckpoint(.zoneEstablished)) == "1"
          || error.code == .userDeletedZone
        {
          zoneMissing = true
        } else {
          forget.insert(name)
          requeue.insert(name)
        }
      case .unknownItem:
        forget.insert(name)
        requeue.insert(name)
      case .quotaExceeded:
        storageFull = true
      case .limitExceeded where batchRecordCap > 1:
        // The request as a whole was too large: send it again in a smaller batch.
        batchTooLarge = true
        requeue.insert(name)
      case .batchRequestFailed, .serverResponseLost:
        // Another record failed the atomic batch, or the reply was lost after
        // the server may have saved: send it again; a save that did land comes
        // back as an exact replay and is confirmed.
        requeue.insert(name)
      case .networkFailure, .networkUnavailable, .zoneBusy, .serviceUnavailable,
        .requestRateLimited, .notAuthenticated, .operationCancelled,
        .accountTemporarilyUnavailable:
        // The engine keeps these pending and retries them itself.
        break
      default:
        if let group {
          request.failures += group.outboxIds.map {
            OutboundFailureRecord(outboxId: $0, error: error.localizedDescription, kind: .perRecord)
          }
        }
      }
    }

    if zoneMissing, !isDeletingCloudData {
      await handleZoneGone(encryptedDataReset: false)
      return
    }

    if !cacheNow.isEmpty {
      await cacheSystemFields(of: cacheNow, accountID: accountID)
      guard engine === sendingEngine, acceptsSyncTraffic else { return }
    }
    if !forget.isEmpty {
      await systemFieldsStore.remove(
        recordNames: forget, accountIdentifier: accountID, zoneName: zoneID.zoneName)
      guard engine === sendingEngine, acceptsSyncTraffic else { return }
    }

    if request != OutboundReconciliationRequest() {
      let appliesServerRecords =
        !request.serverWinnerEnvelopes.isEmpty || !request.collisions.isEmpty
      let queuedBefore =
        appliesServerRecords ? try? store.unsyncedOutboundRecordNames(.active) : nil
      do {
        let report = try store.reconcileOutbound(request)
        pendingReport.inbound.accumulate(report.inbound)
        // A reconciled collision queued a successor row, sent against the
        // server's system fields. One Core could not reconcile, or held for a
        // server record it cannot apply yet, waits for the retry policy like
        // any other failed save.
        for (outboxId, server) in collisionServerRecords
        where report.reconciledCollisionOutboxIds.contains(outboxId) {
          cacheAfterCommit.append(server)
          if let name = collisionNames[outboxId] { requeue.insert(name) }
        }
        pendingReport.pushedRecordCount += pushed
        pendingReport.failedPushCount += request.failures.count
        // A record saved, or whose failure resolved to the server's version,
        // while a newer local edit of it was queued still has outbox work.
        let settledNames = Set(saved.map(\.recordID.recordName)).union(resolvedFailureNames)
        if let unsynced = try? store.unsyncedOutboundRecordNames() {
          requeue.formUnion(settledNames.intersection(unsynced))
        }
        // Applying a server record can write records of its own (children sent
        // again, a merge settled for every device). Only those are added: a
        // record that was already queued keeps to the retry policy.
        if let queuedBefore, let queued = try? store.unsyncedOutboundRecordNames(.active) {
          requeue.formUnion(queued.subtracting(queuedBefore))
        }
      } catch {
        // Nothing committed: every row is still unsynced. Send them again.
        Self.log.error("Reconciling a sent batch failed: \(String(describing: error), privacy: .public)")
        requeue.formUnion(saved.map(\.recordID.recordName))
        requeue.formUnion(failed.map(\.0.recordID.recordName))
        requeue.formUnion(collisionNames.values)
        cacheAfterCommit = saved
      }
    }
    let (cacheable, withheld) = recordsSafeToCache(cacheAfterCommit)
    if !cacheable.isEmpty {
      await cacheSystemFields(of: cacheable, accountID: accountID)
      guard engine === sendingEngine, acceptsSyncTraffic else { return }
    }
    if !withheld.isEmpty {
      await systemFieldsStore.remove(
        recordNames: withheld, accountIdentifier: accountID, zoneName: zoneID.zoneName)
      guard engine === sendingEngine, acceptsSyncTraffic else { return }
    }
    if batchTooLarge {
      batchRecordCap = max(1, batchRecordCap / 2)
    } else if !saved.isEmpty {
      batchRecordCap = min(Self.maxBatchRecords, batchRecordCap * 2)
    }
    if storageFull {
      pendingReport.iCloudStorageFull = true
      holdSendsForFullStorage()
    } else if !saved.isEmpty {
      // CloudKit took records, so the account has room again.
      storageFullHoldEnd = nil
      storageFullRefusals = 0
    }
    if !requeue.isEmpty {
      if !forget.isEmpty, (try? store.cloudSyncEngineCheckpoint(.zoneEstablished)) != "1" {
        ensureZoneSaveQueued(on: sendingEngine)
      }
      sendingEngine.add(pendingRecordZoneChanges: requeue.map { .saveRecord(recordID($0)) })
    }
  }

  func cacheSystemFields(of records: [CKRecord], accountID: String) async {
    var entries: [String: Data] = [:]
    for record in records where record.recordID.zoneID == zoneID {
      entries[record.recordID.recordName] = CloudSyncSystemFields.archive(record)
    }
    await systemFieldsStore.storeAll(
      entries, accountIdentifier: accountID, zoneName: zoneID.zoneName)
  }

  // MARK: - Full iCloud storage

  /// How long sends wait after CloudKit refuses a save for full iCloud
  /// storage, given how many refusals came before this one: 5 minutes,
  /// doubling with each consecutive refusal, up to an hour.
  static func storageFullHold(afterRefusals refusals: Int) -> TimeInterval {
    min(300 * pow(2, Double(refusals)), 3600)
  }

  /// CloudKit refused a save because the account's iCloud storage is full.
  /// Until the user frees space, every send would upload all the pending
  /// records only to be refused the same way, so sends wait out a hold that
  /// grows with each consecutive refusal (``storageFullHold(afterRefusals:)``).
  /// Fetches go on. The first send after the hold ends tries again; a send
  /// CloudKit takes, or a new engine, ends the backoff. The engine itself does
  /// not try again when a hold ends (it was told there was nothing to send), so
  /// a timer asks it to (``resumeSendsAfterStorageHold(engineID:)``).
  func holdSendsForFullStorage() {
    let hold = Self.storageFullHold(afterRefusals: storageFullRefusals)
    storageFullHoldEnd = now().addingTimeInterval(hold)
    storageFullRefusals += 1
    guard let engine else { return }
    let engineID = ObjectIdentifier(engine)
    Task { [weak self] in
      try? await Task.sleep(for: .seconds(hold + 1))
      let access = DatabaseSuspension.backgroundAccess
      await access?.begin()
      await self?.resumeSendsAfterStorageHold(engineID: engineID)
      await access?.end()
    }
  }

  /// Sends what waited out a storage-full hold, once the hold has ended, on the
  /// engine that was refused; a replaced engine starts without a hold.
  func resumeSendsAfterStorageHold(engineID: ObjectIdentifier) async {
    guard state == .running, !isDeletingCloudData, let engine,
      ObjectIdentifier(engine) == engineID, storageFullHoldEnd != nil,
      !isHoldingSendsForFullStorage
    else { return }
    await noteLocalChanges()
    try? await engine.sendChanges(.init())
  }

  /// Whether sends are waiting out a storage-full hold.
  var isHoldingSendsForFullStorage: Bool {
    storageFullHoldEnd.map { now() < $0 } ?? false
  }
}
