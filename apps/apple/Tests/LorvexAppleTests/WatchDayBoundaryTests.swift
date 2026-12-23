import Foundation
import LorvexCore
import LorvexWidgetKitSupport
import Testing
@testable import LorvexWatch

private actor DayBoundaryPhone: LorvexWatchDeliveryManaging {
  let url: URL
  private(set) var requests = 0
  private(set) var mutations: [LorvexWatchMutation] = []
  private var reply: Data?
  let firstRequestGate: ReviewGate?

  init(url: URL, firstRequestGate: ReviewGate? = nil) {
    self.url = url
    self.firstRequestGate = firstRequestGate
  }
  func offer(_ data: Data) { reply = data }
  func requestReplica() async {
    requests += 1
    let response = reply
    if requests == 1 { await firstRequestGate?.hold() }
    if let response { try? response.write(to: url, options: .atomic) }
  }
  func forward(_ mutation: LorvexWatchMutation) { mutations.append(mutation) }
  nonisolated func setDeliveryStatusHandler(_ handler: @escaping @Sendable (LorvexWatchDeliveryStatus) -> Void) {}
  func dismissRejectedCommand(id: String) {}
  func drain() {}
  func handleBackgroundWake() {}
}

@MainActor
struct WatchDayBoundaryTests {
  private let task = "11111111-1111-4111-8111-111111111111"
  private let habit = "22222222-2222-4222-8222-222222222222"
  private let workspace = "aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa"

  private func replica(day: String, date: Date, sequence: Int, title: String? = nil) throws -> Data {
    let snapshot = WidgetSnapshot(
      generatedAt: LorvexDateFormatters.iso8601.string(from: date), workspaceInstanceID: workspace,
      localChangeSequence: sequence, timezone: "America/Los_Angeles", logicalDay: day,
      stats: .init(todayCount: 1, overdueCount: 0, dueTodayCount: 0), briefing: nil,
      tasks: [
        .init(
          id: task, title: title ?? day, status: "open", dueDate: nil, priority: 0, listID: nil, estimatedMinutes: nil)
      ],
      habits: [.init(id: habit, name: "Walk", icon: nil, completedToday: 0, target: 1)])
    return try LorvexWatchReplicaEnvelope(workspaceInstanceID: workspace, snapshotData: JSONEncoder().encode(snapshot))
      .wireData()
  }

