import LorvexCore
import SwiftUI

/// A search keeps the same header height as the list it narrows. Only
/// count rows belonging to the current query, including folded matches.
struct TaskSearchCount: Equatable {
  let count: Int
  let hasMore: Bool

  @MainActor
  init?(_ store: AppStore) {
    guard store.hasActiveSearch, store.taskWorkspaceHasLoaded,
      store.taskWorkspaceResultQuery == store.trimmedSearchText
    else { return nil }
    // Deferred and hidden-until sections can share a task.
    count = Set(store.taskWorkspaceGroups.joined().lazy.map(\.id)).count
    hasMore = TaskWorkspaceSection.allCases.contains { store.taskWorkspaceHasMore(status: $0) }
  }

  var label: String { count.formatted() + (hasMore ? "+" : "") }
}

struct TasksWorkspaceHeader: View {
  let store: AppStore
  var searchAllTasks: LorvexEmptyStateAction? = nil
  let title: String
  let subtitle: String
  let icon: String
  let iconTint: Color?

  var body: some View {
    WorkspacePlanHeaderChrome {
      if let priority = store.taskWorkspacePriorityFilter {
        // Measure the full row together. A label that fits the button
        // alone can still push the title outside the workspace margins.
        ViewThatFits(in: .horizontal) {
          filteredHeader(priority, showsTitle: true)
          filteredHeader(priority, showsTitle: false)
        }
      } else if let searchAllTasks {
        ViewThatFits(in: .horizontal) {
          scopedHeader(searchAllTasks, showsTitle: true)
          scopedHeader(searchAllTasks, showsTitle: false)
        }
      } else {
        identity
      }
    }
  }

  private func scopedHeader(_ action: LorvexEmptyStateAction, showsTitle: Bool) -> some View {
    HStack(spacing: LorvexDesign.Spacing.s) {
      // Allow the title to yield its unused space before dropping the action label.
      identity
        .frame(idealWidth: WorkspaceHeaderTitleMetrics.minimumIdentityWidth, alignment: .leading)
      Spacer(minLength: 0)
      Button(action: action.handler) {
        HStack(spacing: LorvexDesign.Spacing.xs) {
          Image(systemName: action.systemImage)
          if showsTitle { Text(action.title).lineLimit(1) }
        }
        .fixedSize()
        .font(LorvexDesign.Typography.secondaryText)
        .foregroundStyle(.tint)
      }
      .buttonStyle(WorkspaceToolbarButtonStyle())
      .accessibilityLabel(action.title)
      .accessibilityIdentifier("tasks.header.searchAll")
      .help(action.title)
    }
  }

  private var identity: some View {
    WorkspaceHeaderIdentity(
      title: title,
      subtitle: subtitle,
      icon: icon,
      accessibilityIdentifier: "tasks.header.identity"
    ) {
      if store.hasActiveSearch, store.taskWorkspaceLoadFailureMessage == nil {
        searchSummary
      }
    }
    .tint(iconTint)
  }

  private func filteredHeader(_ priority: LorvexTask.Priority, showsTitle: Bool) -> some View {
    HStack(spacing: LorvexDesign.Spacing.s) {
      identity
      Spacer(minLength: 0)
      removeFilter(priority, showsTitle: showsTitle)
    }
  }

  private var searchSummary: some View {
    let count = TaskSearchCount(store)
    let results = String(
      localized: "common.search_results", defaultValue: "Search Results",
      table: "Localizable", bundle: LorvexL10n.bundle)
    let query = store.trimmedSearchText
    return HStack(spacing: LorvexDesign.Spacing.s) {
      if searchAllTasks == nil {
        Image(systemName: "chevron.forward")
          .font(LorvexDesign.Typography.tertiaryText.weight(.semibold))
          .foregroundStyle(.tertiary)
          .accessibilityHidden(true)
        ViewThatFits(in: .horizontal) {
          Text(results).lineLimit(1)
          Image(systemName: "magnifyingglass").accessibilityLabel(results)
        }
      }
      if let count {
        Text(verbatim: count.label)
          .font(LorvexDesign.Typography.secondaryText.weight(.semibold))
          .monospacedDigit()
          .padding(.horizontal, LorvexDesign.Spacing.sm)
          .padding(.vertical, LorvexDesign.Spacing.xxs)
          .background(.quaternary, in: Capsule())
          .fixedSize()
      }
    }
    .font(LorvexDesign.Typography.primaryText)
    .foregroundStyle(.secondary)
    .help(query)
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(results)
    .accessibilityValue(
      count?.label
        ?? String(
          format: String(
            localized: "tasks.header.searching", defaultValue: "Searching “%@”",
            table: "Localizable", bundle: LorvexL10n.bundle), query))
  }

  private func filterLabel(_ priority: LorvexTask.Priority, showsTitle: Bool) -> some View {
    HStack(spacing: LorvexDesign.Spacing.sm) {
      Image(systemName: priority.prioritySymbolName).foregroundStyle(priority.priorityTint)
      if showsTitle { Text(priority.localizedPhrase).lineLimit(1) }
      Image(systemName: "xmark").imageScale(.small).foregroundStyle(.secondary)
    }
  }

