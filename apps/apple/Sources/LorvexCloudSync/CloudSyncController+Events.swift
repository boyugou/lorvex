@preconcurrency import CloudKit
import Foundation
import LorvexCore
import LorvexDomain
import LorvexSync

/// `CKSyncEngineDelegate`: translate engine events into the controller's
/// handlers. Events from an engine the controller already replaced are
/// ignored, so a torn-down engine can never persist state or apply records.
extension CloudSyncController {
  public func handleEvent(_ event: CKSyncEngine.Event, syncEngine: CKSyncEngine) async {
    switch event {
    case .willFetchChanges, .willFetchRecordZoneChanges, .willSendChanges: return
    default: break
    }
    guard let engine, engine.wraps(syncEngine) else { return }
    await withEngineDatabaseAccess(for: engine) { controller in
      await controller.processEvent(event)
    }
  }

  /// A push and scene teardown have their own execution windows. An engine
  /// callback can arrive outside either. Recheck ownership after acquiring
  /// access because sign-out or reset can replace the engine while we wait.
  @discardableResult
  func withEngineDatabaseAccess<Result: Sendable>(
    for source: any CloudSyncEngineDriving,
    _ operation: @Sendable (isolated CloudSyncController) async -> Result
  ) async -> Result? {
    guard source === engine else { return nil }
    let access = DatabaseSuspension.backgroundAccess
    await access?.begin()
    let result = source === engine ? await operation(self) : nil
    await access?.end()
    return result
  }

  private func processEvent(_ event: CKSyncEngine.Event) async {
    switch event {
    case .stateUpdate(let update):
      handleStateUpdate(try? JSONEncoder().encode(update.stateSerialization))
    case .accountChange(let change):
      let isSignIn: Bool
      if case .signIn = change.changeType { isSignIn = true } else { isSignIn = false }
      await handleEngineAccountChange(isSignIn: isSignIn)
    case .fetchedDatabaseChanges(let changes):
      await handleFetchedDatabaseChanges(
        modifiedZoneIDs: changes.modifications.map(\.zoneID),
        deletions: changes.deletions.map { ($0.zoneID, $0.reason) })
    case .fetchedRecordZoneChanges(let changes):
      await handleFetchedRecords(changes.modifications.map(\.record))
    case .sentDatabaseChanges(let sent):
      await handleSentDatabaseChanges(
        savedZoneIDs: sent.savedZones.map(\.zoneID),
        failedZoneSaves: sent.failedZoneSaves.map { ($0.zone.zoneID, $0.error) },
        deletedZoneIDs: sent.deletedZoneIDs,
        failedZoneDeletes: sent.failedZoneDeletes)
    case .sentRecordZoneChanges(let sent):
      await handleSentRecords(
        saved: sent.savedRecords,
        failed: sent.failedRecordSaves.map { ($0.record, $0.error) })
    case .didFetchChanges:
      handleDidFetchChanges()
    case .didSendChanges:
      if explicitSyncs == 0 { publish(takePendingReport()) }
    case .didFetchRecordZoneChanges(let fetched):
      await handleDidFetchRecordZoneChanges(zoneID: fetched.zoneID, error: fetched.error)
    case .willFetchChanges, .willFetchRecordZoneChanges, .willSendChanges:
      break
    @unknown default:
      break
    }
  }

  public func nextRecordZoneChangeBatch(
    _ context: CKSyncEngine.SendChangesContext, syncEngine: CKSyncEngine
  ) async -> CKSyncEngine.RecordZoneChangeBatch? {
    guard let engine, engine.wraps(syncEngine), acceptsSyncTraffic else { return nil }
    let records = await withEngineDatabaseAccess(for: engine) { controller in
      await controller.nextBatch(scope: context.options.scope)
    }
    guard self.engine === engine, acceptsSyncTraffic, let records, !records.isEmpty else { return nil }
    return CKSyncEngine.RecordZoneChangeBatch(recordsToSave: records)
  }

  /// Only Lorvex's zone is ever fetched; zones of the retired transport are
  /// deleted, not downloaded.
  public func nextFetchChangesOptions(
    _ context: CKSyncEngine.FetchChangesContext, syncEngine: CKSyncEngine
  ) async -> CKSyncEngine.FetchChangesOptions {
    var options = context.options
    options.scope = .zoneIDs([zoneID])
    return options
  }

  // MARK: - State

  /// Whether the current engine may apply, send, or persist anything: only
  /// while sync runs. An engine borrowed to delete iCloud data while sync is
  /// off or paused only deletes.
  var acceptsSyncTraffic: Bool {
    state == .running && !isDeletingCloudData
  }

