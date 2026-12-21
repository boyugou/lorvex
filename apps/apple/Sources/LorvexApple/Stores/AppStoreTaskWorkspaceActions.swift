import Foundation
import LorvexCore

extension AppStore {
  var taskWorkspaceIsLoading: Bool {
    taskWorkspaceStorage.isLoading
  }

  var taskWorkspaceHasLoaded: Bool {
    taskWorkspaceStorage.hasLoaded
  }

  var taskWorkspaceLoadFailureMessage: String? {
    taskWorkspaceStorage.loadFailureMessage
  }

  /// The rows may still represent the previous query during the typing debounce.
  var taskWorkspaceResultQuery: String? { taskWorkspaceStorage.loadedQuery }

  var taskWorkspaceOpenTasks: [LorvexTask] {
    taskWorkspaceStorage.openTasks
  }

  var taskWorkspaceDeferredTasks: [LorvexTask] {
    taskWorkspaceStorage.deferredTasks
  }

  var taskWorkspaceScheduledTasks: [LorvexTask] {
    taskWorkspaceStorage.scheduledTasks
  }

  var taskWorkspaceCompletedTasks: [LorvexTask] {
    taskWorkspaceStorage.completedTasks
  }

  var taskWorkspaceCancelledTasks: [LorvexTask] {
    taskWorkspaceStorage.cancelledTasks
  }

  var taskWorkspaceSomedayTasks: [LorvexTask] {
    taskWorkspaceStorage.somedayTasks
  }

  var taskWorkspaceSelectedTaskIDs: Set<LorvexTask.ID> {
    taskWorkspaceStorage.selectedTaskIDs
  }

  var taskWorkspaceListScopeID: LorvexList.ID? {
    taskWorkspaceStorage.listScopeID
  }

  /// Both sidebar sections open the same workspace. Its identity stays scoped
  /// while the list catalogs load or sync independently.
  var taskWorkspaceList: LorvexList? {
    guard let id = taskWorkspaceListScopeID else { return nil }
    return orderedLists.first { $0.id == id } ?? orderedArchivedLists.first { $0.id == id }
  }

  var taskWorkspacePriorityFilter: LorvexTask.Priority? {
    get { taskWorkspaceStorage.priorityFilter }
    set {
      guard newValue != taskWorkspaceStorage.priorityFilter else { return }
      clearTaskWorkspaceBuckets()
      taskWorkspaceStorage.priorityFilter = newValue
      pruneTaskWorkspaceSelection()
    }
  }

  /// The main and detached Tasks windows share both the query and the mode.
  /// Each can observe the same mode change, so parking and restoring are idempotent.
  func setTaskWorkspaceTableMode(_ tableMode: Bool) {
    if taskWorkspaceStorage.isAuditing != tableMode {
      let previous = taskWorkspaceLoadSignature
      taskWorkspaceStorage.isAuditing = tableMode
      if previous != taskWorkspaceLoadSignature { clearTaskWorkspaceBuckets() }
    }
    if tableMode, let active = taskWorkspacePriorityFilter {
      taskWorkspaceStorage.parkedPriorityFilter = active
      taskWorkspacePriorityFilter = nil
    } else if !tableMode, let parked = taskWorkspaceStorage.parkedPriorityFilter {
      taskWorkspacePriorityFilter = parked
      taskWorkspaceStorage.parkedPriorityFilter = nil
    }
  }

  var taskWorkspaceLoadSignature: TaskWorkspaceFilter {
    TaskWorkspaceFilter(
      text: trimmedSearchText, listID: taskWorkspaceListScopeID, priority: taskWorkspacePriorityFilter,
      order: taskWorkspaceStorage.isAuditing || !trimmedSearchText.isEmpty ? .priority : taskWorkspaceListOrder)
  }

  var taskWorkspaceListOrder: TaskListOrdering.Order {
    get { listOrdering[taskWorkspaceListScopeID] }
    set {
      guard let id = taskWorkspaceListScopeID, newValue != listOrdering[id] else { return }
      clearTaskWorkspaceBuckets()
      listOrdering[id] = newValue
    }
  }

