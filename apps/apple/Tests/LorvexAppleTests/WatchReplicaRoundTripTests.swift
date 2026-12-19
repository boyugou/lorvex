import Foundation
import LorvexCore
import LorvexWidgetKitSupport
import Testing

@testable import LorvexMobile
@testable import LorvexWatch

@MainActor
private final class RecordingReplicaPublisher: WatchReplicaPublishing {
  var envelopes: [LorvexWatchReplicaEnvelope] = []
  func publish(replicaEnvelope: LorvexWatchReplicaEnvelope) async {
    envelopes.append(replicaEnvelope)
  }
}

private final class SilentForwarder: LorvexWatchMutationForwarding, @unchecked Sendable {
  func forward(_ mutation: LorvexWatchMutation) async throws {}
}

/// The phone's replica, built from a real core the way the app builds it, must
/// decode on the watch. A core stores its instance id as an uppercase UUID while
/// the envelope fence is canonical lowercase; a replica pairing the two
/// spellings was rejected by the watch on every device, which showed "Today
/// unavailable" forever.
@Suite("Watch replica round trip")
struct WatchReplicaRoundTripTests {
  @Test @MainActor func realCoreReplicaDecodesOnTheWatch() async throws {
    let core = try SwiftLorvexCoreService.inMemory()
    let source = try await core.loadWidgetSnapshotSource(date: nil)
    let snapshot = try await WidgetSnapshotPublisher(
      destination: .init(snapshotURL: nil, reload: {})
    ).publish(source: source)
    let recorder = RecordingReplicaPublisher()
    await WatchSnapshotReplicaMirror(commandService: core, publisher: recorder)
      .publish(snapshot: snapshot)

    let envelope = try #require(recorder.envelopes.last)
    let (_, decoded) = try LorvexWatchReplicaFile.decode(try envelope.wireData())
    #expect(decoded.workspaceInstanceID == envelope.workspaceInstanceID)
  }

