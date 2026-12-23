import Foundation
import LorvexCore
import Testing

@testable import LorvexApple

/// A part of a refresh that takes long: its first call waits until it is released. Counts the calls.
private actor SlowPart: TaskSearchIndexing {
  private(set) var callCount = 0
  private var released = false
  private var reachedContinuation: CheckedContinuation<Void, Never>?
  private var releaseContinuation: CheckedContinuation<Void, Never>?

  func replaceIndexedTasks(_ tasks: [TaskSearchIndexEntry]) async throws { await call() }

  func call() async {
    callCount += 1
    guard callCount == 1 else { return }
    reachedContinuation?.resume()
    reachedContinuation = nil
    if !released {
      await withCheckedContinuation { releaseContinuation = $0 }
    }
  }

  func waitUntilFirstCall() async {
    if callCount > 0 { return }
    await withCheckedContinuation { reachedContinuation = $0 }
  }

  func release() {
    released = true
    releaseContinuation?.resume()
    releaseContinuation = nil
  }
}

@MainActor
@Test("a refresh trigger arriving mid-refresh reruns exactly once instead of being dropped")
func appStoreCoalescesConcurrentRefreshTriggers() async throws {
  let badge = SlowPart()
  let store = AppStore(
    core: try await makeSeededInMemoryCore(),
    widgetSnapshotPublisher: RecordingWidgetSnapshotPublisher(),
    setBadge: { _ in await badge.call() }
  )

  // Refresh #1: runs until it parks at the badge, mid-fan-out.
  let firstRefresh = Task { await store.refresh() }
  await badge.waitUntilFirstCall()

  // A second trigger (Darwin DB-change / didBecomeActive / background mutation)
  // arrives while #1 is still in flight. The old drop-guard discarded it; the
  // coalescing guard records it as pending and returns immediately.
  await store.refresh()

  // Let #1 finish; it must rerun once for the pending trigger.
  await badge.release()
  await firstRefresh.value

  #expect(await badge.callCount == 2)
}

@MainActor
@Test("a refresh ends while the system's search is still being written", .timeLimit(.minutes(1)))
func appStoreRefreshDoesNotWaitForTheSystemSearch() async throws {
  let search = SlowPart()
  let publisher = RecordingWidgetSnapshotPublisher()
  let badge = RecordingBadgeSetter()
  let store = AppStore(
    core: try await makeSeededInMemoryCore(),
    taskSearchIndexer: search,
    widgetSnapshotPublisher: publisher,
    setBadge: { await badge.set($0) }
  )

  await store.refresh()
  await search.waitUntilFirstCall()
  #expect(!publisher.publishedSnapshots().isEmpty)
  #expect(await badge.lastCount() != nil)

  // Changes that arrive meanwhile are written once, after the write that runs.
  store.updateSystemSearch([.tasks])
  store.updateSystemSearch([.tasks])
  await search.release()
  await store.systemSearchUpdate?.value
  #expect(await search.callCount == 2)
  #expect(store.systemSearchUpdate == nil)
}