  var taskWorkspaceSelectedTasks: [LorvexTask] {
    let selected = taskWorkspaceStorage.selectedTaskIDs
    guard !selected.isEmpty else { return [] }
    return taskWorkspaceAllTasks.filter { selected.contains($0.id) }
  }

  var taskWorkspaceSelectionCount: Int {
    taskWorkspaceStorage.selectedTaskIDs.count
  }

  var taskWorkspaceVisibleOrderedTaskIDs: [LorvexTask.ID]? {
    taskWorkspaceStorage.visibleOrderedTaskIDs
  }

  func setTaskWorkspaceVisibleOrderedTaskIDs(_ ids: [LorvexTask.ID]) {
    taskWorkspaceStorage.visibleOrderedTaskIDs = ids
    keepTaskWorkspaceSelection(within: ids)
  }

  func taskWorkspaceHasMore(status: TaskWorkspaceSection) -> Bool {
    taskWorkspaceNextOffset(status: status) != nil
  }

  func taskWorkspaceIsLoadingMore(status: TaskWorkspaceSection) -> Bool {
    taskWorkspaceStorage.loadingMoreStatus == status
  }

  func setTaskWorkspaceListScope(_ id: LorvexList.ID?, preservingSearch: Bool = false) {
    taskWorkspaceStorage.navigationCount &+= 1
    let scopeID = id?.trimmedNilIfEmpty
    if scopeID != taskWorkspaceStorage.listScopeID {
      // Picking another list shows that list, not the previous scope's search.
      if !preservingSearch { searchText = "" }
      clearTaskWorkspaceBuckets()
      if selection == .tasks { pendingQuickAddFocus = nil }
    }
    defaults.set(scopeID, forKey: Key.taskWorkspaceListScopeID)
    taskWorkspaceStorage.listScopeID = scopeID
    pruneTaskWorkspaceSelection()
  }

  /// Empties the workspace before a scope change's load lands. The previous
  /// scope's rows never show under the new scope's header; the workspace shows
  /// its loading state instead, and the new rows arrive without animation, in
  /// a fresh scroll view at the top. Animating one scope's rows into
  /// another's in a scrolled lazy stack can leave SwiftUI re-measuring the
  /// stack without end.
  private func clearTaskWorkspaceBuckets() {
    taskWorkspaceStorage.openTasks = []
    taskWorkspaceStorage.deferredTasks = []
    taskWorkspaceStorage.scheduledTasks = []
    taskWorkspaceStorage.completedTasks = []
    taskWorkspaceStorage.cancelledTasks = []
    taskWorkspaceStorage.somedayTasks = []
    taskWorkspaceStorage.openNextOffset = nil
    taskWorkspaceStorage.deferredNextOffset = nil
    taskWorkspaceStorage.scheduledNextOffset = nil
    taskWorkspaceStorage.completedNextOffset = nil
    taskWorkspaceStorage.cancelledNextOffset = nil
    taskWorkspaceStorage.somedayNextOffset = nil
    taskWorkspaceStorage.visibleOrderedTaskIDs = nil
    taskWorkspaceStorage.hasLoaded = false
    taskWorkspaceStorage.extraPages = [:]
    taskWorkspaceStorage.loadedQuery = nil
    taskWorkspaceStorage.loadFailureMessage = nil
    // A page append still in flight belongs to the previous scope.
    taskWorkspaceStorage.loadGeneration &+= 1
  }

