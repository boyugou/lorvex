import LorvexCore
import SwiftUI

/// Measure the table itself, after the sidebar, inspector, and lane insets.
/// AppKit uses 17 pt per column plus outer margins and a possible scroller.
/// Reserve that space and a readable title before giving a field its own column.
struct TaskTableLayout: Equatable {
  let showsDue: Bool
  let showsPriority: Bool
  let showsStatus: Bool
  let showsList: Bool

  init(width: CGFloat) {
    let columnInset: CGFloat = 17
    let sideMarginsAndScroller: CGFloat = 36
    var remaining = width - sideMarginsAndScroller - columnInset - TasksTableMetrics.titleColumn.min
    func fits(_ minimum: CGFloat) -> Bool {
      remaining -= minimum + columnInset
      return remaining >= 0
    }
    showsDue = fits(TasksTableMetrics.dueColumn.min)
    showsPriority = fits(TasksTableMetrics.priorityColumn.min)
    showsStatus = fits(TasksTableMetrics.statusColumn.min)
    showsList = fits(TasksTableMetrics.listColumn.min)
  }
}

// AppKit can start at the ideal widths when the table remounts on a
// list change, only shrinking them on the next resize. Start at the fitted
// minimum and let the native header distribute the remaining width.
private enum TasksTableMetrics {
  static let statusColumn: (min: CGFloat, max: CGFloat) = (108, 120)
  static let priorityColumn: (min: CGFloat, max: CGFloat) = (80, 92)
  static let titleColumn: (min: CGFloat, max: CGFloat) = (216, WorkspaceAuditLaneMetrics.maxWidth)
  static let dueColumn: (min: CGFloat, max: CGFloat) = (92, 124)
  static let listColumn: (min: CGFloat, max: CGFloat) = (120, 170)
}

/// Flat, sortable `Table` view for the macOS Tasks workspace.
///
/// Shows all tasks across every status (open, deferred, someday, completed,
/// cancelled) in a single table with sortable Priority, Status, Title, Due,
/// and List columns. Cells use the same compact semantic tokens as task rows,
/// so audit mode is denser without turning into a wall of status text.
/// Multi-selection (Set<ID>) is shared with the List workspace so batch actions
/// work identically in both view modes. Scoped to one list, the table drops its
/// List column, since every row would repeat the list the header names. A row
/// drags like a list-mode row: onto a sidebar list to move it, with the whole
/// selection riding along when the row is one of several selected.
struct TasksTableWorkspaceView: View {
  @Bindable var store: AppStore
  @Environment(\.undoManager) private var undoManager
  let tasks: [LorvexTask]
  let sortOrder: Binding<[KeyPathComparator<LorvexTask>]>
  let selection: Binding<Set<LorvexTask.ID>>

  @State private var viewport = TaskTableViewport()
  @State private var layout = TaskTableLayout(width: 0)

