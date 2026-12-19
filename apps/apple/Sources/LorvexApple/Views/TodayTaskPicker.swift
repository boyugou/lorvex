import LorvexCore
import SwiftUI

/// One window's choices, scoped to one search. A refresh can remove rows
/// while the user is still reading, before they press Plan for Today.
struct TodayTaskChoices {
  var search = "" {
    didSet {
      if phrase != oldValue.trimmingCharacters(in: .whitespacesAndNewlines) {
        selectedIDs.removeAll()
        tasks = []
        limit = Self.pageSize
        more = false
      }
    }
  }
  var phrase: String { search.trimmingCharacters(in: .whitespacesAndNewlines) }
  private static let pageSize = 40
  private(set) var limit = pageSize
  private(set) var tasks: [LorvexTask] = []
  private(set) var more = false
  var selectedIDs = Set<String>()
  var selected: [LorvexTask] { tasks.filter { selectedIDs.contains($0.id) } }

  mutating func showMore() { limit += Self.pageSize }

  mutating func replace(_ tasks: [LorvexTask], more: Bool) {
    self.tasks = tasks
    selectedIDs.formIntersection(tasks.map(\.id))
    self.more = more
  }

  static func summary(_ selected: [LorvexTask]) -> String {
    let count = String(
      localized: "today.selection.count", defaultValue: "\(selected.count) selected",
      table: "Localizable", bundle: LorvexL10n.bundle)
    let estimates = selected.compactMap(\.estimatedMinutes)
    guard !selected.isEmpty, estimates.count == selected.count else { return count }
    return count + " · " + LorvexDurationFormat.hoursAndMinutes(estimates.reduce(0, +))
  }
}

/// Stays in the task column so the person can see their appointments.
struct TodayTaskPicker: View {
  let store: AppStore
  let close: @MainActor () -> Void
  @Environment(\.undoManager) private var undoManager
  @State private var choices = TodayTaskChoices()
  @State private var blocked = Set<String>()
  @State private var loading = true
  @State private var failed = false
  @State private var saving = false
  @State private var attempt = 0
  // Preserve the search field's position through no matches, a refresh or paging.
  @State private var resultsHeight: CGFloat?
  @FocusState private var searching: Bool

  private struct Read: Equatable {
    let text: String
    let limit: Int
    let revision: UInt64
    let attempt: Int
  }

  private var read: Read {
    Read(text: choices.phrase, limit: choices.limit, revision: store.taskDataGeneration, attempt: attempt)
  }

  var body: some View {
    VStack(spacing: LorvexDesign.Spacing.s) {
      header
      results
        .frame(maxWidth: .infinity)
        .frame(height: resultsHeight ?? 138)
      Divider()
      actions
    }
    .padding(LorvexDesign.Spacing.m)
    .background(LorvexDesign.Palette.card, in: RoundedRectangle(cornerRadius: LorvexDesign.Radius.card))
    .disabled(saving)
    .onAppear { searching = true }
    .task(id: read) { await load(read) }
    .accessibilityElement(children: .contain)
    .accessibilityIdentifier("today.plan.choices")
  }

  private var header: some View {
    HStack(spacing: LorvexDesign.Spacing.m) {
      Label(CalendarPlanRailCopy.title, systemImage: "tray.full")
        .font(LorvexDesign.Typography.primaryEmphasis)
        .accessibilityAddTraits(.isHeader)
      Spacer(minLength: 0)
      HStack(spacing: LorvexDesign.Spacing.xs) {
        Image(systemName: "magnifyingglass").foregroundStyle(.secondary).accessibilityHidden(true)
        TextField(
          String(
            localized: "task_detail.dependencies.search_placeholder", defaultValue: "Search tasks",
            table: "Localizable", bundle: LorvexL10n.bundle), text: $choices.search
        )
        .textFieldStyle(.plain)
        .focused($searching)
        .accessibilityIdentifier("today.plan.search")
        if !choices.search.isEmpty {
          Button {
            choices.search = ""
            searching = true
          } label: {
            Label(
              String(
                localized: "common.clear_search", defaultValue: "Clear Search",
                table: "Localizable", bundle: LorvexL10n.bundle), systemImage: "xmark.circle.fill")
          }
          .labelStyle(.iconOnly)
          .buttonStyle(.borderless)
        }
      }
      .font(LorvexDesign.Typography.secondaryText)
      .padding(.horizontal, LorvexDesign.Spacing.s)
      .padding(.vertical, LorvexDesign.Spacing.xs)
      .background(LorvexDesign.Palette.insetFill, in: Capsule())
      .frame(maxWidth: 220)
    }
  }

