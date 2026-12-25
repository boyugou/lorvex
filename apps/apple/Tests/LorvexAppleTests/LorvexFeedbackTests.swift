import Foundation
import LorvexCore
import Testing

@testable import LorvexApple

// MARK: - Recording provider

/// A `LorvexFeedbackProviding` implementation that records every `playFeedback`
/// call in order. Used by feedback integration tests to assert that store
/// actions emit the expected feedback events.
///
/// Recording is synchronous under a lock: the store calls `playFeedback`
/// synchronously inside its awaited `@MainActor` actions, so a `feedback.recorded`
/// read after `await store.someAction()` deterministically sees every emission —
/// no `Task.yield()` drain needed.
final class RecordingFeedbackProvider: LorvexFeedbackProviding {
  private let lock = NSLock()
  nonisolated(unsafe) private var _recorded: [LorvexFeedbackKind] = []

  var recorded: [LorvexFeedbackKind] {
    lock.lock()
    defer { lock.unlock() }
    return _recorded
  }

  nonisolated func playFeedback(_ kind: LorvexFeedbackKind) {
    lock.lock()
    defer { lock.unlock() }
    _recorded.append(kind)
  }
}

// MARK: - Helpers

/// A uniquely-named, freshly-cleared `UserDefaults` suite for one test.
///
/// `AppStore` persists its navigation state (`selection`, `selectedTaskID`)
/// through the injected `UserDefaults`. Backing every test store with
/// `UserDefaults.standard` would make parallel tests write into one shared
/// suite; an isolated suite keeps each store's navigation state its own.
private func makeIsolatedDefaults(_ label: String) -> (defaults: UserDefaults, suiteName: String) {
  let suiteName = "lorvexFeedbackTests.\(label).\(UUID().uuidString)"
  let defaults = UserDefaults(suiteName: suiteName)!
  defaults.removePersistentDomain(forName: suiteName)
  return (defaults, suiteName)
}

@MainActor
private func makeStore(feedback: RecordingFeedbackProvider, defaults: UserDefaults) async throws -> AppStore {
  AppStore(
    core: try await makeSeededInMemoryCore(),
    feedbackProvider: feedback,
    defaults: defaults
  )
}

// MARK: - Tests

@MainActor
@Test
func noOpFeedbackProviderDoesNotCrash() {
  let provider = NoOpFeedbackProvider()
  provider.playFeedback(.taskCompleted)
  provider.playFeedback(.taskDeferred)
  provider.playFeedback(.habitCompleted)
  provider.playFeedback(.habitReset)
  provider.playFeedback(.captureSubmitted)
  // Expectation: no crash, nothing to assert.
}

@MainActor
@Test
func completeSelectedTaskEmitsTaskCompletedFeedback() async throws {
  let feedback = RecordingFeedbackProvider()
  let (defaults, suiteName) = makeIsolatedDefaults("completeFeedback")
  defer { defaults.removePersistentDomain(forName: suiteName) }
  let store = try await makeStore(feedback: feedback, defaults: defaults)
  await store.refresh()

  guard let firstTask = store.today.tasks.first(where: { $0.status == .open }) else {
    Issue.record("No open tasks in preview data")
    return
  }
  store.selectedTaskID = firstTask.id
  await store.completeSelectedTask()

  #expect(feedback.recorded.contains(.taskCompleted))
}

/// Records how many times the stub core had listed lists when a task-completed
/// feedback played, which marks where the feedback falls among the reloads that
/// follow a mutation.
private final class ReloadCountAtFeedbackProvider: LorvexFeedbackProviding {
  nonisolated(unsafe) var listLoadsAtCompletion: Int?
  nonisolated(unsafe) var listLoadCount: (() -> Int)?

  nonisolated func playFeedback(_ kind: LorvexFeedbackKind) {
    if kind == .taskCompleted { listLoadsAtCompletion = listLoadCount?() }
  }
}

@MainActor
@Test
func completeTaskPlaysItsFeedbackBeforeTheReloadsThatFollow() async throws {
  // The haptic answers the click, so it plays as soon as the core call returns
  // and does not wait for the awaited reloads of every surface.
  let core = StubCoreService(preview: try await makeSeededInMemoryCore())
  let feedback = ReloadCountAtFeedbackProvider()
  let (defaults, suiteName) = makeIsolatedDefaults("feedbackBeforeReloads")
  defer { defaults.removePersistentDomain(forName: suiteName) }
  let store = AppStore(core: core, feedbackProvider: feedback, defaults: defaults)
  await store.refresh()
  let task = try #require(store.today.tasks.first { $0.status == .open })
  let listLoadsBefore = core.loadListsCallCount
  feedback.listLoadCount = { core.loadListsCallCount }

  await store.completeTask(id: task.id)

  #expect(feedback.listLoadsAtCompletion == listLoadsBefore)
  #expect(core.loadListsCallCount > listLoadsBefore, "the reloads after the mutation still ran")
}