  var body: some View {
    // Compute the list-name lookup once per render and thread it into the table,
    // rather than rebuilding the dictionary on every `body`/cell access.
    let listNames = store.taskListNamesByID
    return WorkspaceAuditLane {
      table(sortedTasks: tasks, listNames: listNames)
        .onChange(of: store.hasActiveSearch) { _, active in
          if active, store.taskWorkspaceResultQuery == "" { viewport.remember(tasks) }
        }
        .onChange(of: store.taskWorkspaceResultQuery) { _, query in
          viewport.move(toResults: query != "", tasks: tasks)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onGeometryChange(for: TaskTableLayout.self) { proxy in
          TaskTableLayout(width: proxy.size.width)
        } action: {
          layout = $0
        }
        .lorvexInsetPanel(padding: 0)
        .clipShape(RoundedRectangle(cornerRadius: LorvexDesign.Radius.m))
        .accessibilityIdentifier("tasks.table.auditSurface")
    }
    .padding(.horizontal, WorkspaceTaskColumns.edge)
    .padding(.bottom, LorvexDesign.Spacing.m)
  }

  /// Removing a sorted column makes AppKit write back an empty descriptor
  /// list. Keep sorting the model by the full order, including hidden keys
  /// and the ID tie breaker. Give AppKit only the visible primary arrow.
  private func headerOrder(isListScoped: Bool) -> Binding<[KeyPathComparator<LorvexTask>]> {
    Binding(
      get: {
        guard let first = sortOrder.wrappedValue.first,
          let column = TasksAuditSortColumn.allCases.first(where: { $0.keyPath == first.keyPath })
        else { return [] }
        let visible =
          switch column {
          case .title: true
          case .due: layout.showsDue
          case .priority: layout.showsPriority
          case .status: layout.showsStatus
          case .list: layout.showsList && !isListScoped
          }
        return visible ? [first] : []
      },
      set: { descriptors in
        guard let first = descriptors.first else { return }
        sortOrder.wrappedValue = [first] + sortOrder.wrappedValue.filter { $0.keyPath != first.keyPath }
      })
  }

  private func table(sortedTasks: [LorvexTask], listNames: [String: String]) -> some View {
    let firstID = sortedTasks.first?.id
    let searchQuery = store.taskWorkspaceResultQuery ?? ""
    let isListScoped = store.taskWorkspaceListScopeID != nil
    return Table(of: LorvexTask.self, selection: selection, sortOrder: headerOrder(isListScoped: isListScoped)) {
      TableColumn(
        String(localized: "tasks.column.title", defaultValue: "Title", table: "Localizable", bundle: LorvexL10n.bundle),
        value: \.title
      ) { task in
        TaskTableTitleCell(
          task: task, layout: layout,
          isBlocked: !layout.showsStatus && store.isBlocked(task),
          listName: isListScoped || layout.showsList ? nil : task.listID.flatMap { listNames[$0] },
          searchQuery: searchQuery,
          searchMatch: task.rowSearchMatch(for: searchQuery, tagLimit: LorvexTaskRow.tagLimit)
        )
        .background {
          if task.id == firstID {
            TaskTableViewport.Anchor(viewport: viewport)
              .frame(width: 0, height: 0).allowsHitTesting(false).accessibilityHidden(true)
          }
        }
      }
      .width(
        min: layout.showsDue ? TasksTableMetrics.titleColumn.min : 80,
        ideal: TasksTableMetrics.titleColumn.min,
        max: TasksTableMetrics.titleColumn.max
      )

      if layout.showsDue {
        TableColumn(
          String(localized: "tasks.column.due", defaultValue: "Due", table: "Localizable", bundle: LorvexL10n.bundle),
          value: \.dueDate,
          comparator: OptionalDateComparator()
        ) { task in
          TaskTableDueCell(task: task)
        }
        .width(
          min: TasksTableMetrics.dueColumn.min,
          ideal: TasksTableMetrics.dueColumn.min,
          max: TasksTableMetrics.dueColumn.max
        )
      }

      if layout.showsPriority {
        TableColumn(
          String(
            localized: "tasks.column.priority", defaultValue: "Priority", table: "Localizable",
            bundle: LorvexL10n.bundle),
          value: \.priority
        ) { task in
          TaskTablePriorityCell(priority: task.priority)
        }
        .width(
          min: TasksTableMetrics.priorityColumn.min,
          ideal: TasksTableMetrics.priorityColumn.min,
          max: TasksTableMetrics.priorityColumn.max
        )
      }

      if layout.showsStatus {
        TableColumn(
          String(
            localized: "tasks.column.status", defaultValue: "Status", table: "Localizable", bundle: LorvexL10n.bundle),
          value: \.status
        ) { task in
          VStack(alignment: .leading, spacing: LorvexDesign.Spacing.xxs) {
            TaskTableStatusCell(status: task.status, isBlocked: store.isBlocked(task))
            if let handoff = ScheduleHandoff(task: task, label: TaskDisplayText.delegation) {
              handoff.caption
            }
          }
        }
        .width(
          min: TasksTableMetrics.statusColumn.min,
          ideal: TasksTableMetrics.statusColumn.min,
          max: TasksTableMetrics.statusColumn.max
        )
      }

      if !isListScoped && layout.showsList {
        TableColumn(
          String(localized: "tasks.column.list", defaultValue: "List", table: "Localizable", bundle: LorvexL10n.bundle),
          value: \.listID,
          comparator: ListNameComparator(namesByID: listNames)
        ) { task in
          if let listID = task.listID, let name = listNames[listID] {
            Text(userContent: name)
              .font(LorvexDesign.Typography.tertiaryText)
              .foregroundStyle(.secondary)
              .lineLimit(1)
              .help(name)
          }
        }
        .width(
          min: TasksTableMetrics.listColumn.min,
          ideal: TasksTableMetrics.listColumn.min,
          max: TasksTableMetrics.listColumn.max
        )
      }
    } rows: {
      ForEach(sortedTasks) { task in
        TableRow(task)
          .draggable(store.taskDragPayload(for: task, on: .taskWorkspace))
      }
    }
    .contextMenu(forSelectionType: LorvexTask.ID.self) { ids in
      let selectedTasks = sortedTasks.filter { ids.contains($0.id) }
      if let task = selectedTasks.first, selectedTasks.count == 1 {
        WorkspaceTaskContextMenu(store: store, task: task)
      } else if selectedTasks.count > 1 {
        TaskBatchActionMenuContent(
          store: store,
          selectionSurface: .taskWorkspace,
          canActOnSelection: selectedTasks.contains {
            $0.status.isActive
          },
          canReopenSelection: selectedTasks.contains {
            $0.status.isResolved
          },
          canMoveSelectionToSomeday: selectedTasks.contains { $0.status == .open },
          complete: { Task { await store.completeTaskWorkspaceSelection(undoManager: undoManager) } },
          deferToTomorrow: { Task { await store.deferTaskWorkspaceSelection(undoManager: undoManager) } },
          cancel: { Task { await store.cancelTaskWorkspaceSelection() } },
          reopen: { Task { await store.reopenTaskWorkspaceSelection() } },
          moveToSomeday: { Task { await store.markTaskWorkspaceSelectionSomeday(undoManager: undoManager) } },
          move: { listID in
            Task { await store.moveTaskWorkspaceSelection(toListID: listID, undoManager: undoManager) }
          }
        )
      }
    }
    .cancelSelectedTaskOnDelete(store, on: .taskWorkspace)
    .copySelectedTasksAsText(store, on: .taskWorkspace)
  }
}

/// A task's state in words. An open task whose dependencies are unfinished
/// reads "Blocked" with the lock its list-row badge uses, in place of "Open";
/// every other state keeps its own word and symbol.
private struct TaskTableStatusCell: View {
  let status: LorvexTask.Status
  var isBlocked = false