  private func removeFilter(_ priority: LorvexTask.Priority, showsTitle: Bool) -> some View {
    let clear = String(
      localized: "tasks.empty.show_all_priorities", defaultValue: "Show All Priorities",
      table: "Localizable", bundle: LorvexL10n.bundle)
    return Button {
      store.taskWorkspacePriorityFilter = nil
    } label: {
      filterLabel(priority, showsTitle: showsTitle)
        .font(LorvexDesign.Typography.secondaryText.weight(.medium))
        .padding(.horizontal, LorvexDesign.Spacing.s)
        .frame(height: 24)
        .background(.quaternary, in: Capsule())
        .contentShape(Capsule())
    }
    .buttonStyle(.plain)
    .help(lorvexPairLabel(priority.localizedPhrase, clear))
    .accessibilityLabel(clear)
    .accessibilityValue(priority.localizedPhrase)
    .accessibilityIdentifier("tasks.header.clearPriority")
  }
}

/// Queue/Audit view switch plus the priority filter, as a toolbar pull-down.
/// Both pickers are inline, so their choices sit in the menu itself under
/// their names rather than behind two one-item submenus. The label keeps its
/// title: the glyph alone does not say "view options".
struct TasksReviewOptionsMenu: View {
  @Binding var isTableMode: Bool
  var listOrder: Binding<TaskListOrdering.Order>?
  @Binding var priorityFilter: LorvexTask.Priority?
  @Binding var sortOrder: [KeyPathComparator<LorvexTask>]
  let listNames: [String: String]
  let isListScoped: Bool

  private var sortColumn: Binding<TasksAuditSortColumn> {
    Binding(
      get: {
        let column = TasksAuditSortColumn.allCases.first { $0.keyPath == sortOrder.first?.keyPath }
        if isListScoped && column == .list { return .priority }
        return column ?? .priority
      },
      set: { column in
        sortOrder = [column.comparator(order: .forward, listNames: listNames), KeyPathComparator(\.id)]
      })
  }

  private var label: String {
    String(localized: "tasks.view.menu", defaultValue: "View Options", table: "Localizable", bundle: LorvexL10n.bundle)
  }

  private var systemImage: String {
    if isTableMode { return "tablecells" }
    return priorityFilter == nil ? "slider.horizontal.3" : "line.3.horizontal.decrease.circle.fill"
  }

  var body: some View {
    WorkspaceViewOptionsMenu(title: label, symbol: systemImage, active: isTableMode || priorityFilter != nil) {
      Picker(
        String(localized: "tasks.view.mode", defaultValue: "View", table: "Localizable", bundle: LorvexL10n.bundle),
        selection: $isTableMode
      ) {
        Label(
          String(localized: "tasks.view.list", defaultValue: "Queue", table: "Localizable", bundle: LorvexL10n.bundle),
          systemImage: "checklist"
        )
        .tag(false)

        Label(
          String(localized: "tasks.view.table", defaultValue: "Audit", table: "Localizable", bundle: LorvexL10n.bundle),
          systemImage: "tablecells"
        )
        .tag(true)
      }
      .pickerStyle(.inline)
      .accessibilityIdentifier("tasks.header.viewMode")

      Divider()

      if isTableMode {
        auditSorting
      } else {
        if let listOrder {
          Picker(
            String(
              localized: "tasks.audit.sort_by", defaultValue: "Sort by", table: "Localizable", bundle: LorvexL10n.bundle
            ),
            selection: listOrder
          ) {
            Text(
              String(
                localized: "calendar.field.date", defaultValue: "Date", table: "Localizable", bundle: LorvexL10n.bundle)
            )
            .tag(TaskListOrdering.Order.date)
            Text(TasksAuditSortColumn.priority.title).tag(TaskListOrdering.Order.priority)
          }
          .pickerStyle(.inline)
          .accessibilityIdentifier("tasks.header.listOrder")
          Divider()
        }
        queuePriority
      }
    }
    .help(label)
    .accessibilityLabel(label)
    .accessibilityIdentifier("tasks.header.viewOptions")
  }

  private var queuePriority: some View {
    Picker(
      String(
        localized: "tasks.filter.priority", defaultValue: "Priority", table: "Localizable", bundle: LorvexL10n.bundle),
      selection: $priorityFilter
    ) {
      Text(String(localized: "tasks.filter.all", defaultValue: "All", table: "Localizable", bundle: LorvexL10n.bundle))
        .tag(nil as LorvexTask.Priority?)
      ForEach(LorvexTask.Priority.allCases, id: \.self) { priority in
        Text(priority.localizedName)
          .tag(Optional(priority))
      }
    }
    .pickerStyle(.inline)
    .accessibilityIdentifier("tasks.header.priorityFilter")
  }

