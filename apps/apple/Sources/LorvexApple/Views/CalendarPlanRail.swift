import LorvexCore
import SwiftUI

/// The Calendar's "Unplanned Tasks" rail: the open tasks that have no planned
/// day, in the canonical task order, beside the grid. Each row drags by id, so a
/// task goes from here onto a time in a day column, a day's all-day strip, or a
/// month cell without leaving the calendar; planning it removes it from the
/// rail. A row opens its task on a click, Return, or Space and carries the same
/// context menu as every other task list. Show the list and estimate with the
/// other facts so a person can pick the right task and a gap that fits it.
///
/// Search covers every eligible task, and shows once there are more than a
/// glance takes in. Load More extends the visible list in place.
struct CalendarPlanRail: View {
  @Bindable var store: AppStore
  let openTask: (LorvexTask) -> Void
  var isVisible = true
  var belowGrid = false
  var planPage: CalendarPlanPage?

  @State private var searchText = ""
  @FocusState private var searchFocused: Bool
  private var phrase: String { searchText.trimmingCharacters(in: .whitespacesAndNewlines) }
  @FocusState private var focusedTaskID: String?

  /// Tasks a person can look through without searching.
  static let glance = 8
  /// Puts a row's circle on the header's edge.
  private static let rowInset = LorvexDesign.Spacing.s + LorvexDesign.Spacing.xxs

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      let controls = belowGrid ? AnyLayout(HStackLayout(spacing: 0)) : AnyLayout(VStackLayout(spacing: 0))
      controls {
        header
        if !belowGrid { Divider() }
        if store.calendarUnplannedTotal > Self.glance || !searchText.isEmpty || searchFocused {
          searchField
            .frame(maxWidth: belowGrid ? 256 : .infinity)
        }
      }
      .background(belowGrid ? AnyShapeStyle(.bar) : AnyShapeStyle(.clear))
      if belowGrid { Divider() }
      if store.calendarStorage.unplanned.readFailed {
        Button(
          String(
            localized: "common.try_again", defaultValue: "Try Again", table: "Localizable",
            bundle: LorvexL10n.bundle)
        ) { Task { await store.reloadCalendarUnplannedTasksIfShown() } }
        .padding(LorvexDesign.Spacing.m)
      }
      if let tasks = store.calendarUnplannedTasks {
        if tasks.isEmpty {
          emptyState
        } else {
          list(tasks)
        }
      } else {
        Spacer(minLength: 0)
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    .opacity(isVisible ? 1 : 0)
    .disabled(!isVisible)
    .allowsHitTesting(isVisible)
    .accessibilityElement(children: .contain)
    .accessibilityLabel(CalendarPlanRailCopy.title)
    .accessibilityIdentifier("calendar.planRail")
    .accessibilityHidden(!isVisible)
    .onChange(of: isVisible) { _, visible in
      if !visible {
        searchFocused = false
        focusedTaskID = nil
      }
    }
    .task(id: phrase) {
      let query = phrase
      guard await LorvexSearchDebounce.shouldSearch(query) else { return }
      await store.showCalendarUnplannedTasks(matching: query)
    }
    .onDisappear { store.hideCalendarUnplannedTasks() }
  }

  /// The title band on the shared bar chrome. It reserves the line height of a
  /// workspace's large title, so its divider meets the Calendar header's across
  /// the window.
  private var header: some View {
    WorkspaceReviewHeaderChrome {
      ZStack(alignment: .leading) {
        Text(verbatim: " ")
          .font(LorvexDesign.Typography.screenTitle)
          .hidden()
        HStack(alignment: .firstTextBaseline) {
          Text(CalendarPlanRailCopy.title)
            .font(LorvexDesign.Typography.primaryEmphasis)
            .lineLimit(1)
            .accessibilityAddTraits(.isHeader)
          if !belowGrid { Spacer(minLength: LorvexDesign.Spacing.s) }
          if store.calendarUnplannedTotal > 0 {
            Text(store.calendarUnplannedTotal.formatted(.number.locale(LorvexClockFormat.displayLocale)))
              .font(LorvexDesign.Typography.secondaryText)
              .foregroundStyle(.secondary)
              .accessibilityIdentifier("calendar.planRail.count")
          }
          if belowGrid { Spacer(minLength: 0) }
        }
      }
    }
  }