  private var showsBlocked: Bool { isBlocked && status == .open }

  var body: some View {
    let name = showsBlocked ? TaskDisplayText.blocked : status.localizedName
    Label(name, systemImage: showsBlocked ? "lock.fill" : status.statusSymbolName)
      .font(LorvexDesign.Typography.tertiaryText.weight(.medium))
      .foregroundStyle(showsBlocked ? LorvexDesign.Palette.blocked : status.statusTint)
      .lineLimit(1)
      .accessibilityLabel(name)
  }
}

private struct TaskTablePriorityCell: View {
  let priority: LorvexTask.Priority

  var body: some View {
    Text(priority.localizedName)
      .font(LorvexDesign.Typography.tertiaryText.weight(.semibold))
      .foregroundStyle(priority.priorityTint)
      .lineLimit(1)
      .padding(.horizontal, LorvexDesign.Spacing.sm)
      .padding(.vertical, LorvexDesign.Spacing.xxs)
      .background(priority.priorityTint.opacity(0.10), in: Capsule())
      .accessibilityLabel(priority.localizedPhrase)
  }
}

private struct TaskTableTitleCell: View {
  @Environment(\.lorvexProductTimeZone) private var zone
  let task: LorvexTask
  let layout: TaskTableLayout
  let isBlocked: Bool
  let listName: String?
  let searchQuery: String
  /// Why the task is in the search results when its title does not show the
  /// searched word, quoted under the title as in list mode
  /// (``LorvexTask/rowSearchMatch(for:tagLimit:)``).
  var searchMatch: LorvexTaskSearchMatch? = nil

