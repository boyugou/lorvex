import Foundation
import LorvexCloudSync
import LorvexDomain
import LorvexSync
import MCP
import Testing

@testable import LorvexApple
@testable import LorvexCore
@testable import LorvexMCPHost
@testable import LorvexMobile

// MARK: - Status report aggregation

@Test
func cloudSyncStatusReportSummaryWhenOffMode() {
  let report = CloudSyncStatusReport(
    mode: .off,
    accountAvailability: .noAccount,
    pauseReason: nil,
    lastPushAt: nil,
    lastPushError: nil,
    lastPullAt: nil,
    lastPullError: nil,
    pendingCount: 0
  )
  #expect(report.localizedSettingsSummary == "iCloud Sync is off.")
  #expect(report.isOperational == false)
}

@Test
func cloudSyncStatusReportSummaryWhenLiveModeNoAccount() {
  let report = CloudSyncStatusReport(
    mode: .live,
    accountAvailability: .noAccount,
    pauseReason: nil,
    lastPushAt: nil,
    lastPushError: nil,
    lastPullAt: nil,
    lastPullError: nil,
    pendingCount: 0
  )
  #expect(report.localizedSettingsSummary?.contains("iCloud") == true)
  #expect(report.isOperational == false)
}

@Test
func cloudSyncStatusReportIsOperationalWhenLiveAndAvailable() {
  let report = CloudSyncStatusReport(
    mode: .live,
    accountAvailability: .available,
    pauseReason: nil,
    lastPushAt: Date(timeIntervalSinceNow: -60),
    lastPushError: nil,
    lastPullAt: Date(timeIntervalSinceNow: -30),
    lastPullError: nil,
    pendingCount: 2
  )
  #expect(report.isOperational == true)
  #expect(report.localizedSettingsSummary == nil)
}

@Test
func completedCloudSyncTimeAdvancesAndNeverReadsAsFuture() {
  let completed = Date(timeIntervalSince1970: 1_000)
  #expect(cloudSyncRelativeDateString(for: completed, now: completed) == "now")
  #expect(cloudSyncRelativeDateString(for: completed, now: completed.addingTimeInterval(15)) == "15s ago")
  #expect(cloudSyncRelativeDateString(for: completed, now: completed.addingTimeInterval(-15)) == "now")
}

@Test
func cloudSyncStatusReportIsNotOperationalWhenDurablyPaused() {
  // A standing pause (account changed / zone deleted) stops sync
  // until the user acts. Even under `.live` mode with an available account, the
  // report must read NOT operational so the Settings icon doesn't show green over
  // the "Sync Paused" notice.
  for reason in CloudSyncPauseReason.allCases {
    let report = CloudSyncStatusReport(
      mode: .live,
      accountAvailability: .available,
      pauseReason: reason,
      lastPushAt: Date(timeIntervalSinceNow: -60),
      lastPushError: nil,
      lastPullAt: Date(timeIntervalSinceNow: -30),
      lastPullError: nil,
      pendingCount: 0
    )
    #expect(report.isOperational == false, "paused (\(reason)) must not read operational")
  }
}

@Test
func cloudSyncStatusReportReflectsPushErrorAndPullError() {
  let report = CloudSyncStatusReport(
    mode: .live,
    accountAvailability: .available,
    pauseReason: nil,
    lastPushAt: nil,
    lastPushError: "Network error",
    lastPullAt: nil,
    lastPullError: "Token expired",
    pendingCount: 0
  )
  #expect(report.lastPushError == "Network error")
  #expect(report.lastPullError == "Token expired")
}

// MARK: - Account availability user-facing messages

@Test
func cloudKitAccountAvailabilityUserFacingMessages() {
  #expect(CloudKitAccountAvailability.noAccount.userFacingMessage.contains("No iCloud"))
  #expect(CloudKitAccountAvailability.restricted.userFacingMessage.contains("restricted"))
  #expect(CloudKitAccountAvailability.available.userFacingMessage.contains("available"))
}

// MARK: - AppStore cloudSyncStatusReport derivation

@MainActor
@Test
func appStoreCloudSyncStatusReportDerivesFromSyncStorage() async throws {
  let store = AppStore(
    core: try await makeSeededInMemoryCore(),
    widgetSnapshotPublisher: RecordingWidgetSnapshotPublisher(),
    cloudSyncMode: .live
  )
  await store.refresh()

  let report = store.cloudSyncStatusReport
  #expect(report.mode == .live)
  // accountAvailability defaults to .couldNotDetermine (no real CKContainer in tests).
  #expect(report.accountAvailability == .couldNotDetermine)
  // No coordinator is wired (SwiftLorvexCoreService does not support envelope
  // sync and no CK container exists), so no cycle has run.
  #expect(report.lastPullAt == nil)
}

