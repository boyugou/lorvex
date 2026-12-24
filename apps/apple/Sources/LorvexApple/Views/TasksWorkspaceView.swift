import LorvexCore
import SwiftUI

struct TasksView: View {
  static let reviewQueuePreviewLimit = 10

  @Bindable var store: AppStore
  @State private var suggestionSession = SuggestionReviewSession()
  /// When `true`, shows the flat sortable Table instead of the sectioned List.
  /// Persisted so the user's preference survives navigation.
  @AppStorage("tasks.workspace.isTableMode") var isTableMode = false
  /// Completed/cancelled tasks are history, not the default review surface.
  /// Keep the user's choice durable because expanding history is often a
  /// deliberate audit workflow.
  @AppStorage("tasks.workspace.showHistory") var showHistory = false
  /// Deferred/someday work is real context, but it should not dominate the
  /// default review path. Keep it folded until the user intentionally audits it.
  @AppStorage("tasks.workspace.showLater") var showLater = false
  /// Search starts with matching groups visible. Folding them while searching
  /// does not change the user's browsing preferences.
  @State private var showSearchLater = true
  @State private var showSearchHistory = true
  /// The default Tasks surface is a review queue, not an infinite audit sheet.
  /// Keep overflow open tasks folded so the first screen stays actionable.
  @AppStorage("tasks.workspace.showOpenBacklog") var showOpenBacklog = false
  @State var tableSortOrder: [KeyPathComparator<LorvexTask>] = [
    KeyPathComparator(\.priority),
    KeyPathComparator(\.dueDate, comparator: OptionalDateComparator()),
    // Canonical `id ASC` tiebreaker so the default order is fully determined
    // (priority + due date alone leave equal rows in arbitrary order).
    KeyPathComparator(\.id),
  ]

  var laterExpansion: Binding<Bool> { showsSearchResults ? $showSearchLater : $showLater }
  var historyExpansion: Binding<Bool> { showsSearchResults ? $showSearchHistory : $showHistory }

  /// The inline quick-add both view modes lead with, so ⌘N always has a field
  /// to focus. With an active list scope this surface IS the list (the sidebar
  /// routes list clicks here), so typed tasks land in the scoped list; with no
  /// scope they land in the inbox. Capture stays in place so consecutive adds
  /// flow.
  var quickAddRow: QuickAddRow {
    let destination = captureDestination
    return QuickAddRow(
      draft: store.inlineDraft(for: destination),
      placeholder: AppStore.quickAddPlaceholder(listName: selectedListScope?.displayName),
      focusToken: store.quickAddFocusToken,
      claimFocus: store.claimQuickAddFocus,
      openTask: store.inspectRelatedTask, store: store
    ) { line in
      await store.createInlineTask(
        line.text, destination: destination, keepOriginalTitle: line.keepOriginal, corrections: line.corrections)
    }
  }

  private var quickAdd: some View {
    quickAddRow
      .padding(.horizontal, WorkspaceTaskColumns.edge)
      .padding(.top, LorvexDesign.Spacing.s)
  }

  private var showsSuggestions: Bool {
    suggestionSession.presented
      || (store.taskWorkspaceListScopeID == nil && !showsSearchResults
        && (store.todayStorage.hasSuggestions || !suggestionSession.added.isEmpty))
  }

  var workspaceHeader: TasksWorkspaceHeader {
    TasksWorkspaceHeader(
      store: store,
      searchAllTasks: store.hasActiveSearch && !allSectionsEmpty ? searchAllTasks : nil,
      title: headerTitle,
      subtitle: headerSubtitle,
      icon: headerIcon,
      iconTint: headerIconTint
    )
  }