  /// Single-flights the full workspace reload: at most one runs at a time, and a
  /// reload requested while one is in flight coalesces into a trailing re-run, so
  /// the latest requester (typically a mutation's awaited reload) observes the
  /// freshest committed state instead of racing an older-started background reload
  /// whose reads predate the write and reverting the buckets to a pre-mutation
  /// snapshot. On `@MainActor` this is race-free: the in-flight task clears
  /// `reloadTask` synchronously right after its final `reloadPending` check (no
  /// `await` between), so no request can slip into the gap and be dropped.
  ///
  /// A failure while the workspace already shows rows raises the error alert
  /// over them. A failure before the scope's first load lands is shown by the
  /// workspace itself, in place of its rows and with a retry, since an alert
  /// would leave a loading row behind it that never ends.
  func loadTaskWorkspace() async {
    do {
      try await loadTaskWorkspaceReportingFailure()
    } catch {
      if taskWorkspaceStorage.hasLoaded {
        await presentUserFacingError(error)
      } else {
        await recordTaskWorkspaceLoadFailure(error)
      }
    }
  }

  private func recordTaskWorkspaceLoadFailure(_ error: Error) async {
    let classification = UserFacingError.classify(error)
    taskWorkspaceStorage.loadFailureMessage = UserFacingError.message(
      for: classification, copy: userFacingErrorCopy)
    try? await core.appendDiagnosticLog(
      source: "macos.ui.task_workspace_load_failed",
      level: "error",
      message: "The task workspace failed to load.",
      details: classification.technicalDetail)
  }

  /// Throwing core of the coalesced workspace load. Post-commit mutation paths
  /// route this through `reconcileAfterCommittedMutation`, so a derived read
  /// failure is diagnostic-only and can never make an already-durable create
  /// look as though it failed.
  private func loadTaskWorkspaceReportingFailure() async throws {
    if let inFlight = taskWorkspaceStorage.reloadTask {
      taskWorkspaceStorage.reloadPending = true
      try await inFlight.value
      return
    }
    let task = Task { @MainActor in
      var finalFailure: (any Error)?
      repeat {
        taskWorkspaceStorage.reloadPending = false
        do {
          try await self.performTaskWorkspaceLoad()
          finalFailure = nil
        } catch {
          finalFailure = error
        }
      } while taskWorkspaceStorage.reloadPending
      taskWorkspaceStorage.reloadTask = nil
      if let finalFailure {
        throw finalFailure
      }
    }
    taskWorkspaceStorage.reloadTask = task
    try await task.value
  }

  private func performTaskWorkspaceLoad() async throws {
    taskWorkspaceStorage.isLoading = true
    defer { taskWorkspaceStorage.isLoading = false }
    taskWorkspaceStorage.loadRequestGeneration &+= 1
    let requestGeneration = taskWorkspaceStorage.loadRequestGeneration
    let filter = taskWorkspaceLoadSignature
    let depth = taskWorkspaceStorage.loadedQuery == filter.text ? taskWorkspaceStorage.extraPages : [:]
    let pages: TaskWorkspacePages
    do {
      pages = try await taskWorkspacePages(filter: filter, extraPages: depth)
    } catch {
      guard filter == taskWorkspaceLoadSignature,
        requestGeneration == taskWorkspaceStorage.loadRequestGeneration
      else { return }
      // A failed refresh can keep its rows. A failed *different* search
      // must offer a retry instead of presenting unrelated results.
      if taskWorkspaceStorage.hasLoaded, taskWorkspaceResultQuery != filter.text {
        clearTaskWorkspaceBuckets()
        pruneTaskWorkspaceSelection()
      }
      throw error
    }
    guard filter == taskWorkspaceLoadSignature else { return }
    // A newer full load began while this one's six reads were in flight —
    // discard so an older/slower read (e.g. a background republish- or
    // CloudSync-triggered reload landing late under heavy load) cannot
    // overwrite the newer snapshot's buckets with pre-mutation rows.
    guard requestGeneration == taskWorkspaceStorage.loadRequestGeneration else { return }
    // Load More may have been pressed during the read. Don't briefly
    // collapse a section and prune its selection before the trailing read.
    if taskWorkspaceStorage.loadedQuery == filter.text, depth != taskWorkspaceStorage.extraPages {
      taskWorkspaceStorage.reloadPending = true
      return
    }
    installTaskWorkspacePages(pages, filter: filter, animated: true)
  }

