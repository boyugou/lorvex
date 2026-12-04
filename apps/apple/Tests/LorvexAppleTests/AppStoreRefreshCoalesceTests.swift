import Foundation
import LorvexCore
import Testing

@testable import LorvexApple

/// A task-search indexer that blocks the FIRST `replaceIndexedTasks` call until
/// released, so a test can hold one `AppStore.refresh()` fan-out in flight while
/// it fires a second trigger. Counts calls so the coalesced rerun is observable.
private actor GatingTaskSearchIndexer: TaskSearchIndexing {
  private var count = 0
  private var reached = false
  private var released = false
  private var reachedContinuation: CheckedContinuation<Void, Never>?
  private var releaseContinuation: CheckedContinuation<Void, Never>?

  func replaceIndexedTasks(_ tasks: [TaskSearchIndexEntry]) async throws {
    count += 1
    guard count == 1 else { return }
    reached = true
    reachedContinuation?.resume()
    reachedContinuation = nil
    if !released {
      await withCheckedContinuation { releaseContinuation = $0 }
    }
  }

  /// Suspends until the first index call is reached (the first refresh is in
  /// flight and parked here).
  func waitUntilFirstIndexReached() async {
    if reached { return }
    await withCheckedContinuation { reachedContinuation = $0 }
  }

  /// Releases the parked first index call so the first refresh can complete.
  func release() {
    released = true
    releaseContinuation?.resume()
    releaseContinuation = nil
  }

  func indexCallCount() -> Int { count }
}

@MainActor
@Test("a refresh trigger arriving mid-refresh reruns exactly once instead of being dropped")
func appStoreCoalescesConcurrentRefreshTriggers() async throws {
  let indexer = GatingTaskSearchIndexer()
  let store = AppStore(
    core: try await makeSeededInMemoryCore(),
    taskSearchIndexer: indexer,
    widgetSnapshotPublisher: RecordingWidgetSnapshotPublisher()
  )

  // Refresh #1: runs until it parks inside the gated indexer, mid-fan-out.
  let firstRefresh = Task { await store.refresh() }
  await indexer.waitUntilFirstIndexReached()

  // A second trigger (Darwin DB-change / didBecomeActive / background mutation)
  // arrives while #1 is still in flight. The old drop-guard discarded it; the
  // coalescing guard records it as pending and returns immediately.
  await store.refresh()

  // Let #1 finish; it must rerun once for the pending trigger.
  await indexer.release()
  await firstRefresh.value

  #expect(await indexer.indexCallCount() == 2)
}

@MainActor
@Test("a refresh publishes the widget and the badge while the task index is still running")
func appStoreRefreshPublishesTheWidgetBesideTheTaskIndex() async throws {
  let indexer = GatingTaskSearchIndexer()
  let publisher = RecordingWidgetSnapshotPublisher()
  let badge = RecordingBadgeSetter()
  let store = AppStore(
    core: try await makeSeededInMemoryCore(),
    taskSearchIndexer: indexer,
    widgetSnapshotPublisher: publisher,
    setBadge: { await badge.set($0) }
  )

  let refresh = Task { await store.refresh() }
  await indexer.waitUntilFirstIndexReached()
  for _ in 0..<500 where publisher.publishedSnapshots().isEmpty {
    try await Task.sleep(for: .milliseconds(10))
  }
  for _ in 0..<500 where await badge.lastCount() == nil {
    try await Task.sleep(for: .milliseconds(10))
  }

  #expect(!publisher.publishedSnapshots().isEmpty, "the widget waited for the task index")
  #expect(await badge.lastCount() != nil, "the badge waited for the task index")
  await indexer.release()
  await refresh.value
}