@MainActor
@Test
func macCloudStatusTracksRejectedUploadAndRecoveryWhileSettingsIsOpen() async throws {
  let core = try makeInMemoryCore()
  let store = AppStore(
    core: core, widgetSnapshotPublisher: RecordingWidgetSnapshotPublisher(),
    cloudSyncMode: .live)
  let task = try await core.createTask(title: "Retry on Mac", notes: "")
  let row = try #require(try core.pendingOutbound().first { $0.envelope.entityId == task.id })
  await store.loadRuntimeDiagnostics()
  store.cloudKitAccountAvailability = .available
  try core.recordOutboundFailure(outboxId: row.outboxId, error: "temporary outage", kind: .transient)
  await store.handleCompletedCloudSyncReport(
    .init(
      pushedRecordCount: 0, failedPushCount: 1, fetchedRecordCount: 0, inbound: .init()))
  #expect(store.cloudSyncStatusReport.pendingCount == 1)
  #expect(store.cloudSyncStatusReport.activity(for: store.runtimeDiagnostics?.sync) == .waiting)
  #expect(store.cloudSyncStatusReport.lastPushAt == nil)

  try core.markOutboundSynced(outboxIds: [row.outboxId])
  await store.handleCompletedCloudSyncReport(
    .init(
      pushedRecordCount: 1, failedPushCount: 0, fetchedRecordCount: 0, inbound: .init()))
  #expect(store.cloudSyncStatusReport.activity(for: store.runtimeDiagnostics?.sync) == .upToDate)
  let uploadedAt = try #require(store.cloudSyncStatusReport.lastPushAt)
  await store.handleCompletedCloudSyncReport(.empty)
  #expect(store.cloudSyncStatusReport.lastPushAt == uploadedAt)
}

@MainActor
@Test
func cloudStatusWaitsForIncomingChecklistOnBothPlatforms() async throws {
  let sender = try makeInMemoryCore()
  let task = try await sender.createTask(title: "Pack for the trip", notes: "")
  _ = try await sender.addTaskChecklistItem(taskID: task.id, text: "Bring the adapter")
  let outgoing = try sender.pendingOutbound().map(\.envelope)
  let parent = try #require(outgoing.first { $0.entityType == .task && $0.entityId == task.id })
  let checklist = try #require(outgoing.first { $0.entityType == .taskChecklistItem })

  let receiver = try makeInMemoryCore()
  let mac = AppStore(
    core: receiver, widgetSnapshotPublisher: RecordingWidgetSnapshotPublisher(),
    cloudSyncMode: .live)
  let mobile = MobileStore(core: receiver, cloudSyncMode: .live)
  await mac.loadRuntimeDiagnostics()
  await mobile.refreshSyncStatus()
  mac.cloudKitAccountAvailability = .available

  let deferred = try receiver.applyFetchedRecords([checklist], parking: [], undecodable: 0)
  #expect(deferred.deferred == 1)
  let incomplete = CloudSyncCycleReport(
    pushedRecordCount: 0, failedPushCount: 0, fetchedRecordCount: 1, inbound: deferred)
  await mac.handleCompletedCloudSyncReport(incomplete)
  await mobile.handleEngineCloudSyncReport(incomplete)
  #expect(mac.cloudSyncStatusReport.pendingCount == 0)
  #expect(mobile.mobileCloudSyncStatusReport.pendingCount == 0)
  #expect(mac.runtimeDiagnostics?.sync.inboundDeferredCount == 1)
  #expect(mobile.syncStatus?.inboundDeferredCount == 1)
  #expect(mobile.syncStatus?.incomingChangeWarning == nil)
  #expect(mac.cloudSyncStatusReport.activity(for: mac.runtimeDiagnostics?.sync) == .waiting)
  #expect(mobile.cloudSyncActivityState == .waiting)

  let replayed = try receiver.applyFetchedRecords([parent], parking: [], undecodable: 0)
  #expect(replayed.drainReplayed == 1)
  let complete = CloudSyncCycleReport(
    pushedRecordCount: 0, failedPushCount: 0, fetchedRecordCount: 1, inbound: replayed)
  await mac.handleCompletedCloudSyncReport(complete)
  await mobile.handleEngineCloudSyncReport(complete)
  #expect(mac.runtimeDiagnostics?.sync.inboundDeferredCount == 0)
  #expect(mobile.syncStatus?.inboundDeferredCount == 0)
  #expect(mac.cloudSyncStatusReport.activity(for: mac.runtimeDiagnostics?.sync) == .upToDate)
  #expect(mobile.cloudSyncActivityState == .upToDate)
}