  /// Replaces the six sections with `pages`, read for `filter`, and marks the
  /// workspace loaded. With `animated`, a refresh of the same search that
  /// changes a few rows (a completed, deferred, or moved task) animates, so
  /// the row settles out of the queue instead of vanishing; a first load, a
  /// new search, or a change over many rows replaces the rows at once, as
  /// every replacement does without `animated`.
  func installTaskWorkspacePages(_ pages: TaskWorkspacePages, filter: TaskWorkspaceFilter, animated: Bool) {
    // Replacing the buckets supersedes any page append still in flight.
    taskWorkspaceStorage.loadGeneration &+= 1
    func applyBuckets() {
      taskWorkspaceStorage.openTasks = pages.open.tasks
      taskWorkspaceStorage.deferredTasks = pages.deferred.tasks
      taskWorkspaceStorage.scheduledTasks = pages.scheduled.tasks
      taskWorkspaceStorage.completedTasks = pages.completed.tasks
      taskWorkspaceStorage.cancelledTasks = pages.cancelled.tasks
      taskWorkspaceStorage.somedayTasks = pages.someday.tasks
      taskWorkspaceStorage.blockedTaskIDs = pages.blockedTaskIDs
    }
    if animated, taskWorkspaceStorage.animatesReplacingSections(with: pages.sections, query: filter.text) {
      lorvexAnimated(TaskRowChangeAnimation.animation) { applyBuckets() }
    } else {
      applyBuckets()
    }
    if taskWorkspaceStorage.loadedQuery != filter.text { taskWorkspaceStorage.extraPages = [:] }
    taskWorkspaceStorage.loadedQuery = filter.text
    taskWorkspaceStorage.openNextOffset = pages.open.nextOffset
    taskWorkspaceStorage.deferredNextOffset = pages.deferred.nextOffset
    taskWorkspaceStorage.scheduledNextOffset = pages.scheduled.nextOffset
    taskWorkspaceStorage.completedNextOffset = pages.completed.nextOffset
    taskWorkspaceStorage.cancelledNextOffset = pages.cancelled.nextOffset
    taskWorkspaceStorage.somedayNextOffset = pages.someday.nextOffset
    taskWorkspaceStorage.hasLoaded = true
    taskWorkspaceStorage.loadFailureMessage = nil
    pruneTaskWorkspaceSelection()
  }

  /// Reloads the workspace once it has loaded, or retries a first load that
  /// failed, so a refresh after a sync or a change elsewhere also recovers a
  /// workspace showing its load failure. Every task change and every inbound
  /// sync passes through here, so it also refreshes the Calendar's "Unplanned Tasks"
  /// rail while that is shown.
  func reloadTaskWorkspaceIfLoaded() async {
    await reloadCalendarUnplannedTasksIfShown()
    guard taskWorkspaceStorage.hasLoaded || taskWorkspaceStorage.loadFailureMessage != nil
    else { return }
    await loadTaskWorkspace()
  }

  /// ``reloadTaskWorkspaceIfLoaded()`` after a write that committed: the
  /// write is stored, so a failed read of a loaded workspace is logged rather
  /// than presented, and the workspace keeps its last rows.
  func reloadTaskWorkspaceAfterCommittedMutation() async {
    await reloadCalendarUnplannedTasksIfShown()
    guard taskWorkspaceStorage.hasLoaded || taskWorkspaceStorage.loadFailureMessage != nil
    else { return }
    await loadTaskWorkspaceAfterCommittedMutation()
  }

  /// ``loadTaskWorkspace()`` after a write that committed: a failed read of a
  /// loaded workspace is logged rather than presented, and one of a workspace
  /// not yet loaded shows in the workspace, as it does for any load.
  func loadTaskWorkspaceAfterCommittedMutation() async {
    await reconcileAfterCommittedMutation(source: "macos.tasks.workspace.reconcile") {
      do {
        try await loadTaskWorkspaceReportingFailure()
      } catch  where !taskWorkspaceStorage.hasLoaded {
        await recordTaskWorkspaceLoadFailure(error)
      }
    }
  }