  @Test func midnightExpiresTheVisibleDayAndReconnectionRestoresToday() async throws {
    let end = try #require(ISO8601DateFormatter().date(from: "2026-11-02T08:00:00Z"))
    let clock = LockedBox(end.addingTimeInterval(-1))
    let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: url) }
    try replica(day: "2026-11-01", date: clock.value, sequence: 1).write(to: url)
    let phone = DayBoundaryPhone(url: url)
    let store = LorvexWatchStore(snapshotURL: url, now: { clock.value }, mutationForwarder: phone)
    await store.refreshTodayIfNeeded()
    #expect(store.tasks.first?.title == "2026-11-01")
    #expect(store.snapshotDayInterval?.end == end)
    #expect(store.snapshotDayInterval?.duration == TimeInterval(25 * 3600))
    #expect(await phone.requests == 0)

    // An action can reach the main actor before the timer callback.
    clock.set(end)
    await store.completeHabit(id: habit)
    await store.deferTaskToTomorrow(id: task)
    #expect(await phone.mutations.isEmpty)
    clock.set(end.addingTimeInterval(-1))
    var sleeps: [Duration] = []
    await store.refreshAtDayEnd(end) { delay in
      sleeps.append(delay)
      clock.set(end)
    }
    #expect(sleeps == [.seconds(1)])
    #expect(store.tasks.isEmpty && store.habits.isEmpty && store.logicalDay == nil)
    #expect(store.needsReplica && store.snapshotDayInterval == nil)
    #expect(await phone.requests == 1)

    store.updateDeliveryStatus(
      .init(pendingCommands: [
        .init(id: "defer", sequence: 1, mutation: .deferTaskToTomorrow(id: task, plannedDate: "2026-11-02")),
        .init(id: "check", sequence: 2, mutation: .completeHabit(id: habit, date: "2026-11-01")),
      ]))
    await phone.offer(try replica(day: "2026-11-02", date: end, sequence: 2))
    await store.refreshTodayIfNeeded()
    #expect(store.tasks.first?.title == "2026-11-02")
    #expect(store.habits.first?.completedToday == 0)
    #expect(store.logicalDay == "2026-11-02")
    await store.refreshAtDayEnd(end)  // A callback from yesterday's view.
    await store.refreshTodayIfNeeded()
    #expect(await phone.requests == 2)
  }

  @Test
  func sameDaySnapshotStaysVisibleOfflineAndRefreshesOnReconnect() async throws {
    let generated = try #require(ISO8601DateFormatter().date(from: "2026-11-02T18:00:00Z"))
    let clock = LockedBox(generated.addingTimeInterval(299))
    let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: url) }
    try replica(day: "2026-11-02", date: generated, sequence: 1, title: "Before reconnect").write(to: url)
    // The file was received recently but the phone generated its contents earlier.
    try FileManager.default.setAttributes([.modificationDate: clock.value], ofItemAtPath: url.path)
    let phone = DayBoundaryPhone(url: url)
    let store = LorvexWatchStore(snapshotURL: url, now: { clock.value }, mutationForwarder: phone)
    await store.refreshTodayIfNeeded()
    #expect(await phone.requests == 0)
    #expect(store.staleAgeLabel == nil)

    clock.set(generated.addingTimeInterval(300))
    await store.refreshTodayIfNeeded()
    #expect(await phone.requests == 1)
    #expect(store.tasks.first?.title == "Before reconnect")
    #expect(store.staleAgeLabel != nil)
    #expect(store.error == nil)

    clock.set(generated.addingTimeInterval(330))
    await store.refreshTodayIfNeeded()
    #expect(await phone.requests == 1)

    await phone.offer(
      try replica(day: "2026-11-02", date: clock.value, sequence: 2, title: "After reconnect"))
    await store.refreshTodayIfNeeded(onReconnect: true)
    #expect(await phone.requests == 2)
    #expect(store.tasks.first?.title == "After reconnect")
    #expect(store.staleAgeLabel == nil)

    await store.refreshTodayIfNeeded()
    #expect(await phone.requests == 2)
    await store.requestReplicaAndRefresh()
    #expect(await phone.requests == 3)
  }

  @Test
  func agedSnapshotDoesNotInterruptPendingMutation() async throws {
    let now = try #require(ISO8601DateFormatter().date(from: "2026-11-02T18:00:00Z"))
    let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: url) }
    try replica(day: "2026-11-02", date: now.addingTimeInterval(-360), sequence: 1).write(to: url)
    let phone = DayBoundaryPhone(url: url)
    let store = LorvexWatchStore(snapshotURL: url, now: { now }, mutationForwarder: phone)
    store.updateDeliveryStatus(
      .init(pendingCommands: [
        .init(id: "complete", sequence: 1, mutation: .completeTask(id: task), createdAt: now)
      ]))
    await store.refreshTodayIfNeeded(onReconnect: true)
    #expect(await phone.requests == 0)
    #expect(store.tasks.isEmpty)
    #expect(store.completedTodayCount == 1)
  }

  @Test(arguments: [true, false])
  func reconnectDuringARequestRetriesOnlyIfTheFirstReplyMisses(firstSucceeds: Bool) async throws {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: url) }
    let now = try #require(ISO8601DateFormatter().date(from: "2026-11-02T12:00:00Z"))
    let gate = ReviewGate()
    let phone = DayBoundaryPhone(url: url, firstRequestGate: gate)
    let data = try replica(day: "2026-11-02", date: now, sequence: 1)
    if firstSucceeds { await phone.offer(data) }
    let store = LorvexWatchStore(snapshotURL: url, now: { now }, mutationForwarder: phone)
    let activation = Task { await store.refreshTodayIfNeeded() }
    await gate.waitUntilHeld()
    await phone.offer(data)
    await store.refreshTodayIfNeeded()
    await store.refreshTodayIfNeeded()
    await gate.release()
    await activation.value
    #expect(store.tasks.first?.title == "2026-11-02")
    #expect(await phone.requests == (firstSucceeds ? 1 : 2))
  }
}