  private var isInactive: Bool {
    task.status.isResolved
  }

  /// Finished, cancelled and parked (Someday) tasks read muted, as a list row's
  /// title does; only the resolved ones are struck through.
  private var isDormant: Bool { isInactive || task.status == .someday }

  private var secondaryText: String? {
    var parts: [String] = []
    if layout.showsStatus, let listName { parts.append(listName) }
    if let plan = LorvexTaskRowPlan(task, timeZone: zone) { parts.append(plan.workOnly) }
    if let minutes = task.estimatedMinutes { parts.append(LorvexDurationFormat.minutes(minutes)) }
    parts.append(contentsOf: task.metadataTags(limit: LorvexTaskRow.tagLimit, excluding: searchMatch))
    return parts.isEmpty ? nil : parts.joined(separator: " · ")
  }

  /// The estimate and tags line as VoiceOver reads it: the same spelled-out
  /// duration and `#tag` words a list row's label uses, in place of the
  /// abbreviation and the middle dots the line draws.
  private var secondarySpokenText: String? {
    var parts: [String] = []
    if layout.showsStatus, let listName { parts.append(listName) }
    if let plan = LorvexTaskRowPlan(task, timeZone: zone) { parts.append(plan.workOnly) }
    if let minutes = task.estimatedMinutes {
      parts.append(LorvexDurationFormat.minutes(minutes, style: .spoken))
    }
    parts.append(contentsOf: task.metadataTags(limit: LorvexTaskRow.tagLimit, excluding: searchMatch).map { "#\($0)" })
    return parts.isEmpty ? nil : parts.joined(separator: ", ")
  }

  var body: some View {
    VStack(alignment: .leading, spacing: LorvexDesign.Spacing.xxs) {
      Text(taskTitle: task.title, matching: searchQuery)
        .font(LorvexDesign.Typography.primaryText)
        .foregroundStyle(isDormant ? AnyShapeStyle(.secondary) : AnyShapeStyle(.primary))
        .strikethrough(isInactive, color: .secondary)
        .lineLimit(2)
        .help(task.title)
      if let searchMatch { LorvexSearchExcerptLine(match: searchMatch) }
      if !layout.showsStatus {
        compactDetails
        if let handoff = ScheduleHandoff(task: task, label: TaskDisplayText.delegation) {
          handoff.caption
        }
      }
      if let secondaryText {
        Text(userContent: secondaryText)
          .font(LorvexDesign.Typography.tertiaryText)
          .foregroundStyle(.secondary)
          .lineLimit(1)
          .help(secondaryText)
          .accessibilityLabel(secondarySpokenText ?? secondaryText)
      }
    }
    // Keep short titles at the same baseline height as a title and
    // one line of details. Wrapped titles and excerpts can grow.
    .frame(minHeight: 33)
  }

  private var compactDetails: some View {
    HStack(spacing: LorvexDesign.Spacing.s) {
      TaskTableStatusCell(status: task.status, isBlocked: isBlocked)
      if !layout.showsPriority {
        TaskTablePriorityCell(priority: task.priority)
      }
      if !layout.showsDue {
        TaskTableDueCell(task: task, inline: true)
          .layoutPriority(1)
      }
      if let listName {
        Text(userContent: listName)
          .font(LorvexDesign.Typography.tertiaryText)
          .foregroundStyle(.secondary)
          .lineLimit(1)
          .help(listName)
          .layoutPriority(-1)
      }
    }
  }
}

private struct TaskTableDueCell: View {
  let task: LorvexTask
  var inline = false
  @Environment(\.lorvexProductTimeZone) private var productTimeZone

