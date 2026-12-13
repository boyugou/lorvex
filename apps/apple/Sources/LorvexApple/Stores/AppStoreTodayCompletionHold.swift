import Foundation
import LorvexCore

/// A task completed while Today is on screen keeps its row where it stands,
/// drawn done from the moment the completion is asked for
/// (``TodayCompletionHold``). The hold ends
/// ``AppStoreTodayStorage/completionHoldDuration`` after the latest
/// completion and once every held write has returned, and the held rows then
/// move to Done in one change. Today leaving the screen, or a new product
/// day, ends it at once.
extension AppStore {
  /// Records that a Today page came on screen for this store.
  func todayPageAppeared() {
    todayStorage.todayPagesOnScreen += 1
  }

  /// Records that a Today page left the screen. With none left on screen the
  /// hold ends at once, without animation.
  func todayPageDisappeared() {
    todayStorage.todayPagesOnScreen = max(0, todayStorage.todayPagesOnScreen - 1)
    if todayStorage.todayPagesOnScreen == 0 { releaseTodayCompletionHold(animated: false) }
  }

  /// Holds those of `ids` that the day lists as unfinished, and returns
  /// whether it held any. Holds nothing unless a Today page is on screen and
  /// the hold has a duration. A new hold restarts the wait.
  func holdTodayCompletions(_ ids: [LorvexTask.ID]) -> Bool {
    guard todayStorage.todayPagesOnScreen > 0, todayStorage.completionHoldDuration != nil,
      !ids.isEmpty
    else { return false }
    var hold = todayStorage.completionHold
    let tasks = hold.tasksAsCompleted(today.tasks)
    let order = tasks.map(\.id)
    var held = false
    for id in ids where hold.rows[id] == nil {
      guard let task = tasks.first(where: { $0.id == id }), task.status.isActionable else { continue }
      hold.hold(task, order: order)
      held = true
    }
    guard held else { return false }
    todayStorage.completionHold = hold
    todayStorage.completionHoldStarted = .now
    todayStorage.completionHoldRelease?.cancel()
    todayStorage.completionHoldRelease = nil
    return true
  }

  /// Records that the completion writes of `ids` returned. A failed write's
  /// row shows its task open again. Once no held write is running, the hold
  /// ends when its time is up.
  func finishTodayCompletionWrites(_ ids: [LorvexTask.ID], succeeded: Bool) {
    if succeeded {
      todayStorage.completionHold.finishWriting(ids, succeeded: true)
    } else {
      lorvexAnimated(LorvexDesign.Motion.standard) {
        todayStorage.completionHold.finishWriting(ids, succeeded: false)
      }
    }
    scheduleTodayCompletionRelease()
  }

  /// Ends the hold: the held rows move to Done in one change, animated when
  /// `animated` and few enough rows move (``TaskRowChangeAnimation``), and
  /// the batch selection lets go of rows Today no longer shows.
  func releaseTodayCompletionHold(animated: Bool = true) {
    todayStorage.completionHoldRelease?.cancel()
    todayStorage.completionHoldRelease = nil
    let hold = todayStorage.completionHold
    guard !hold.isEmpty else { return }
    if animated, TaskRowChangeAnimation.animates(batchOf: hold.rows.count) {
      lorvexAnimated(LorvexDesign.Motion.standard) {
        todayStorage.completionHold = TodayCompletionHold()
      }
    } else {
      todayStorage.completionHold = TodayCompletionHold()
    }
    pruneTodaySelection()
  }

  /// Runs `write`, the core's completion of `ids`, so that a reopen or an
  /// undo of any of them waits for it (``waitForCompletionWrites(of:)``), and
  /// returns its result. The wait covers the write alone, not the refresh
  /// that follows it.
  func writeCompletion<Value: Sendable>(
    of ids: [LorvexTask.ID], _ write: @escaping @MainActor () async throws -> Value
  ) async throws -> Value {
    let task = Task { @MainActor in try await write() }
    let waiter = Task { @MainActor in _ = await task.result }
    for id in ids { todayStorage.completionWrites[id] = waiter }
    defer {
      for id in ids where todayStorage.completionWrites[id] == waiter {
        todayStorage.completionWrites[id] = nil
      }
    }
    return try await task.value
  }

  /// Waits for the completion writes of `ids` that are still running.
  func waitForCompletionWrites(of ids: [LorvexTask.ID]) async {
    for task in Set(ids.compactMap { todayStorage.completionWrites[$0] }) {
      await task.value
    }
  }

  /// Those of `ids` whose task the core holds as completed or cancelled, in
  /// their order. A completion whose write failed left its task open or
  /// started, and the core's reopen would turn a started task back to open.
  func finishedTaskIDs(_ ids: [LorvexTask.ID]) async throws -> [LorvexTask.ID] {
    var finished: [LorvexTask.ID] = []
    for id in ids {
      if try await core.loadTask(id: id).status.isResolved { finished.append(id) }
    }
    return finished
  }

  /// Takes up `snapshot`, the day after `ids` were reopened: their rows show
  /// them open where they stand, and Done no longer lists those the day lists
  /// as unfinished again, before the next read of what is done today
  /// confirms it.
  func adoptReopenedDay(_ snapshot: TodaySnapshot, reopened ids: [LorvexTask.ID]) {
    today = snapshot
    todayStorage.completionHold.release(ids)
    let open = Set(snapshot.tasks.filter(\.status.isActionable).map(\.id))
    let reopened = Set(ids).intersection(open)
    let done = doneTodayTasks.filter { !reopened.contains($0.id) }
    if done.count != doneTodayTasks.count {
      doneTodayCount = max(0, doneTodayCount - (doneTodayTasks.count - done.count))
      doneTodayTasks = done
    }
  }

  private func scheduleTodayCompletionRelease() {
    todayStorage.completionHoldRelease?.cancel()
    todayStorage.completionHoldRelease = nil
    let hold = todayStorage.completionHold
    guard !hold.isEmpty, !hold.isWriting, let duration = todayStorage.completionHoldDuration
    else { return }
    let deadline = (todayStorage.completionHoldStarted ?? .now) + duration
    todayStorage.completionHoldRelease = Task { @MainActor [weak self] in
      try? await Task.sleep(until: deadline, clock: .continuous)
      guard !Task.isCancelled else { return }
      self?.releaseTodayCompletionHold()
    }
  }
}