@MainActor
@Test
func cloudStatusTracksRejectedTaskUntilAReplacementArrives() async throws {
  let sender = try makeInMemoryCore()
  let task = try await sender.createTask(title: "Review notes", notes: "")
  let sibling = try await sender.createTask(title: "Make tea", notes: "")
  let outgoing = try sender.pendingOutbound().map(\.envelope)
  let stale = try #require(outgoing.first { $0.entityType == .task && $0.entityId == task.id })
  let other = try #require(outgoing.first { $0.entityType == .task && $0.entityId == sibling.id })
  // Use real successive writes. A task payload carries register versions
  // that cannot be moved backward just by changing its envelope clock.
  try sender.markOutboundSynced(outboxIds: sender.pendingOutbound().map(\.outboxId))
  _ = try await sender.updateTask(TaskUpdateDraft(id: task.id, priority: .p1))
  var rejected = try #require(try sender.pendingOutbound().first { $0.envelope.entityId == task.id }?.envelope)
  try sender.markOutboundSynced(outboxIds: sender.pendingOutbound().map(\.outboxId))
  _ = try await sender.updateTask(TaskUpdateDraft(id: task.id, priority: .p2))
  let good = try #require(try sender.pendingOutbound().first { $0.envelope.entityId == task.id }?.envelope)
  #expect(stale.version < rejected.version && rejected.version < good.version)
  rejected.payload = "{}"
  try rejected.validate().get()

  let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
  try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
  defer { try? FileManager.default.removeItem(at: directory) }
  let path = directory.appendingPathComponent("sync.sqlite").path
  let receiver = SwiftLorvexCoreService(databasePath: path)
  let mac = AppStore(
    core: receiver, widgetSnapshotPublisher: RecordingWidgetSnapshotPublisher(),
    cloudSyncMode: .live)
  let mobile = MobileStore(core: receiver, cloudSyncMode: .live)
  await mac.loadRuntimeDiagnostics()
  await mobile.refreshSyncStatus()
  mac.cloudKitAccountAvailability = .available

  func deliver(_ page: [SyncEnvelope]) async throws -> InboundApplyReport {
    let inbound = try receiver.applyFetchedRecords(page, parking: [], undecodable: 0)
    let report = CloudSyncCycleReport(
      pushedRecordCount: 0, failedPushCount: 0, fetchedRecordCount: page.count, inbound: inbound)
    await mac.handleCompletedCloudSyncReport(report)
    await mobile.handleEngineCloudSyncReport(report)
    return inbound
  }

  let mixed = try await deliver([rejected, other])
  #expect(mixed.applied == 1 && mixed.undecodable == 1)
  #expect(mac.cloudSyncStatusReport.activity(for: mac.runtimeDiagnostics?.sync) == .waiting)
  #expect(mobile.cloudSyncActivityState == .waiting)
  _ = try await deliver([rejected])
  _ = try await deliver([])
  #expect(mobile.syncStatus?.inboundQuarantinedCount == 1)

  let earlier = try await deliver([stale])
  #expect(earlier.applied == 1 && earlier.undecodable == 0)
  #expect(mac.runtimeDiagnostics?.sync.inboundQuarantinedCount == 1)
  #expect(mac.runtimeDiagnostics?.sync.incomingChangeWarning?.contains("iCloud") == true)
  let reopened = MobileStore(core: SwiftLorvexCoreService(databasePath: path), cloudSyncMode: .live)
  await reopened.refreshSyncStatus()
  await reopened.handleEngineCloudSyncReport(.empty)
  #expect(reopened.cloudSyncActivityState == .waiting)
  let recovered = try await deliver([good])
  #expect(recovered.applied == 1)
  #expect(mobile.syncStatus?.inboundQuarantinedCount == 0)
  #expect(mobile.syncStatus?.incomingChangeWarning == nil)
  #expect(mobile.cloudSyncActivityState == .upToDate)
  #expect(mac.cloudSyncStatusReport.activity(for: mac.runtimeDiagnostics?.sync) == .upToDate)
}