  var body: some View {
    // Equivalent display to task.dueRelativeLabel(), but backed by the cached
    // core formatter and computed once for this cell body.
    let label = task.cachedDueRelativeLabel(timeZone: productTimeZone)
    let isOverdue = task.isOverdue(timeZone: productTimeZone)
    let isDueSoon = task.isDueSoon(timeZone: productTimeZone)
    if let label {
      HStack(spacing: LorvexDesign.Spacing.xs) {
        if isOverdue {
          Image(systemName: "clock.badge.exclamationmark")
            .accessibilityHidden(true)
        }
        Text(inline && !isOverdue ? LorvexTaskRowPlan.dueLabel(label) : label)
          .lineLimit(1)
          .monospacedDigit()
      }
      .font(LorvexDesign.Typography.tertiaryText)
      .foregroundStyle(
        isOverdue
          ? AnyShapeStyle(LorvexDesign.Palette.textTint(LorvexDesign.Palette.overdue))
          : isDueSoon
            ? AnyShapeStyle(LorvexDesign.Palette.textTint(LorvexDesign.Palette.dueSoon)) : AnyShapeStyle(.secondary)
      )
      .padding(.horizontal, isOverdue ? LorvexDesign.Spacing.sm : 0)
      .padding(.vertical, isOverdue ? LorvexDesign.Spacing.xxs : 0)
      .background {
        if isOverdue {
          Capsule()
            .fill(LorvexDesign.Palette.overdue.opacity(0.10))
        }
      }
      .accessibilityLabel(taskDueAccessibilityPhrase(task, timeZone: productTimeZone) ?? label)
    }
  }
}

/// `KeyPathComparator`-compatible comparator for `Date?` columns: nil sorts
/// last so tasks without a due date appear at the bottom when sorting
/// ascending.
struct OptionalDateComparator: SortComparator {
  var order: SortOrder = .forward

  func compare(_ lhs: Date?, _ rhs: Date?) -> ComparisonResult {
    switch (lhs, rhs) {
    case (.none, .none): return .orderedSame
    case (.none, .some): return order == .forward ? .orderedDescending : .orderedAscending
    case (.some, .none): return order == .forward ? .orderedAscending : .orderedDescending
    case let (.some(l), .some(r)):
      let cmp = l < r ? ComparisonResult.orderedAscending : l > r ? .orderedDescending : .orderedSame
      return order == .forward ? cmp : cmp.reversed
    }
  }
}

/// Sorts the List column by the resolved list *name* shown in each cell, not
/// the opaque `listID`. User-created lists carry a generated entity id, so an
/// id sort bears no relation to the displayed order. Tasks with no list (or an
/// unresolved id) sort last.
struct ListNameComparator: SortComparator {
  var order: SortOrder = .forward
  var namesByID: [String: String] = [:]

  func compare(_ lhs: String?, _ rhs: String?) -> ComparisonResult {
    let lname = lhs.flatMap { namesByID[$0] }
    let rname = rhs.flatMap { namesByID[$0] }
    switch (lname, rname) {
    case (.none, .none): return .orderedSame
    case (.none, .some): return order == .forward ? .orderedDescending : .orderedAscending
    case (.some, .none): return order == .forward ? .orderedAscending : .orderedDescending
    case let (.some(l), .some(r)):
      // Finder-style numeric-aware ordering, matching the repo's standard for
      // user-facing name sorting (list names, etc.).
      let cmp = l.localizedStandardCompare(r)
      return order == .forward ? cmp : cmp.reversed
    }
  }

  // `namesByID` is not Hashable; hash on `order` only (collisions are allowed
  // and `==` still distinguishes differing name maps).
  func hash(into hasher: inout Hasher) {
    hasher.combine(order)
  }
}

private extension ComparisonResult {
  var reversed: ComparisonResult {
    switch self {
    case .orderedAscending: .orderedDescending
    case .orderedDescending: .orderedAscending
    case .orderedSame: .orderedSame
    }
  }
}
