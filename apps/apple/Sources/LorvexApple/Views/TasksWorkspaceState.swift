import LorvexCore
import SwiftUI
extension TasksView {
  var selectedListScope: LorvexList? {
    store.taskWorkspaceList
  }

  var visibleOpenTasks: [LorvexTask] {
    store.taskWorkspaceOpenTasks
  }

  var visibleCompletedTasks: [LorvexTask] {
    store.taskWorkspaceCompletedTasks
  }

  var visibleCancelledTasks: [LorvexTask] {
    store.taskWorkspaceCancelledTasks
  }

  /// Every task the table shows, each once. A task can sit in two lanes (a
  /// deferred task later hidden until a date is in both dated lanes), and the
  /// table keys its rows by task id: a repeated id breaks its selection and
  /// can throw during an animated update.
  var visibleTaskPool: [LorvexTask] {
    var seen = Set<LorvexTask.ID>()
    return
      (visibleOpenTasks
      + visibleDeferredTasks
      + visibleScheduledTasks
      + visibleCompletedTasks
      + visibleCancelledTasks
      + visibleSomedayTasks)
      .filter { seen.insert($0.id).inserted }
  }

  var tableVisibleTaskPool: [LorvexTask] {
    visibleTaskPool.sorted(using: tableSortOrder)
  }

  /// No load has landed for the current scope yet: on first open and right
  /// after switching lists, before the load has even started.
  var isInitialTaskWorkspaceLoad: Bool {
    !store.taskWorkspaceHasLoaded
  }

  /// The scope's first load failed and no retry is running: the workspace
  /// shows why, with a retry, in place of its rows. While a retry runs, the
  /// loading row returns.
  var taskWorkspaceLoadFailureState: LorvexEmptyStateModel? {
    guard let message = store.taskWorkspaceLoadFailureMessage, !store.taskWorkspaceIsLoading
    else { return nil }
    return LorvexEmptyStateModel(
      title: String(
        localized: "tasks.load_failed.title", defaultValue: "Couldn’t Load Tasks",
        table: "Localizable", bundle: LorvexL10n.bundle),
      message: message,
      systemImage: "exclamationmark.triangle",
      tint: LorvexDesign.Palette.warning,
      action: LorvexEmptyStateAction(
        title: String(
          localized: "common.try_again", defaultValue: "Try Again",
          table: "Localizable", bundle: LorvexL10n.bundle),
        systemImage: "arrow.clockwise",
        style: .primary
      ) {
        Task { await store.loadTaskWorkspace() }
      }
    )
  }

  var visibleCurrentTaskPool: [LorvexTask] {
    visibleOpenTasks
  }

  var usesReviewQueuePreview: Bool {
    isDefaultTaskReviewHeader
  }

  var visibleReviewQueueTasks: [LorvexTask] {
    guard usesReviewQueuePreview else { return visibleOpenTasks }
    return Array(visibleOpenTasks.prefix(Self.reviewQueuePreviewLimit))
  }

  var visibleOpenBacklogTasks: [LorvexTask] {
    guard usesReviewQueuePreview else { return [] }
    return Array(visibleOpenTasks.dropFirst(Self.reviewQueuePreviewLimit))
  }

  var visibleHistoryTaskPool: [LorvexTask] {
    visibleCompletedTasks + visibleCancelledTasks
  }

  var allSectionsEmpty: Bool {
    if isInitialTaskWorkspaceLoad { return false }
    if isTableMode { return visibleTaskPool.isEmpty }
    return visibleCurrentTaskPool.isEmpty
      && visibleLaterTaskCount == 0
      && visibleHistoryTaskPool.isEmpty
  }

  var searchMiss: WorkspaceSearchMiss? {
    guard store.hasActiveSearch, store.taskWorkspaceResultQuery == store.trimmedSearchText,
      store.taskWorkspaceLoadFailureMessage == nil, allSectionsEmpty
    else { return nil }
    let broaden = store.taskWorkspacePriorityFilter != nil ? showAllPriorities : searchAllTasks
    return WorkspaceSearchMiss(query: store.trimmedSearchText, broaden: broaden) { store.searchText = "" }
  }

  /// A match in this list may not be the one the person was looking for.
  /// Offer the same action beside results and in the empty state, never both.
  var searchAllTasks: LorvexEmptyStateAction? {
    guard store.taskWorkspaceListScopeID != nil, store.taskWorkspacePriorityFilter == nil,
      store.hasActiveSearch, store.taskWorkspaceResultQuery == store.trimmedSearchText,
      store.taskWorkspaceLoadFailureMessage == nil, store.taskWorkspaceSelectionCount <= 1
    else { return nil }
    let filter = store.taskWorkspaceLoadSignature
    return LorvexEmptyStateAction(
      title: String(
        localized: "tasks.search.prompt", defaultValue: "Search All Tasks", table: "Localizable",
        bundle: LorvexL10n.bundle),
      systemImage: "magnifyingglass"
    ) {
      guard store.taskWorkspaceLoadSignature == filter, store.taskWorkspaceSelectionCount <= 1 else { return }
      store.setTaskWorkspaceListScope(nil, preservingSearch: true)
    }
  }