  func reloadTaskWorkspaceIfLoadedReportingFailure() async throws {
    guard taskWorkspaceStorage.hasLoaded || taskWorkspaceStorage.loadFailureMessage != nil
    else { return }
    try await loadTaskWorkspaceReportingFailure()
  }

  func loadMoreTaskWorkspace(status: TaskWorkspaceSection) async {
    guard taskWorkspaceStorage.loadingMoreStatus == nil,
      let nextOffset = taskWorkspaceNextOffset(status: status)
    else {
      return
    }
    taskWorkspaceStorage.loadingMoreStatus = status
    defer { taskWorkspaceStorage.loadingMoreStatus = nil }

    let filter = taskWorkspaceLoadSignature
    guard taskWorkspaceStorage.loadedQuery == filter.text else { return }
    let loadGeneration = taskWorkspaceStorage.loadGeneration
    // Record the intent before suspending so a competing full reload can
    // satisfy it even if the append itself is superseded.
    let previous = taskWorkspaceStorage.extraPages[status]
    taskWorkspaceStorage.extraPages[status] = (previous ?? 0) + 1
    do {
      let page = try await taskWorkspacePage(
        status: status,
        filter: filter,
        offset: nextOffset
      )
      // Drop the page if the query/scope changed or a full reload replaced the
      // buckets while it was in flight — appending a pre-reload page onto the
      // new arrays would duplicate rows and SwiftUI identities.
      guard filter == taskWorkspaceLoadSignature,
        loadGeneration == taskWorkspaceStorage.loadGeneration
      else {
        return
      }
      // A peer insert can shift a row across the old cursor before
      // its notification reaches us. Rebuild the expanded section rather
      // than handing SwiftUI two rows with the same identity.
      if taskWorkspaceStorage.overlaps(page, in: status) {
        try await loadTaskWorkspaceReportingFailure()
      } else {
        appendTaskWorkspacePage(page, status: status)
      }
    } catch {
      guard loadGeneration == taskWorkspaceStorage.loadGeneration else { return }
      taskWorkspaceStorage.extraPages[status] = previous
      await presentUserFacingError(error)
    }
  }

  func taskWorkspaceTask(id: LorvexTask.ID) -> LorvexTask? {
    taskWorkspaceStorage.openTasks.first { $0.id == id }
      ?? taskWorkspaceStorage.deferredTasks.first { $0.id == id }
      ?? taskWorkspaceStorage.scheduledTasks.first { $0.id == id }
      ?? taskWorkspaceStorage.completedTasks.first { $0.id == id }
      ?? taskWorkspaceStorage.cancelledTasks.first { $0.id == id }
      ?? taskWorkspaceStorage.somedayTasks.first { $0.id == id }
  }

  func setTaskWorkspaceSelection(_ ids: Set<LorvexTask.ID>) {
    taskWorkspaceStorage.selectedTaskIDs = ids
    if let selectedTaskID, ids.contains(selectedTaskID) {
      return
    }
    selectedTaskID = ids.sorted().first
  }

  func selectOnlyTaskInWorkspace(_ id: LorvexTask.ID) {
    taskWorkspaceStorage.selectedTaskIDs = [id]
    selectedTaskID = id
    inspectorDidOpen(.task(id))
  }

  func toggleTaskWorkspaceBatchSelection(_ id: LorvexTask.ID) {
    if taskWorkspaceStorage.selectedTaskIDs.contains(id) {
      taskWorkspaceStorage.selectedTaskIDs.remove(id)
      if selectedTaskID == id {
        selectedTaskID = taskWorkspaceStorage.selectedTaskIDs.sorted().first
      }
    } else {
      taskWorkspaceStorage.selectedTaskIDs.insert(id)
      selectedTaskID = id
    }
  }