  func handleStateUpdate(_ serialization: Data?) {
    guard acceptsSyncTraffic, !inboundApplyFailed, let serialization else { return }
    do {
      try store.setCloudSyncEngineCheckpoint(
        .engineState, value: serialization.base64EncodedString())
    } catch {
      Self.log.error("Persisting engine state failed: \(String(describing: error), privacy: .public)")
    }
  }

  func handleDidFetchChanges() {
    finishPushWaiters(inboundApplyFailed ? .failed : automaticFetchResult)
    automaticFetchResult = .noData
    if inboundApplyFailed {
      Task { await self.setEngineAsideAfterInboundFailure() }
    } else if acceptsSyncTraffic {
      engineRebuildAttempts = 0
    }
    if explicitSyncs == 0 { publish(takePendingReport()) }
  }

  // MARK: - Database changes

  func handleFetchedDatabaseChanges(
    modifiedZoneIDs: [CKRecordZone.ID],
    deletions: [(CKRecordZone.ID, CKDatabase.DatabaseChange.Deletion.Reason)]
  ) async {
    if modifiedZoneIDs.contains(zoneID) { markZoneEstablished() }
    let legacy = modifiedZoneIDs.filter { $0.zoneName.hasPrefix(Self.legacyZonePrefix) }
    if !legacy.isEmpty { engine?.add(pendingDatabaseChanges: legacy.map { .deleteZone($0) }) }
    guard let deletion = deletions.first(where: { $0.0 == zoneID }), !isDeletingCloudData else {
      return
    }
    await handleZoneGone(encryptedDataReset: deletion.1 == .encryptedDataReset)
  }

  /// A zone fetch reported that Lorvex's established zone no longer exists:
  /// it was deleted from another device or from iCloud settings. A device that
  /// only reads would otherwise learn this only at its next save.
  func handleDidFetchRecordZoneChanges(zoneID fetchedZoneID: CKRecordZone.ID, error: CKError?)
    async
  {
    guard fetchedZoneID == zoneID, let error, !isDeletingCloudData, acceptsSyncTraffic else { return }
    automaticFetchResult = .combine(automaticFetchResult, .failed)
    guard error.code == .zoneNotFound || error.code == .userDeletedZone,
      (try? store.cloudSyncEngineCheckpoint(.zoneEstablished)) == "1"
    else { return }
    await handleZoneGone(encryptedDataReset: false)
  }

  func handleSentDatabaseChanges(
    savedZoneIDs: [CKRecordZone.ID],
    failedZoneSaves: [(CKRecordZone.ID, CKError)],
    deletedZoneIDs: [CKRecordZone.ID],
    failedZoneDeletes: [CKRecordZone.ID: CKError]
  ) async {
    if savedZoneIDs.contains(zoneID) { markZoneEstablished() }
    if deletedZoneIDs.contains(zoneID) || failedZoneDeletes[zoneID]?.code == .zoneNotFound {
      cloudDeletionConfirmed = true
    }
    for (zone, error) in failedZoneSaves where zone == zoneID {
      Self.log.error("Creating the Lorvex zone failed: \(error.localizedDescription, privacy: .public)")
    }
  }

  /// Lorvex's zone is gone. A key reset lost the data, so it is uploaded
  /// again at once; any other deletion was the user's choice and pauses sync
  /// until they turn it back on.
  func handleZoneGone(encryptedDataReset: Bool) async {
    if encryptedDataReset {
      supersedeEvaluation()
      await tearDownEngine(waitForCancellation: false)
      do {
        try await resetZoneState()
      } catch {
        state = .failed(String(describing: error))
        return
      }
      requestStartForCurrentGeneration()
    } else {
      do {
        try await enterUserDeletedZonePause(waitForCancellation: false)
      } catch {
        state = .failed(String(describing: error))
      }
    }
  }

  // MARK: - Inbound records