  private var showAllPriorities: LorvexEmptyStateAction {
    LorvexEmptyStateAction(
      title: String(
        localized: "tasks.empty.show_all_priorities", defaultValue: "Show All Priorities",
        table: "Localizable", bundle: LorvexL10n.bundle),
      systemImage: "line.3.horizontal.decrease.circle"
    ) {
      store.taskWorkspacePriorityFilter = nil
    }
  }

  var priorityEmptyState: LorvexEmptyStateModel? {
    guard !store.hasActiveSearch, store.taskWorkspaceResultQuery == "" else { return nil }
    if !isTableMode, let priorityFilter = store.taskWorkspacePriorityFilter {
      return LorvexEmptyStateModel(
        title: String(
          localized: "tasks.empty.no_matching_title", defaultValue: "No Matching Tasks", table: "Localizable",
          bundle: LorvexL10n.bundle),
        message: String(
          localized: "tasks.empty.no_matching_description",
          defaultValue: "No tasks match the selected priority filter.",
          table: "Localizable",
          bundle: LorvexL10n.bundle
        ),
        systemImage: "line.3.horizontal.decrease.circle",
        tint: LorvexDesign.Palette.neutral,
        chips: [
          LorvexEmptyStateChip(
            title: priorityFilter.localizedPhrase,
            systemImage: priorityFilter.prioritySymbolName,
            tint: priorityFilter.priorityTint
          )
        ],
        action: showAllPriorities
      )
    }

    return nil
  }

  var captureDestination: InlineCaptureDestination {
    store.taskWorkspaceListScopeID.map(InlineCaptureDestination.list) ?? .inbox
  }

  /// Never replace even a partially typed line. After the first submission
  /// in this scope, do not flash the example while the new row is loading.
  var exampleDestination: InlineCaptureDestination? {
    guard allSectionsEmpty, !store.taskWorkspaceIsLoading, !store.hasActiveSearch,
      store.taskWorkspaceResultQuery?.isEmpty != false,
      isTableMode || store.taskWorkspacePriorityFilter == nil
    else { return nil }
    let draft = store.inlineDraft(for: captureDestination)
    return draft.canTryExample ? captureDestination : nil
  }

  var exampleLine: String {
    String(
      localized: "tasks.empty.example", defaultValue: "Read tomorrow 20 min", table: "Localizable",
      bundle: LorvexL10n.bundle)
  }

  func tryExample(in destination: InlineCaptureDestination) {
    guard store.selection == .tasks, exampleDestination == destination else { return }
    store.inlineDraft(for: destination).title = exampleLine
    store.requestQuickAddFocus()
  }

  var taskSelection: Binding<Set<LorvexTask.ID>> {
    Binding(
      get: { store.taskWorkspaceSelectedTaskIDs },
      set: { store.setTaskWorkspaceSelection($0) }
    )
  }

  /// Keep the layout and keyboard order of the rows still on screen.
  /// The field can be several keystrokes ahead of the loaded snapshot.
  var showsSearchResults: Bool {
    store.taskWorkspaceResultQuery.map { !$0.isEmpty } ?? store.hasActiveSearch
  }

  var isDefaultTaskReviewHeader: Bool {
    !isTableMode
      && !showsSearchResults
      && store.taskWorkspacePriorityFilter == nil
      && store.taskWorkspaceListScopeID == nil
  }

  // Keep a list's description in place while its search field changes.
  var headerSubtitle: String {
    return selectedListScope?.description.trimmedNilIfEmpty ?? ""
  }

  var headerTitle: String {
    if let selectedListScope { return selectedListScope.displayName }
    if store.taskWorkspaceListScopeID != nil {
      return String(
        localized: "tasks.column.list", defaultValue: "List", table: "Localizable", bundle: LorvexL10n.bundle)
    }
    return String(
      localized: "sidebar.item.tasks", defaultValue: "All Tasks", table: "Localizable", bundle: LorvexL10n.bundle)
  }

  /// The scoped list's own icon — an SF Symbol name or an emoji, "folder" when
  /// it has none — else the Tasks symbol.
  var headerIcon: String {
    guard store.taskWorkspaceListScopeID != nil else { return SidebarSelection.tasks.systemImage }
    return selectedListScope?.icon.trimmedNilIfEmpty ?? "folder"
  }

  /// The scoped list's color, which tints its symbol icon; nil for All Tasks.
  var headerIconTint: Color? {
    selectedListScope.map { Color(lorvexHex: $0.color) ?? .accentColor }
  }
}
