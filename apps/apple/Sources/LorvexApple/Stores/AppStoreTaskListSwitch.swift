import Foundation
import LorvexCore

extension AppStore {
  /// The longest a list switch waits for the list's rows before it switches
  /// without them.
  static let taskListSwitchReadLimit: Duration = .milliseconds(150)

  /// Opens the Tasks workspace on the list `id`, as `openTaskListScope(_:)`
  /// does, once the list's first pages are read, so that the list's header
  /// and its rows appear in one update instead of the header over a loading
  /// row that the rows replace later.
  ///
  /// Until then the window keeps showing what it shows. A read that fails, or
  /// that has not finished after ``taskListSwitchReadLimit``, switches at that
  /// point as `openTaskListScope(_:)` does and leaves the rows to the
  /// workspace's own load. Nothing switches if the workspace or its list
  /// scope changed while the read ran, which a later call of this method
  /// also counts as, or if the list no longer exists by then. A list that is
  /// already the workspace's scope opens at once.
  ///
  /// The switch replaces the rows at once, never animated: the workspace
  /// gives each list a scroll view of its own, so the new rows start at the
  /// top.
  func openTaskListScopeAfterReading(_ id: LorvexList.ID) async {
    if let wait = inspectorNavigationWait(), !(await wait()) { return }
    guard let scope = id.trimmedNilIfEmpty, scope != taskWorkspaceListScopeID else {
      openTaskListScope(id)
      return
    }
    taskWorkspaceStorage.listSwitchRequest &+= 1
    let request = taskWorkspaceStorage.listSwitchRequest
    let navigation = taskWorkspaceStorage.navigationCount
    let filter = TaskWorkspaceFilter(
      text: "", listID: scope, priority: taskWorkspacePriorityFilter,
      order: taskWorkspaceStorage.isAuditing ? .priority : listOrdering[scope])
    let pages = await taskWorkspacePages(filter: filter, within: Self.taskListSwitchReadLimit)
    guard request == taskWorkspaceStorage.listSwitchRequest,
      navigation == taskWorkspaceStorage.navigationCount
    else { return }
    // An inspector can start opening during the page read.
    if let wait = inspectorNavigationWait(), !(await wait()) { return }
    guard (orderedLists + orderedArchivedLists).contains(where: { $0.id == scope })
    else { return }
    openTaskListScope(scope)
    if let pages, filter == taskWorkspaceLoadSignature {
      // A load of this list that began before this read cannot then replace
      // these rows with its older ones.
      taskWorkspaceStorage.loadRequestGeneration &+= 1
      installTaskWorkspacePages(pages, filter: filter, animated: false)
    }
  }

  /// The first page of each section for `filter`, or nil when the read fails
  /// or has not finished after `limit`, as `listSwitchWait` measures it. A
  /// read still running then is cancelled and its result is not used.
  private func taskWorkspacePages(filter: TaskWorkspaceFilter, within limit: Duration) async -> TaskWorkspacePages? {
    let read = Task { try await taskWorkspacePages(filter: filter) }
    let wait = taskWorkspaceStorage.listSwitchWait
    let first = FirstResult<TaskWorkspacePages?>()
    let timer = Task { await wait(limit) }
    let result = await withCheckedContinuation { continuation in
      first.continuation = continuation
      Task { first.finish(try? await read.value) }
      Task {
        await timer.value
        first.finish(nil)
      }
    }
    read.cancel()
    timer.cancel()
    return result
  }
}

/// Resumes its continuation with the first value it is given and ignores the
/// rest, for racing tasks whose losers may finish later.
@MainActor
private final class FirstResult<Value: Sendable> {
  var continuation: CheckedContinuation<Value, Never>?

  func finish(_ value: Value) {
    continuation?.resume(returning: value)
    continuation = nil
  }
}
