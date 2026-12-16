import LorvexCore
import SwiftUI

/// The task workspace's first load: a small spinner and "Loading Tasks" where
/// the rows will appear. It is the only loading cue; the header adds none.
struct TasksInitialLoadingState: View {
  var body: some View {
    HStack(spacing: LorvexDesign.Spacing.s) {
      ProgressView()
        .controlSize(.small)
      Text(LocalizedStringResource("tasks.loading.title", defaultValue: "Loading Tasks", table: "Localizable", bundle: LorvexL10n.bundle))
        .font(LorvexDesign.Typography.secondaryText)
        .foregroundStyle(.secondary)
      Spacer(minLength: 0)
    }
    .padding(.horizontal, LorvexDesign.Spacing.l)
    .padding(.vertical, LorvexDesign.Spacing.l)
    .frame(maxWidth: .infinity, alignment: .leading)
    .accessibilityIdentifier("tasks.initialLoading")
  }
}

/// The open tasks at the top of the Tasks workspace, straight under the
/// quick-add field. They carry no header: the field above them already says
/// this is the list being worked, and a title would only add an indent level.
///
/// Emit individual rows so the parent can measure the capped preview
/// immediately and load long lists a row at a time.
struct TaskOpenRows: View {
  let tasks: [LorvexTask]
  @Bindable var store: AppStore
  /// False while the rows are a preview whose overflow folds into Backlog,
  /// which then owns paging.
  var showsLoadMore = true
  @Environment(\.tracksTaskPreview) private var tracksTaskPreview

  // Anchor preferences are only consumed by the measured preview. Leave
  // scoped lists and search results to the lazy stack.
  @ViewBuilder
  private func row(_ task: LorvexTask) -> some View {
    let target = TaskRowDropTarget(task: task, store: store)
    if tracksTaskPreview {
      target.anchorPreference(key: PreviewTaskBounds.self, value: .bounds) {
        .init(rows: [(task.id, $0)])
      }
    } else {
      target
    }
  }

  var body: some View {
    ForEach(tasks) { task in
      // Keep the gap below quick add on the first real row. A clear
      // spacer counts as a very short task in LazyVStack's estimate.
      row(task)
        .padding(.top, task.id == tasks.first?.id ? LorvexDesign.Spacing.xs : 0)
        .taskReadingRule(visible: task.id != tasks.last?.id)
        .padding(.horizontal, LorvexDesign.Spacing.m)
    }
    if showsLoadMore && store.taskWorkspaceHasMore(status: .open) {
      WorkspaceTaskLoadMoreButton(isLoading: store.taskWorkspaceIsLoadingMore(status: .open)) {
        Task { await store.loadMoreTaskWorkspace(status: .open) }
      }
    }
  }
}

/// A folded group of the Tasks workspace (Backlog, Later, History): a quiet
/// fold row, then, when unfolded, one flat run of task rows on the same two
/// columns as the open tasks above. The group has no sub-headers; each row's
/// own status circle and metadata say what kind of task it is.
///
/// `pagedSections` are the workspace sections whose pages feed `tasks`. Load
/// More appears while any of them has another page, and fetches the next page
/// of each one that does.
///
/// Keep the first ten tasks in place when the person opens a section.
/// In All Tasks each group virtualizes its own rows below the header.
/// Search and scoped lists already have one lazy stack for the whole page.
struct TaskFoldSection: View {
  @Environment(\.tracksTaskPreview) private var tracksTaskPreview
  @Binding var isExpanded: Bool
  let title: String
  let tasks: [LorvexTask]
  let pagedSections: [TaskWorkspaceSection]
  @Bindable var store: AppStore
  /// The fold row's accessibility identifier.
  let accessibilityIdentifier: String

  private var sectionsWithMore: [TaskWorkspaceSection] {
    pagedSections.filter { store.taskWorkspaceHasMore(status: $0) }
  }