  func replaceTaskInWorkspace(_ task: LorvexTask) {
    replaceTask(&taskWorkspaceStorage.openTasks, with: task)
    replaceTask(&taskWorkspaceStorage.deferredTasks, with: task)
    replaceTask(&taskWorkspaceStorage.scheduledTasks, with: task)
    replaceTask(&taskWorkspaceStorage.completedTasks, with: task)
    replaceTask(&taskWorkspaceStorage.cancelledTasks, with: task)
    replaceTask(&taskWorkspaceStorage.somedayTasks, with: task)
  }

  private func replaceTask(_ tasks: inout [LorvexTask], with task: LorvexTask) {
    if let index = tasks.firstIndex(where: { $0.id == task.id }) {
      tasks[index] = task
    }
  }

  private func taskWorkspaceNextOffset(status: TaskWorkspaceSection) -> Int? {
    switch status {
    case .open: return taskWorkspaceStorage.openNextOffset
    case .deferred: return taskWorkspaceStorage.deferredNextOffset
    case .scheduled: return taskWorkspaceStorage.scheduledNextOffset
    case .completed: return taskWorkspaceStorage.completedNextOffset
    case .cancelled: return taskWorkspaceStorage.cancelledNextOffset
    case .someday: return taskWorkspaceStorage.somedayNextOffset
    }
  }

  var taskWorkspaceGroups: [[LorvexTask]] {
    [
      taskWorkspaceOpenTasks, taskWorkspaceDeferredTasks, taskWorkspaceScheduledTasks,
      taskWorkspaceCompletedTasks, taskWorkspaceCancelledTasks, taskWorkspaceSomedayTasks,
    ]
  }

  var taskWorkspaceAllTasks: [LorvexTask] {
    Array(taskWorkspaceGroups.joined())
  }

  private func pruneTaskWorkspaceSelection() {
    guard !taskWorkspaceStorage.selectedTaskIDs.isEmpty else { return }
    keepTaskWorkspaceSelection(
      within: taskWorkspaceAllTasks.filter { task in
        taskWorkspaceStorage.listScopeID == nil || task.listID == taskWorkspaceStorage.listScopeID
      }.map(\.id))
  }

  /// Drops selected ids outside `ids`. Runs after every reload, so it writes
  /// only when an id goes: an in-place change to the set would redraw every
  /// row each time.
  private func keepTaskWorkspaceSelection(within ids: [LorvexTask.ID]) {
    let selected = taskWorkspaceStorage.selectedTaskIDs
    guard !selected.isEmpty else { return }
    let kept = selected.intersection(ids)
    if kept.count != selected.count { taskWorkspaceStorage.selectedTaskIDs = kept }
  }

  private func appendTaskWorkspacePage(_ page: TaskWorkspacePage, status: TaskWorkspaceSection) {
    taskWorkspaceStorage.blockedTaskIDs.formUnion(page.blockedTaskIDs)
    switch status {
    case .open:
      taskWorkspaceStorage.openTasks.append(contentsOf: page.tasks)
      taskWorkspaceStorage.openNextOffset = page.nextOffset
    case .deferred:
      taskWorkspaceStorage.deferredTasks.append(contentsOf: page.tasks)
      taskWorkspaceStorage.deferredNextOffset = page.nextOffset
    case .scheduled:
      taskWorkspaceStorage.scheduledTasks.append(contentsOf: page.tasks)
      taskWorkspaceStorage.scheduledNextOffset = page.nextOffset
    case .completed:
      taskWorkspaceStorage.completedTasks.append(contentsOf: page.tasks)
      taskWorkspaceStorage.completedNextOffset = page.nextOffset
    case .cancelled:
      taskWorkspaceStorage.cancelledTasks.append(contentsOf: page.tasks)
      taskWorkspaceStorage.cancelledNextOffset = page.nextOffset
    case .someday:
      taskWorkspaceStorage.somedayTasks.append(contentsOf: page.tasks)
      taskWorkspaceStorage.somedayNextOffset = page.nextOffset
    }
  }
}