  @ViewBuilder private var results: some View {
    if failed {
      Button(
        String(
          localized: "common.try_again", defaultValue: "Try Again",
          table: "Localizable", bundle: LorvexL10n.bundle)
      ) { attempt += 1 }
    } else if choices.tasks.isEmpty {
      if loading {
        ProgressView().controlSize(.small)
      } else {
        Text(
          String(
            localized: "tasks.empty.no_matching_title", defaultValue: "No Matching Tasks",
            table: "Localizable", bundle: LorvexL10n.bundle)
        )
        .foregroundStyle(.secondary)
      }
    } else {
      let lists = store.taskListNamesByID
      LorvexScrollView {
        LazyVStack(spacing: 0) {
          ForEach(choices.tasks) { task in
            row(task, list: task.listID.flatMap { lists[$0] })
          }
          if choices.more {
            WorkspaceTaskLoadMoreButton(isLoading: loading) { choices.showMore() }
          }
        }
      }
      .id(choices.phrase)
    }
  }

  private func row(_ task: LorvexTask, list: String?) -> some View {
    let checked = choices.selectedIDs.contains(task.id)
    let deadline = task.dueDate.map {
      LorvexTaskRowPlan.dueLabel(
        LorvexDayPhrase.phrase(for: $0, logicalDay: store.logicalTodayDateString, position: .inline))
    }
    let handoff = LorvexTaskDelegationMarker(task: task).map(TaskDisplayText.delegation)
    let detail = [list, deadline, blocked.contains(task.id) ? TaskDisplayText.blocked : nil, handoff]
      .compactMap { $0 }.joined(separator: " · ")
    return Toggle(
      isOn: Binding(
        get: { choices.selectedIDs.contains(task.id) },
        set: { selected in
          if selected { choices.selectedIDs.insert(task.id) } else { choices.selectedIDs.remove(task.id) }
        })
    ) {
      HStack {
        VStack(alignment: .leading, spacing: LorvexDesign.Spacing.xxs) {
          Text(userContent: task.title).font(LorvexDesign.Typography.primaryText).lineLimit(2)
          if !detail.isEmpty {
            Text(userContent: detail).font(LorvexDesign.Typography.secondaryText).foregroundStyle(.secondary).lineLimit(
              1)
          }
        }
        Spacer(minLength: 0)
        if let estimate = task.estimatedMinutes {
          Text(LorvexDurationFormat.hoursAndMinutes(estimate))
            .font(LorvexDesign.Typography.secondaryText).monospacedDigit().foregroundStyle(.secondary)
        }
      }
      .contentShape(Rectangle())
    }
    .toggleStyle(.checkbox)
    .padding(.horizontal, LorvexDesign.Spacing.s)
    .frame(minHeight: 46)
    .background(
      LorvexDesign.Palette.accent.opacity(checked ? 0.09 : 0), in: RoundedRectangle(cornerRadius: LorvexDesign.Radius.s)
    )
    .accessibilityIdentifier("today.plan.row.\(task.id)")
  }

  private var actions: some View {
    let selection = choices.selected
    let day = store.logicalTodayDateString
    return HStack(spacing: LorvexDesign.Spacing.m) {
      if !selection.isEmpty {
        Text(TodayTaskChoices.summary(selection))
          .font(LorvexDesign.Typography.secondaryText.weight(.medium))
          .monospacedDigit()
      }
      Spacer(minLength: 0)
      Button(
        String(
          localized: "common.cancel", defaultValue: "Cancel", table: "Localizable",
          bundle: LorvexL10n.bundle), action: close
      )
      .buttonStyle(.plain)
      .keyboardShortcut(.cancelAction)
      Button(
        String(
          localized: "today.plan_for_today", defaultValue: "Plan for Today",
          table: "Localizable", bundle: LorvexL10n.bundle)
      ) {
        guard !saving else { return }
        saving = true
        Task {
          await store.addToToday(selection, on: day, undoManager: undoManager, onCommitted: close)
          saving = false
        }
      }
      .buttonStyle(LorvexWorkButtonStyle())
      .disabled(selection.isEmpty || loading || failed)
      .accessibilityIdentifier("today.plan.commit")
    }
  }

  private func load(_ key: Read) async {
    loading = true
    failed = false
    do {
      // The service caps a page at 500. Follow its cursor for larger requests.
      var rows = [LorvexTask]()
      var seen = Set<String>()
      var offset = 0
      var more = false
      repeat {
        let page = try await store.core.listTasks(
          query: .todayAdditions(
            text: key.text, offset: offset, limit: key.limit - rows.count))
        guard !Task.isCancelled, key == read else { return }
        rows += page.tasks.filter { seen.insert($0.id).inserted }
        more = page.nextOffset != nil
        guard let next = page.nextOffset, next > offset else { break }
        offset = next
      } while rows.count < key.limit
      let blockedIDs = await store.blockedTaskIDs(in: rows)
      guard !Task.isCancelled, key == read else { return }
      if resultsHeight == nil && key.text.isEmpty {
        resultsHeight = min(184, max(64, CGFloat(rows.count) * 46))
      }
      choices.replace(rows, more: more)
      blocked = blockedIDs
      #if DEBUG
        if LorvexUIPreview.isActive && CommandLine.arguments.contains("-uiPreviewTodayChoices") {
          choices.selectedIDs = Set(rows.prefix(2).map(\.id))
        }
      #endif
    } catch {
      guard !Task.isCancelled, key == read else { return }
      failed = true
    }
    loading = false
  }
}