  var body: some View {
    let sectionsWithMore = sectionsWithMore
    if !tasks.isEmpty || !sectionsWithMore.isEmpty {
      WorkspaceTaskDisclosureHeader(
        isExpanded: $isExpanded,
        title: title,
        countText: sectionsWithMore.isEmpty
          ? tasks.count.formatted() : "\(tasks.count.formatted())+",
        accessibilityIdentifier: accessibilityIdentifier
      )
      .padding(.horizontal, WorkspaceTaskColumns.markerLeading)
      .padding(.top, LorvexDesign.Spacing.m)
      .padding(.bottom, LorvexDesign.Spacing.xs)
      // Measure the actual start of lazy content, including header
      // padding. There is no need to observe every task as it appears.
      .anchorPreference(key: PreviewTaskBounds.self, value: .bounds) { bounds in
        guard tracksTaskPreview, isExpanded, pagedSections == [.open], !tasks.isEmpty else { return .init() }
        return .init(backlog: bounds)
      }

      if isExpanded {
        if tracksTaskPreview {
          LazyVStack(alignment: .leading, spacing: 0) { rows }
        } else {
          rows
        }
        if !sectionsWithMore.isEmpty {
          WorkspaceTaskLoadMoreButton(
            isLoading: sectionsWithMore.contains { store.taskWorkspaceIsLoadingMore(status: $0) }
          ) {
            Task {
              for section in sectionsWithMore {
                await store.loadMoreTaskWorkspace(status: section)
              }
            }
          }
        }
      }
    }
  }

  private var rows: some View {
    ForEach(tasks) { task in
      TaskRowDropTarget(task: task, store: store)
        .taskReadingRule(visible: task.id != tasks.last?.id)
        .padding(.horizontal, LorvexDesign.Spacing.m)
    }
  }
}

struct TaskRowDropTarget: View {
  @Environment(\.measuringSearchOrigin) private var measuringSearchOrigin
  let task: LorvexTask
  @Bindable var store: AppStore
  /// Both sides of the Backlog fold show the same time for a task.
  /// Format only when a timed row is built, even in a very long list.
  var timeLabel: String? {
    guard task.status.isActionable, let time = store.todayStorage.taskTimes[task.id] else { return nil }
    return TodayCalmCopy.timeRange(start: time.lowerBound, end: time.upperBound)
  }

  private var isBatchSelected: Bool {
    store.taskWorkspaceSelectedTaskIDs.contains(task.id)
  }

  var body: some View {
    WorkspaceSelectableTaskRow(
      task: task,
      store: store,
      selectionSurface: .taskWorkspace,
      isBatchSelected: isBatchSelected,
      batchAccessibilityIdentifier: "tasks.row.batchSelect.\(task.id)",
      toggleBatchSelection: { store.toggleTaskWorkspaceBatchSelection(task.id) },
      openTask: { store.selectOnlyTaskInWorkspace(task.id) },
      isBlocked: store.isBlocked(task),
      // Unscoped, the workspace spans every list, so the owning list is the row's
      // most useful context. Scoped to one list, every row would repeat the list
      // already named in the header — the same reason a list's own detail pane
      // never shows it.
      showsOwningList: store.taskWorkspaceListScopeID == nil,
      timeLabel: timeLabel,
      searchQuery: store.taskWorkspaceResultQuery ?? ""
    )
    .background {
      if measuringSearchOrigin {
        Color.clear.anchorPreference(key: TaskSearchBounds.self, value: .bounds) { [(task.id, $0)] }
      }
    }
  }
}

private extension View {
  /// Carry the eye to the owning list on wide screens without boxing the
  /// completion targets or drawing a rule between unrelated groups.
  func taskReadingRule(visible: Bool) -> some View {
    overlay(alignment: .bottom) {
      if visible {
        Divider()
          .opacity(0.48)
          .padding(.leading, LorvexTaskRow.titleInset)
          .padding(.trailing, LorvexDesign.Spacing.s)
          .accessibilityHidden(true)
          .allowsHitTesting(false)
      }
    }
  }
}