  var body: some View {
    VStack(spacing: 0) {
      workspaceHeader

      WorkspaceReviewLane {
        quickAdd
          .padding(.bottom, LorvexDesign.Spacing.s)
      }

      if showsSuggestions {
        WorkspaceReviewLane {
          TaskSuggestionsEntry(store: store, session: suggestionSession)
            .padding(.horizontal, WorkspaceTaskColumns.edge)
            .padding(.bottom, LorvexDesign.Spacing.s)
        }
      }

      Group {
        if isInitialTaskWorkspaceLoad {
          if let taskWorkspaceLoadFailureState {
            LorvexEmptyStatePanel(model: taskWorkspaceLoadFailureState)
          } else {
            WorkspaceReviewList {
              TasksInitialLoadingState()
            }
          }
        } else if isTableMode {
          TasksTableWorkspaceView(
            store: store,
            tasks: tableVisibleTaskPool,
            sortOrder: $tableSortOrder,
            selection: taskSelection
          )
        } else {
          WorkspaceReviewList(
            taskNavigation: store.arrowKeyTaskNavigation(on: .taskWorkspace),
            previewIDs: usesReviewQueuePreview ? visibleReviewQueueTasks.map(\.id) : nil,
            revealInspectorSelection: store.taskWorkspaceSelectionCount <= 1,
            searchContext: .init(
              query: store.taskWorkspaceResultQuery ?? "", typing: store.hasActiveSearch,
              includes: { visibleOrderedTaskIDs.contains($0) })
          ) {
            TaskOpenRows(
              tasks: visibleReviewQueueTasks,
              store: store,
              showsLoadMore: !usesReviewQueuePreview)
            if usesReviewQueuePreview {
              TaskFoldSection(
                isExpanded: $showOpenBacklog,
                title: String(
                  localized: "tasks.section.backlog", defaultValue: "Backlog", table: "Localizable",
                  bundle: LorvexL10n.bundle),
                tasks: visibleOpenBacklogTasks,
                pagedSections: [.open],
                store: store,
                accessibilityIdentifier: "tasks.openBacklog.disclosure")
            }
            TaskFoldSection(
              isExpanded: laterExpansion,
              title: String(
                localized: "tasks.section.later", defaultValue: "Later", table: "Localizable", bundle: LorvexL10n.bundle
              ),
              tasks: visibleLaterTasks,
              pagedSections: [.deferred, .scheduled, .someday],
              store: store,
              accessibilityIdentifier: "tasks.later.disclosure")
            TaskFoldSection(
              isExpanded: historyExpansion,
              title: String(
                localized: "tasks.section.history", defaultValue: "History", table: "Localizable",
                bundle: LorvexL10n.bundle),
              tasks: visibleHistoryTaskPool,
              pagedSections: [.completed, .cancelled],
              store: store,
              accessibilityIdentifier: "tasks.history.disclosure")
          }
          .cancelSelectedTaskOnDelete(store, on: .taskWorkspace)
          .copySelectedTasksAsText(store, on: .taskWorkspace)
          .selectAllTasksOnCommand(store, on: .taskWorkspace)
        }
      }
      // Each list scope gets a scroll view of its own, so another list's rows
      // start at the top and never animate into this one's.
      .id(store.taskWorkspaceListScopeID)
      .overlay {
        if allSectionsEmpty {
          if let searchMiss {
            searchMiss
          } else if let priorityEmptyState {
            LorvexEmptyStatePanel(model: priorityEmptyState)
          } else if !showsSuggestions, let destination = exampleDestination {
            WorkspaceInvitation(
              minutes: store.nowMinutesInProductDay ?? 720,
              context: store.taskWorkspaceListScopeID == nil
                ? String(
                  localized: "tasks.empty.no_tasks_title", defaultValue: "No Tasks", table: "Localizable",
                  bundle: LorvexL10n.bundle)
                : String(
                  localized: "tasks.empty.list_title", defaultValue: "No Tasks in This List", table: "Localizable",
                  bundle: LorvexL10n.bundle),
              line: exampleLine,
              actionTitle: String(
                localized: "tasks.empty.try_example", defaultValue: "Try This Example", table: "Localizable",
                bundle: LorvexL10n.bundle),
              symbol: "pencil", identifier: "tasks.empty.tryExample"
            ) { tryExample(in: destination) }
          }
        }
      }
    }
    .task(id: store.taskWorkspaceLoadSignature) {
      // A typed query waits for a typing pause, so a keystroke doesn't fire a
      // six-query workspace load each time; `loadTaskWorkspace` discards the
      // results of a superseded query, so they can't overwrite the current
      // view.
      guard await LorvexSearchDebounce.shouldSearch(store.searchText) else { return }
      await store.loadTaskWorkspace()
    }
    .onChange(of: isTableMode, initial: true) { _, tableMode in
      store.setTaskWorkspaceTableMode(tableMode)
    }
    .onChange(of: showsSearchResults) { _, hasQuery in
      if !hasQuery {
        showSearchLater = true
        showSearchHistory = true
      }
    }
    .onAppear {
      store.setTaskWorkspaceVisibleOrderedTaskIDs(visibleOrderedTaskIDs)
    }
    .onChange(of: visibleOrderedTaskIDs) { _, ids in
      store.setTaskWorkspaceVisibleOrderedTaskIDs(ids)
    }
    .navigationTitle(headerTitle)
    .toolbar {
      // Leading edge: the window's search field holds the trailing one.
      ToolbarItemGroup(placement: .primaryAction) {
        if store.taskWorkspaceSelectionCount > 1 {
          TasksSelectionActionMenu(store: store)
        }
        TasksReviewOptionsMenu(
          isTableMode: $isTableMode,
          listOrder: store.taskWorkspaceListScopeID != nil && !store.hasActiveSearch
            ? $store.taskWorkspaceListOrder : nil,
          priorityFilter: $store.taskWorkspacePriorityFilter,
          sortOrder: $tableSortOrder, listNames: store.taskListNamesByID,
          isListScoped: store.taskWorkspaceListScopeID != nil)
      }
    }
    .lorvexOpenDestinationActivity(selection: .tasks, isActive: store.selection == .tasks)
  }

}