  @ViewBuilder
  private var auditSorting: some View {
    Picker(
      String(
        localized: "tasks.audit.sort_by", defaultValue: "Sort by", table: "Localizable", bundle: LorvexL10n.bundle),
      selection: sortColumn
    ) {
      ForEach(TasksAuditSortColumn.allCases.filter { !isListScoped || $0 != .list }, id: \.self) { column in
        Text(column.title).tag(column)
      }
    }
    .pickerStyle(.inline)
    .accessibilityIdentifier("tasks.header.sortColumn")

    Toggle(
      String(
        localized: "tasks.audit.reverse_sort", defaultValue: "Reverse Order", table: "Localizable",
        bundle: LorvexL10n.bundle),
      isOn: Binding(
        get: { sortOrder.first?.order == .reverse },
        set: { reverse in
          let direction: SortOrder = reverse ? .reverse : .forward
          sortOrder = [
            sortColumn.wrappedValue.comparator(order: direction, listNames: listNames), KeyPathComparator(\.id),
          ]
        })
    )
    .accessibilityIdentifier("tasks.header.reverseSort")
  }
}

enum TasksAuditSortColumn: CaseIterable {
  case status, priority, title, due, list

  var title: String {
    switch self {
    case .status:
      String(localized: "tasks.column.status", defaultValue: "Status", table: "Localizable", bundle: LorvexL10n.bundle)
    case .priority:
      String(
        localized: "tasks.column.priority", defaultValue: "Priority", table: "Localizable", bundle: LorvexL10n.bundle)
    case .title:
      String(localized: "tasks.column.title", defaultValue: "Title", table: "Localizable", bundle: LorvexL10n.bundle)
    case .due:
      String(localized: "tasks.column.due", defaultValue: "Due", table: "Localizable", bundle: LorvexL10n.bundle)
    case .list:
      String(localized: "tasks.column.list", defaultValue: "List", table: "Localizable", bundle: LorvexL10n.bundle)
    }
  }

  var keyPath: PartialKeyPath<LorvexTask> {
    switch self {
    case .status: \LorvexTask.status
    case .priority: \LorvexTask.priority
    case .title: \LorvexTask.title
    case .due: \LorvexTask.dueDate
    case .list: \LorvexTask.listID
    }
  }

  func comparator(order: SortOrder, listNames: [String: String]) -> KeyPathComparator<LorvexTask> {
    switch self {
    case .status: KeyPathComparator(\.status, order: order)
    case .priority: KeyPathComparator(\.priority, order: order)
    case .title: KeyPathComparator(\.title, order: order)
    case .due: KeyPathComparator(\.dueDate, comparator: OptionalDateComparator(), order: order)
    case .list: KeyPathComparator(\.listID, comparator: ListNameComparator(namesByID: listNames), order: order)
    }
  }
}

/// Batch actions over the multi-selected queue rows, shown in the toolbar only
/// while more than one row is selected.
struct TasksSelectionActionMenu: View {
  @Bindable var store: AppStore
  @Environment(\.undoManager) private var undoManager

  var body: some View {
    Menu {
      TaskBatchActionMenuContent(
        store: store,
        selectionSurface: .taskWorkspace,
        canActOnSelection: store.taskWorkspaceSelectedTasks.contains {
          $0.status.isActive
        },
        canReopenSelection: store.taskWorkspaceSelectedTasks.contains {
          $0.status.isResolved
        },
        canMoveSelectionToSomeday: store.taskWorkspaceSelectedTasks.contains { $0.status == .open },
        complete: { Task { await store.completeTaskWorkspaceSelection(undoManager: undoManager) } },
        deferToTomorrow: { Task { await store.deferTaskWorkspaceSelection(undoManager: undoManager) } },
        cancel: { Task { await store.cancelTaskWorkspaceSelection() } },
        reopen: { Task { await store.reopenTaskWorkspaceSelection() } },
        moveToSomeday: { Task { await store.markTaskWorkspaceSelectionSomeday(undoManager: undoManager) } },
        move: { listID in
          Task { await store.moveTaskWorkspaceSelection(toListID: listID, undoManager: undoManager) }
        }
      )
    } label: {
      Label(
        selectionActionsLabel,
        systemImage: "checklist.checked"
      )
      .labelStyle(.titleAndIcon)
    }
    .help(selectionActionsLabel)
    .accessibilityLabel(selectionActionsAccessibilityLabel)
    .accessibilityIdentifier("tasks.header.selectionActions")
  }

  private var selectionActionsLabel: String {
    String(
      localized: "tasks.header.selection_actions",
      defaultValue: "Selection Actions",
      table: "Localizable",
      bundle: LorvexL10n.bundle
    )
  }

  private var selectionActionsAccessibilityLabel: String {
    String(
      localized: "tasks.selection.count",
      defaultValue: "\(store.taskWorkspaceSelectionCount) selected",
      table: "Localizable", bundle: LorvexL10n.bundle)
  }
}