@MainActor
@Test
func reopenSelectedTaskEmitsTaskReopenedFeedback() async throws {
  // Reopen mirrors complete: it plays a haptic and animates the row back into
  // the queue, so completing then reopening from the detail ⋯-menu feels
  // symmetric rather than silent.
  let feedback = RecordingFeedbackProvider()
  let (defaults, suiteName) = makeIsolatedDefaults("reopenFeedback")
  defer { defaults.removePersistentDomain(forName: suiteName) }
  let store = try await makeStore(feedback: feedback, defaults: defaults)
  await store.refresh()

  guard let firstTask = store.today.tasks.first(where: { $0.status == .open }) else {
    Issue.record("No open tasks in preview data")
    return
  }
  store.selectedTaskID = firstTask.id
  await store.completeSelectedTask()
  // The completed task leaves the Today pool; reopen happens where it is
  // still listed — the task workspace.
  await store.loadTaskWorkspace()
  store.selectTaskFromList(firstTask.id)
  await store.reopenSelectedTask()

  #expect(feedback.recorded.contains(.taskReopened))
}

@MainActor
@Test
func reopeningFromARowsCircleEmitsTaskReopenedFeedback() async throws {
  // A finished row's circle reopens the task with the same feedback as the
  // detail's Reopen, both while Today holds the row in place and once the
  // row is in Done.
  let feedback = RecordingFeedbackProvider()
  let (defaults, suiteName) = makeIsolatedDefaults("circleReopenFeedback")
  defer { defaults.removePersistentDomain(forName: suiteName) }
  let store = try await makeStore(feedback: feedback, defaults: defaults)
  // The write starts the release timer before the post-write refresh
  // finishes. As in TodayCompletionHoldTests, release the second row
  // explicitly so a busy test runner cannot move the first one to Done.
  store.todayStorage.completionHoldDuration = .seconds(600)
  store.selection = .today
  store.todayPageAppeared()
  await store.refresh()
  let tasks = Array(store.todayColumnContent.listItems.map(\.task).filter(\.status.isActive).prefix(2))
  try #require(tasks.count == 2)

  await store.toggleTaskCompletion(tasks[0])
  #expect(feedback.recorded.contains(.taskCompleted))
  let held = try #require(store.todayColumnContent.listItems.first { $0.id == tasks[0].id }?.task)
  #expect(held.status == .completed)
  await store.toggleTaskCompletion(held)
  #expect(feedback.recorded.filter { $0 == .taskReopened }.count == 1)

  await store.toggleTaskCompletion(tasks[1])
  store.releaseTodayCompletionHold(animated: false)
  await store.loadDoneTodayCount()
  let done = try #require(store.todayColumnContent.doneListTasks.first { $0.id == tasks[1].id })
  await store.toggleTaskCompletion(done)
  #expect(feedback.recorded.filter { $0 == .taskReopened }.count == 2)
}

@MainActor
@Test
func createTaskEmitsCaptureSubmittedFeedback() async throws {
  let feedback = RecordingFeedbackProvider()
  let (defaults, suiteName) = makeIsolatedDefaults("createFeedback")
  defer { defaults.removePersistentDomain(forName: suiteName) }
  let store = try await makeStore(feedback: feedback, defaults: defaults)

  await store.captureLine("Test capture")

  #expect(feedback.recorded.contains(.captureSubmitted))
}

@MainActor
@Test
func feedbackKindIsDistinct() {
  let kinds: [LorvexFeedbackKind] = [
    .taskCompleted, .taskDeferred, .habitCompleted, .habitReset,
    .captureSubmitted,
  ]
  // All four cases are distinct (not equal to each other).
  for (i, a) in kinds.enumerated() {
    for (j, b) in kinds.enumerated() {
      if i == j {
        // Same case should produce the same string description.
        #expect(String(describing: a) == String(describing: b))
      } else {
        #expect(String(describing: a) != String(describing: b))
      }
    }
  }
}

@MainActor
@Test
func quickCaptureEmitsCaptureSubmittedFeedback() async throws {
  let feedback = RecordingFeedbackProvider()
  let (defaults, suiteName) = makeIsolatedDefaults("createDraftFeedback")
  defer { defaults.removePersistentDomain(forName: suiteName) }
  let store = try await makeStore(feedback: feedback, defaults: defaults)

  await store.captureLine("Quick capture feedback test")

  #expect(feedback.recorded.contains(.captureSubmitted))
}

@MainActor
@Test
func multipleActionsAccumulateFeedback() async throws {
  let feedback = RecordingFeedbackProvider()
  let (defaults, suiteName) = makeIsolatedDefaults("multipleActionsFeedback")
  defer { defaults.removePersistentDomain(forName: suiteName) }
  let store = try await makeStore(feedback: feedback, defaults: defaults)
  await store.refresh()

  await store.captureLine("First capture")

  guard let firstTask = store.today.tasks.first(where: { $0.status == .open }) else {
    Issue.record("No open tasks in preview data")
    return
  }
  store.selectedTaskID = firstTask.id
  await store.completeSelectedTask()

  #expect(feedback.recorded.contains(.captureSubmitted))
  #expect(feedback.recorded.contains(.taskCompleted))
}