@MainActor
@Test
func cloudStatusTracksRejectedVersionsOnlyWhenThePageCommits() async throws {
  enum Failure: Error { case checkpoint }
  let sender = try makeInMemoryCore()
  let task = try await sender.createTask(title: "Return the book", notes: "")
  let original = try #require(try sender.pendingOutbound().first { $0.envelope.entityId == task.id }?.envelope)
  let receiver = try makeInMemoryCore()
  var invalid = original
  invalid.payload = "{}"
  do {
    _ = try receiver.applyInboundAttempt([invalid], undecodable: 0) { _, complete in
      #expect(!complete)
      throw Failure.checkpoint
    }
    Issue.record("The forced checkpoint failure should abort the page")
  } catch Failure.checkpoint {}
  let afterRollback = try await receiver.loadSyncStatus()
  #expect(afterRollback.inboundQuarantinedCount == 0)

  // A transport count and untrusted wire identity must never invent a slot.
  var anonymous = invalid
  anonymous.entityId = ""
  let malformed = try receiver.applyFetchedRecords([anonymous], parking: [], undecodable: 1)
  #expect(malformed.undecodable == 2)
  let untracked = try await receiver.loadSyncStatus()
  #expect(untracked.inboundQuarantinedCount == 0)

  let mobile = MobileStore(core: receiver, cloudSyncMode: .live)
  await mobile.refreshSyncStatus()
  let rejection = try receiver.applyInbound([invalid], undecodable: 0)
  // An outbound conflict can deliver a server winner without a fetch.
  await mobile.handleEngineCloudSyncReport(
    .init(
      pushedRecordCount: 0, failedPushCount: 0, fetchedRecordCount: 0, inbound: rejection))
  #expect(mobile.syncStatus?.inboundQuarantinedCount == 1)
  #expect(mobile.cloudSyncActivityState == .waiting)
  let accepted = try receiver.applyInbound([original], undecodable: 0)
  #expect(accepted.applied == 1)
  let resolved = try await receiver.loadSyncStatus()
  #expect(resolved.inboundQuarantinedCount == 0)
}

@MainActor
@Test
func quarantinedIncomingVersionsRemainVisibleUntilReplacementArrives() async throws {
  let sender = try makeInMemoryCore()
  let task = try await sender.createTask(title: "Review the itinerary", notes: "")
  let parent = try #require(try sender.pendingOutbound().first { $0.envelope.entityId == task.id }?.envelope)
  let receiver = try makeInMemoryCore()
  try receiver.write { db in
    try db.execute(
      sql: """
        INSERT INTO sync_quarantine_blocklist (entity_type, entity_id, version, quarantined_at)
        VALUES ('task', ?, '1711234567891_0000_b1c2d3e4b1c2d3e4', strftime('%Y-%m-%dT%H:%M:%fZ', 'now')),
               ('task', ?, '1711234567891_0001_b1c2d3e4b1c2d3e4', strftime('%Y-%m-%dT%H:%M:%fZ', 'now'))
        """, arguments: [task.id, task.id])
  }

  let bridge = CoreBridgeClient(databasePath: nil, service: receiver)
  let registry = ToolRegistry(coreBridge: bridge)
  let mobile = MobileStore(core: receiver, cloudSyncMode: .live)
  await mobile.refreshSyncStatus()
  await mobile.handleEngineCloudSyncReport(.empty)
  #expect(mobile.cloudSyncActivityState == .waiting)

  let blocked = try await mcpRegistryCall(registry, tool: "get_sync_status")
  #expect(blocked.structuredContent?.objectValue?["inbound_deferred_count"] == .int(0))
  #expect(blocked.structuredContent?.objectValue?["inbound_quarantined_count"] == .int(2))
  #expect(blocked.structuredContent?.objectValue?["pending_count"] == .int(0))

  let replacement = try receiver.applyFetchedRecords([parent], parking: [], undecodable: 0)
  #expect(replacement.applied == 1)
  await mobile.handleEngineCloudSyncReport(
    .init(
      pushedRecordCount: 0, failedPushCount: 0, fetchedRecordCount: 1, inbound: replacement))
  #expect(mobile.cloudSyncActivityState == .upToDate)
  let recovered = try await mcpRegistryCall(registry, tool: "get_sync_status")
  #expect(recovered.structuredContent?.objectValue?["inbound_quarantined_count"] == .int(0))
}

@MainActor
@Test
func mobileStatusRefreshesWhenACycleOnlyParksAnUnknownRecord() async throws {
  let receiver = try makeInMemoryCore()
  let mobile = MobileStore(core: receiver, cloudSyncMode: .live)
  await mobile.refreshSyncStatus()
  await mobile.handleEngineCloudSyncReport(.empty)
  #expect(mobile.cloudSyncActivityState == .upToDate)

  let raw = RawEnvelopeFields(
    entityType: "future_planning_record", entityId: "01966a3f-7c8b-7d4e-8f3a-00000000a702",
    operation: "upsert", version: "1711234567891_0000_b1c2d3e4b1c2d3e4",
    payloadSchemaVersion: LorvexVersion.payloadSchemaVersion + 1,
    payload: #"{"future_field":"retained"}"#, deviceId: "future-device")
  let parked = try receiver.applyFetchedRecords([], parking: [raw], undecodable: 0)
  #expect(parked.deferredUnknownType == 1)
  #expect(!parked.canonicalStateChanged)
  await mobile.handleEngineCloudSyncReport(
    .init(
      pushedRecordCount: 0, failedPushCount: 0, fetchedRecordCount: 0, inbound: parked))
  #expect(mobile.syncStatus?.inboundDeferredCount == 1)
  #expect(mobile.cloudSyncActivityState == .waiting)
}