  private var searchField: some View {
    HStack(spacing: LorvexDesign.Spacing.s) {
      Image(systemName: "magnifyingglass").foregroundStyle(.secondary).accessibilityHidden(true)
      TextField(
        String(
          localized: "task_detail.dependencies.search_placeholder", defaultValue: "Search tasks",
          table: "Localizable", bundle: LorvexL10n.bundle), text: $searchText
      )
      .textFieldStyle(.plain)
      .focused($searchFocused)
      .onExitCommand {
        if searchText.isEmpty { searchFocused = false } else { searchText = "" }
      }
      .accessibilityIdentifier("calendar.planRail.search")
      if !searchText.isEmpty {
        Button {
          searchText = ""
          searchFocused = true
        } label: {
          Label(
            String(
              localized: "common.clear_search", defaultValue: "Clear Search", table: "Localizable",
              bundle: LorvexL10n.bundle), systemImage: "xmark.circle.fill")
        }
        .labelStyle(.iconOnly)
        .buttonStyle(.borderless)
        .foregroundStyle(.secondary)
      }
    }
    .font(LorvexDesign.Typography.secondaryText)
    .padding(.horizontal, LorvexDesign.Spacing.m)
    .padding(.vertical, LorvexDesign.Spacing.s)
    .background(.quaternary, in: Capsule())
    .overlay {
      Capsule().strokeBorder(Color.accentColor.opacity(searchFocused ? 0.8 : 0), lineWidth: 2)
        .allowsHitTesting(false)
    }
    .padding(.horizontal, WorkspaceTaskColumns.edge)
    .padding(.top, belowGrid ? 0 : LorvexDesign.Spacing.s)
  }

  private func list(_ tasks: [LorvexTask]) -> some View {
    LorvexScrollView {
      LazyVStack(alignment: .leading, spacing: 0) {
        Text(CalendarPlanRailCopy.hint)
          .font(LorvexDesign.Typography.tertiaryText)
          .foregroundStyle(.secondary)
          .fixedSize(horizontal: false, vertical: true)
          .padding(.horizontal, WorkspaceTaskColumns.edge - Self.rowInset)
          .padding(.vertical, LorvexDesign.Spacing.s)
        let order = tasks.map(\.id)
        ForEach(tasks) { task in
          row(task)
            .lorvexArrowKeyFocus(id: task.id, order: order, focus: $focusedTaskID)
        }
        if store.calendarUnplannedTotal > tasks.count {
          WorkspaceTaskLoadMoreButton(isLoading: store.calendarStorage.unplanned.isLoading) {
            Task { await store.loadMoreCalendarUnplannedTasks() }
          }
          .accessibilityIdentifier("calendar.planRail.more")
        }
      }
      .padding(.horizontal, Self.rowInset)
      .padding(.vertical, LorvexDesign.Spacing.xs)
    }
  }

  func row(_ task: LorvexTask) -> some View {
    TaskRowItem(
      store: store, task: task, isBlocked: store.isBlocked(task), listPlacement: .inline,
      searchQuery: store.calendarStorage.unplanned.phrase
    )
    .frame(maxWidth: .infinity, alignment: .leading)
    .contentShape(Rectangle())
    .onTapGesture { store.toggleTaskInspector(task.id) { openTask(task) } }
    .lorvexKeyboardActivation { openTask(task) }
    .accessibilityAction(.default) { openTask(task) }
    .contextMenu { WorkspaceTaskContextMenu(store: store, task: task, planPage: planPage) }
  }

  private var emptyState: some View {
    VStack(spacing: LorvexDesign.Spacing.s) {
      Image(systemName: phrase.isEmpty ? "checkmark.circle" : "magnifyingglass")
        .font(.title2)
        .foregroundStyle(.tertiary)
        .accessibilityHidden(true)
      Text(
        phrase.isEmpty
          ? CalendarPlanRailCopy.empty
          : String(
            localized: "tasks.empty.no_matching_title",
            defaultValue: "No Matching Tasks", table: "Localizable", bundle: LorvexL10n.bundle)
      )
      .font(LorvexDesign.Typography.secondaryText)
      .foregroundStyle(.secondary)
      .multilineTextAlignment(.center)
    }
    .padding(LorvexDesign.Spacing.l)
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .accessibilityIdentifier("calendar.planRail.empty")
  }
}

/// The rail's own text. The title also names the toolbar button that shows and
/// hides it.
enum CalendarPlanRailCopy {
  static var title: String {
    String(
      localized: "calendar.plan_rail.title", defaultValue: "Unplanned Tasks",
      table: "Localizable", bundle: LorvexL10n.bundle)
  }

  static var hint: String {
    String(
      localized: "calendar.plan_rail.hint",
      defaultValue: "Drag a task onto a day or a time to plan it.",
      table: "Localizable", bundle: LorvexL10n.bundle)
  }

  static var empty: String {
    String(
      localized: "calendar.plan_rail.empty", defaultValue: "All tasks are planned.",
      table: "Localizable", bundle: LorvexL10n.bundle)
  }
}