  /// Applies one fetched batch in a single Core transaction, then caches the
  /// system fields of its applied records so the next local edit of those
  /// records saves against the current server version. A record whose server
  /// copy is newer than every row of it this device still has to send is the
  /// exception (``namesNewerThanTheirUnsentRows(_:)``), and records this device
  /// never saves (an `ai_changelog` record, a parked schema-ahead one) are not
  /// cached, since the cache file is rewritten whole. A failed apply sets
  /// `inboundApplyFailed`: no later engine state is persisted, and the engine
  /// is rebuilt from the last persisted state so the batch is fetched again.
  func handleFetchedRecords(_ records: [CKRecord]) async {
    guard acceptsSyncTraffic, !inboundApplyFailed else { return }
    var envelopes: [SyncEnvelope] = []
    var applied: [CKRecord] = []
    var raws: [RawEnvelopeFields] = []
    var undecodable = 0
    var fetched = 0
    for record in records where record.recordID.zoneID == zoneID {
      fetched += 1
      switch CloudSyncEnvelopeRecord.decode(record) {
      case .decoded(let envelope):
        if envelope.entityType != .aiChangelog {
          envelopes.append(envelope)
          applied.append(record)
        }
      case .unknownEntityType(let raw):
        if raw.entityType != EntityName.aiChangelog { raws.append(raw) }
      case .corrupt:
        undecodable += 1
      case .foreign:
        break
      }
    }
    guard fetched > 0 else { return }
    markZoneEstablished()
    pendingReport.fetchedRecordCount += fetched
    guard !envelopes.isEmpty || !raws.isEmpty || undecodable > 0 else { return }
    do {
      let report = try store.applyFetchedRecords(envelopes, parking: raws, undecodable: undecodable)
      pendingReport.inbound.accumulate(report)
      if report.applied > 0 || report.deferred > 0 || report.drainReplayed > 0 || report.remapped > 0 {
        automaticFetchResult = .newData
      }
      if let accountID {
        let withheld = namesNewerThanTheirUnsentRows(envelopes)
        await cacheSystemFields(
          of: applied.filter { !withheld.contains($0.recordID.recordName) }, accountID: accountID)
        if !withheld.isEmpty {
          await systemFieldsStore.remove(
            recordNames: withheld, accountIdentifier: accountID, zoneName: zoneID.zoneName)
        }
      }
      // The server already holds the write a queued row would send (a full
      // re-upload of records the zone has, or a save whose reply was lost):
      // confirm the row instead of uploading it again. The engine drops the
      // name once no outbox work is left for it.
      if let held = try? store.unsyncedOutboxIdsHeldByServer(envelopes), !held.isEmpty {
        _ = try? store.reconcileOutbound(OutboundReconciliationRequest(confirmedOutboxIds: held))
      }
    } catch {
      inboundApplyFailed = true
      Self.log.error("Applying fetched records failed: \(String(describing: error), privacy: .public)")
      // Set the engine aside now rather than waiting for `.didFetchChanges`,
      // which a cancelled or failed fetch may never deliver.
      Task { await self.setEngineAsideAfterInboundFailure() }
    }
  }

  /// Record names among the fetched `envelopes` whose server version is newer
  /// than every unsynced outbox row of the same entity.
  ///
  /// Those rows predate what the server holds, so they must not go out on the
  /// change tag this fetch carries: the save would pass the
  /// `.ifServerRecordUnchanged` barrier and replace the newer server record
  /// with an older version, which a device that later fetches only that record
  /// would keep. With no cached tag the save comes back `serverRecordChanged`
  /// and the HLC conflict path resolves it. A row newer than the fetched
  /// version (a later local edit, or the join this apply re-emitted) is sent
  /// on the fresh tag as usual. If the outbox cannot be read, no fetched tag is
  /// trusted.
  func namesNewerThanTheirUnsentRows(_ envelopes: [SyncEnvelope]) -> Set<String> {
    let names = envelopes.map {
      SyncRecordName.opaque(entityType: $0.entityType.asString, entityId: $0.entityId)
    }
    guard let unsent = try? store.newestUnsyncedOutboundVersions() else { return Set(names) }
    var withheld = Set<String>()
    for (name, envelope) in zip(names, envelopes) {
      if let local = unsent[name], local < envelope.version { withheld.insert(name) }
    }
    return withheld
  }

  /// `records` without those whose version is newer than every unsynced outbox
  /// row of the same record, and the names left out: the same rule as
  /// ``namesNewerThanTheirUnsentRows(_:)``, for the server records a send
  /// returned. An edit made while the save was in flight can carry an older
  /// clock than the server record that won (another device's clock ahead of
  /// this one's), and must not go out on that record's tag.
  func recordsSafeToCache(_ records: [CKRecord]) -> (safe: [CKRecord], withheld: Set<String>) {
    guard !records.isEmpty else { return ([], []) }
    guard let unsent = try? store.newestUnsyncedOutboundVersions() else {
      return ([], Set(records.map(\.recordID.recordName)))
    }
    var safe: [CKRecord] = []
    var withheld = Set<String>()
    for record in records {
      let name = record.recordID.recordName
      if let local = unsent[name],
        let text = CloudSyncEnvelopeRecord.versionString(from: record),
        let version = try? Hlc.parseCanonical(text), local < version
      {
        withheld.insert(name)
      } else {
        safe.append(record)
      }
    }
    return (safe, withheld)
  }
}