  @Test @MainActor func localReplyMatchesTheMirroredBytesWithoutStartingCloudSync() async throws {
    let core = try await makeSeededInMemoryCore()
    let tracked = StubCoreService(preview: core)
    let sync = TestCloudSync(store: core)
    let recorder = RecordingReplicaPublisher()
    let mirror = WatchSnapshotReplicaMirror(commandService: core, publisher: recorder)
    let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    defer { try? FileManager.default.removeItem(at: url) }
    let publisher = MobileFileWidgetSnapshotPublisher(
      snapshotURL: url.appendingPathComponent("widget_snapshot.json"),
      reloadTrigger: .init(reload: {}),
      mirror: { await mirror.publish(snapshot: $0) })
    let store = MobileStore(
      core: tracked, widgetSnapshotPublisher: publisher, cloudSyncMode: .live,
      cloudSyncController: sync.controller)

    let data = try await store.watchReplicaReply(commandService: core)
    let pushed = try #require(recorder.envelopes.last)
    #expect(data == (try pushed.wireData()))
    let (_, decoded) = try LorvexWatchReplicaFile.decode(data)
    let first = try #require(decoded.tasks.first)
    _ = try await core.completeTask(id: first.id)
    let refreshed = try await store.watchReplicaReply(commandService: core)
    let (_, next) = try LorvexWatchReplicaFile.decode(refreshed)
    #expect(!next.tasks.contains { $0.id == first.id })
    #expect(next.localChangeSequence > decoded.localChangeSequence)
    #expect(tracked.loadTodayCallCount == 0)
    #expect(sync.engines.latest == nil)
    // A workspace switch between capture and reply must never return the old bytes.
    let replacement = try SwiftLorvexCoreService.inMemory()
    await #expect(throws: WatchReplicaSnapshotProjectionError.invalidSemanticField("workspace_instance_id")) {
      try await store.watchReplicaReply(commandService: replacement)
    }
  }

  @Test func theWatchAcceptsAnIDSpelledInEitherCase() throws {
    let lower = "ce454839-1a2b-4c3d-8e9f-0123456789ab"
    let snapshot = WidgetSnapshot(
      generatedAt: "2026-09-30T12:00:00.000Z", workspaceInstanceID: lower.uppercased(),
      localChangeSequence: 1, timezone: "UTC", logicalDay: "2026-09-30",
      stats: .init(todayCount: 0, overdueCount: 0, dueTodayCount: 0), briefing: nil, tasks: [])
    let envelope = try LorvexWatchReplicaEnvelope(
      workspaceInstanceID: lower, snapshotData: JSONEncoder().encode(snapshot))
    #expect(throws: Never.self) { try LorvexWatchReplicaFile.decode(try envelope.wireData()) }
  }

  @Test @MainActor func delayedReplicasAndAcknowledgementsKeepCheckInProgress() async throws {
    let core = try makeInMemoryCore()
    let habit = try await core.createHabit(name: "Drink water", cue: nil, targetCount: 3)
    let workspace = try await core.currentWatchWorkspaceInstanceID()
    let now = Date()
    let created = LorvexDateFormatters.iso8601Fractional.string(from: now.addingTimeInterval(-30))
    let otherWatch = try LorvexWatchCommand(
      sourceInstallID: UUID().uuidString.lowercased(), workspaceInstanceID: workspace,
      sequence: 42, commandID: UUID().uuidString.lowercased(), createdAt: created,
      mutation: .captureTask(title: "Captured on another Watch"))
    #expect(await core.applyWatchCommand(otherWatch).outcome == .applied)
    let firstSource = try await core.loadWidgetSnapshotSource(date: nil)
    #expect(firstSource.watchTerminalSequences == [otherWatch.sourceInstallID: 42])
    let directory = FileManager.default.temporaryDirectory
      .appendingPathComponent("watch-ack-boundary-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let journalURL = directory.appendingPathComponent("commands.json")
    let journal = try LorvexWatchCommandJournal(fileURL: journalURL)
    let mutation = LorvexWatchMutation.completeHabit(id: habit.id, date: firstSource.logicalDay)
    let first = try await journal.enqueue(mutation: mutation, workspaceInstanceID: workspace, createdAt: created)
    let second = try await journal.enqueue(mutation: mutation, workspaceInstanceID: workspace, createdAt: created)

    let replicaURL = directory.appendingPathComponent("watch_replica_v1.json")
    let watch = LorvexWatchStore(snapshotURL: replicaURL, now: { now }, mutationForwarder: SilentForwarder())
    watch.updateDeliveryStatus(await journal.deliveryStatus())
    let publisher = WidgetSnapshotPublisher(destination: .init(snapshotURL: nil, reload: {}))
    func deliver(_ source: WidgetSnapshotSource) async throws {
      let snapshot = try await publisher.publish(source: source)
      let envelope = try await WatchSnapshotReplicaMirror.envelope(for: snapshot, commandService: core)
      try envelope.wireData().write(to: replicaURL, options: .atomic)
      // Even an old phone snapshot can arrive after the watch queued both taps.
      try FileManager.default.setAttributes([.modificationDate: now], ofItemAtPath: replicaURL.path)
      await watch.refresh()
    }

    try await deliver(firstSource)
    #expect(watch.habits.first?.completedToday == 2)

    let firstAck = await core.applyWatchCommand(try first.wireCommand())
    #expect(firstAck.outcome == .applied)
    #expect(try await journal.applyAcknowledgement(firstAck, retryAt: .distantFuture) == .applied)
    let restartedJournal = try LorvexWatchCommandJournal(fileURL: journalURL)
    let statusAfterAck = await restartedJournal.deliveryStatus()
    #expect(statusAfterAck.pendingCommands.map(\.id) == [second.id])
    let restartedWatch = LorvexWatchStore(snapshotURL: replicaURL, now: { now }, mutationForwarder: SilentForwarder())
    await restartedWatch.refresh()
    await restartedWatch.receiveDeliveryStatus(statusAfterAck)
    #expect(restartedWatch.habits.first?.completedToday == 2)
    await watch.receiveDeliveryStatus(statusAfterAck)
    await watch.refresh()
    #expect(watch.habits.first?.completedToday == 2)

    let firstAppliedSource = try await core.loadWidgetSnapshotSource(date: nil)
    try await deliver(firstAppliedSource)
    #expect(watch.habits.first?.completedToday == 2)
    #expect(
      try await restartedJournal.reconcileReplica(
        workspace, terminalSequences: firstAppliedSource.watchTerminalSequences))
    #expect(await restartedJournal.deliveryStatus().appliedCommands.isEmpty)
    watch.updateDeliveryStatus(await restartedJournal.deliveryStatus())

    let secondAck = await core.applyWatchCommand(try second.wireCommand())
    #expect(secondAck.outcome == .applied)
    let allAppliedSource = try await core.loadWidgetSnapshotSource(date: nil)
    try await deliver(allAppliedSource)
    #expect(watch.habits.first?.completedToday == 2)
    #expect(try await restartedJournal.applyAcknowledgement(secondAck, retryAt: .distantFuture) == .applied)
    watch.updateDeliveryStatus(await restartedJournal.deliveryStatus())
    await watch.refresh()
    #expect(watch.habits.first?.completedToday == 2)
    #expect(
      try await restartedJournal.reconcileReplica(
        workspace, terminalSequences: allAppliedSource.watchTerminalSequences))
    #expect(await restartedJournal.deliveryStatus() == .empty)
  }

  /// A task completed on the wrist stays gone across the refresh every wrist
  /// raise runs, while its command still waits for the phone's ACK.
  @Test @MainActor func aPendingCompleteSurvivesTheNextRefresh() async throws {
    let directory = FileManager.default.temporaryDirectory
      .appendingPathComponent("watch-replica-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }

    let now = Date()
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = try #require(TimeZone(identifier: "UTC"))
    let parts = calendar.dateComponents([.year, .month, .day], from: now)
    let day = String(
      format: "%04d-%02d-%02d", try #require(parts.year), try #require(parts.month),
      try #require(parts.day))
    let workspace = "aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa"
    let first = "11111111-1111-4111-8111-111111111111"
    let second = "22222222-2222-4222-8222-222222222222"
    let snapshot = WidgetSnapshot(
      generatedAt: LorvexDateFormatters.iso8601.string(from: now),
      workspaceInstanceID: workspace, localChangeSequence: 1, timezone: "UTC", logicalDay: day,
      stats: .init(todayCount: 2, overdueCount: 0, dueTodayCount: 0), briefing: nil,
      tasks: [first, second].map {
        WidgetSnapshot.TodayTask(
          id: $0, title: $0, status: "open", dueDate: nil, priority: 1, listID: nil,
          estimatedMinutes: nil)
      })
    let envelope = try LorvexWatchReplicaEnvelope(
      workspaceInstanceID: workspace, snapshotData: JSONEncoder().encode(snapshot))
    let url = directory.appendingPathComponent("watch_replica_v1.json")
    try envelope.wireData().write(to: url)

    let store = LorvexWatchStore(snapshotURL: url, now: { now }, mutationForwarder: SilentForwarder())
    await store.refresh()
    #expect(store.tasks.count == 2)

    store.updateDeliveryStatus(
      LorvexWatchDeliveryStatus(pendingCommands: [
        LorvexWatchPendingCommand(id: "c1", sequence: 1, mutation: .completeTask(id: first))
      ]))
    await store.refresh()
    #expect(store.tasks.map(\.id) == [second])
  }
}
