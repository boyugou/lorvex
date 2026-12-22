import LorvexCore
import SwiftUI

extension MobileStore {
  func owningListName(for task: LorvexTask) -> String? {
    lists?.lists.first { $0.id == task.listID }?.displayName
      ?? (task.listID == LorvexListNaming.inboxID ? LorvexListNaming.localizedInboxName : nil)
  }

  func planningDetail(_ task: LorvexTask, blocked: Set<String>, day: String) -> String? {
    let list = owningListName(for: task)
    let deadline = task.dueDate.map {
      LorvexTaskRowPlan.dueLabel(LorvexDayPhrase.phrase(for: $0, logicalDay: day, position: .inline))
    }
    let duration = task.estimatedMinutes.map { LorvexDurationFormat.hoursAndMinutes($0) }
    let gate = blocked.contains(task.id) ? MobileTaskDisplayText.blocked : nil
    let reply = LorvexTaskDelegationMarker(task: task).map(MobileTaskDisplayText.delegation)
    let parts = [list, deadline, duration, gate, reply].compactMap { $0 }
    return parts.isEmpty ? nil : parts.joined(separator: " · ")
  }

  func unplannedTodayCandidates(text: String = "", offset: Int = 0, limit: Int = 40) async throws -> TaskPageResult {
    try await core.listTasks(query: .todayAdditions(text: text, offset: offset, limit: limit))
  }

  /// The first candidates, extended to at least `count` when a reload replaces
  /// that many, so the rows a person has loaded and ticked stay in the picker.
  func unplannedTodayCandidates(text: String, covering count: Int) async throws -> TaskPageResult {
    let largestRead = 500
    var page = try await unplannedTodayCandidates(text: text, limit: min(largestRead, max(40, count)))
    while page.tasks.count < count, let offset = page.nextOffset {
      let next = try await unplannedTodayCandidates(
        text: text, offset: offset, limit: min(largestRead, max(40, count - page.tasks.count)))
      // Tasks can be planned between two reads.
      if next.tasks.isEmpty { break }
      let known = Set(page.tasks.map(\.id))
      page.tasks += next.tasks.filter { !known.contains($0.id) }
      page.nextOffset = next.nextOffset
    }
    return page
  }

  func addExistingTasksToToday(_ tasks: [LorvexTask], on day: String) async -> Bool {
    guard day == logicalTodayString, !tasks.isEmpty else { return false }
    let ids = stableUniqueTaskIDs(tasks.map(\.id))
    var changed = false
    _ = await mutateTaskReturningToday(affectedIDs: ids) {
      let changes = try await core.planUnscheduledTasks(ids: ids, on: day)
      let moved = Set(changes.map(\.id))
      if !changes.isEmpty {
        changed = true
        let name = changes.count == 1 ? tasks.first(where: { moved.contains($0.id) })?.title : nil
        let message =
          name.map { "\($0) · \(MobileTab.today.title)" }
          ?? MobileUndoCopy.moved(count: changes.count, listName: MobileTab.today.title)
        offerUndo(message) { [weak self] in
          guard let self else { return }
          _ = await self.mutateTaskReturningToday(affectedIDs: changes.map(\.id)) {
            try await self.core.restoreReviewTasks(changes, undo: true)
            return await self.todayAfterCommittedMutation(source: "ios.today.plan.undo.reconcile")
          }
        }
      }
      if let notice = ReviewTaskChange.unmovedNotice(titles: tasks.filter { !moved.contains($0.id) }.map(\.title)) {
        errorMessage = notice
      }
      return await todayAfterCommittedMutation(source: "ios.today.plan.reconcile")
    }
    return changed
  }
}

/// Keep the same two day-specific actions available after the first task.
/// Global Capture remains undated.
struct MobileTodayPlanMenu: View {
  let store: MobileStore
  let openPicker: () -> Void
  @State private var hasCandidates = false

  static var newTask: String {
    String(
      localized: "today.new_task", defaultValue: "New Task for Today", table: "Localizable", bundle: MobileL10n.bundle)
  }

  static var choose: String {
    String(
      localized: "today.choose_existing", defaultValue: "Choose Existing Task", table: "Localizable",
      bundle: MobileL10n.bundle)
  }

  static func count(_ count: Int) -> String {
    String(
      localized: "tasks.batch.title.count", defaultValue: "\(count) selected", table: "Localizable",
      bundle: MobileL10n.bundle)
  }

  var body: some View {
    Menu {
      Button(Self.newTask, systemImage: "plus", action: store.openCaptureForToday)
        .disabled(!store.canStartScopedCapture)
      Button(Self.choose, systemImage: "checklist", action: openPicker)
        .disabled(!hasCandidates)
    } label: {
      Text(String(localized: "today.plan", defaultValue: "Plan", table: "Localizable", bundle: MobileL10n.bundle))
    }
    .accessibilityIdentifier("today.plan.menu")
    .task(id: store.taskWorkspaceRevision) {
      if let page = try? await store.unplannedTodayCandidates(limit: 1), !Task.isCancelled {
        hasCandidates = !page.tasks.isEmpty
      }
    }
  }
}

/// The existing-task lookup can finish after the first frame. Keep
/// the new-task target still by inserting the second action below it.
struct MobileTodayPlanActions: View {
  let store: MobileStore
  let openPicker: () -> Void
  @Environment(\.dynamicTypeSize) private var typeSize
  @State private var hasCandidates = false

  var body: some View {
    VStack(spacing: LorvexDesign.Spacing.xs) {
      Button(action: store.openCaptureForToday) {
        let title = MobileTodayPlanMenu.newTask
        if typeSize.isAccessibilitySize {
          Text(verbatim: title)
        } else {
          Label(title, systemImage: "plus")
        }
      }
      .buttonStyle(LorvexWorkButtonStyle())
      .disabled(!store.canStartScopedCapture)
      .accessibilityIdentifier("today.newTask")

      if hasCandidates {
        Button(action: openPicker) {
          Text(MobileTodayPlanMenu.choose)
            .font(.subheadline.weight(.medium))
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .accessibilityIdentifier("today.chooseTask")
      }
    }
    .multilineTextAlignment(.center)
    .fixedSize(horizontal: false, vertical: true)
    .frame(maxWidth: .infinity)
    .padding(.top, LorvexDesign.Spacing.s)
    .task(id: store.taskWorkspaceRevision) {
      if let page = try? await store.unplannedTodayCandidates(limit: 1), !Task.isCancelled {
        hasCandidates = !page.tasks.isEmpty
      }
    }
  }
}

struct MobileTodayTaskPicker: View {
  let store: MobileStore
  let day: String
  @Environment(\.dismiss) private var dismiss
  @State private var batch = MobileCatalogSelection<LorvexTask.ID>()
  @State private var selecting = false
  private var text: String { batch.text }
  private var selected: [LorvexTask] { batch.selected(in: tasks) }
  @State private var tasks: [LorvexTask] = []
  /// The search `tasks` was read for.
  @State private var loadedText: String?
  @State private var blocked = Set<LorvexTask.ID>()
  @State private var nextOffset: Int?
  @State private var loading = true
  /// True while a chosen task is being added, and for good once it was: the
  /// picker then keeps its rows as they are while it slides away, rather than
  /// reloading them for the change the add made.
  @State private var saving = false

  /// What the results load for. `saving` is part of it so a failed add,
  /// which turns it off, loads whatever changed while it ran.
  private struct Search: Equatable {
    let text: String
    let revision: UInt64
    let saving: Bool
  }

  var body: some View {
    NavigationStack {
      List {
        ForEach(tasks) { task in
          pickerRow(task)
        }
        if let nextOffset {
          Button(MobileTodayCalmCopy.briefingMore) { Task { await load(offset: nextOffset) } }
            .disabled(loading)
        }
      }
      .overlay {
        if tasks.isEmpty {
          if loading { ProgressView() } else { MobileEmptyState.search(text: text) }
        }
      }
      .safeAreaInset(edge: .bottom) {
        if selecting, !selected.isEmpty { addSelection(selected) }
      }
      .searchable(
        text: $batch.text,
        prompt: String(
          localized: "tasks.search.prompt", defaultValue: "Search tasks", table: "Localizable",
          bundle: MobileL10n.bundle)
      )
      .mobileSheetTitle(
        String(
          localized: "today.plan_for_today", defaultValue: "Plan for Today",
          table: "Localizable", bundle: MobileL10n.bundle)
      )
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button(MobileTodayCalmCopy.cancel) { dismiss() }.disabled(saving)
        }
        if selecting || tasks.count > 1 || nextOffset != nil {
          ToolbarItem(placement: .confirmationAction) {
            Button(selectionCommand) {
              if batch.ids.isEmpty { selecting.toggle() }
              batch.ids.removeAll()
            }
            .accessibilityIdentifier("today.chooseTask.select")
            .disabled(saving)
          }
        }
      }
      .task(id: Search(text: text, revision: store.taskWorkspaceRevision, saving: saving)) {
        guard !saving else { return }
        await load(offset: 0)
      }
      .onChange(of: store.logicalTodayString) { dismiss() }
    }
    .mobileCompactEditorSheetPresentation()
    .interactiveDismissDisabled(saving)
  }

  private var selectionCommand: String {
    if !batch.ids.isEmpty {
      return String(localized: "common.clear", defaultValue: "Clear", table: "Localizable", bundle: MobileL10n.bundle)
    }
    return selecting
      ? String(localized: "common.done", defaultValue: "Done", table: "Localizable", bundle: MobileL10n.bundle)
      : String(localized: "tasks.batch.select", defaultValue: "Select", table: "Localizable", bundle: MobileL10n.bundle)
  }

  private func pickerRow(_ task: LorvexTask) -> some View {
    let checked = batch.ids.contains(task.id)
    return Button {
      if selecting {
        batch.toggle(task.id)
      } else {
        save([task])
      }
    } label: {
      HStack(spacing: LorvexDesign.Spacing.m) {
        if selecting {
          Image(systemName: checked ? "checkmark.circle.fill" : "circle")
            .font(.title2)
            .foregroundStyle(checked ? Color.accentColor : Color.secondary)
            .accessibilityHidden(true)
        }
        VStack(alignment: .leading, spacing: LorvexDesign.Spacing.xs) {
          Text(verbatim: task.title).foregroundStyle(.primary)
          if let detail = store.planningDetail(task, blocked: blocked, day: day) {
            Text(verbatim: detail).font(.subheadline).foregroundStyle(.secondary)
          }
        }
        Spacer(minLength: 0)
        if !selecting {
          Image(systemName: "plus")
            .foregroundStyle(Color.accentColor)
            .accessibilityHidden(true)
        }
      }
      .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .disabled(saving)
    .accessibilityAddTraits(checked ? .isSelected : [])
    .accessibilityIdentifier("today.chooseTask.row.\(task.id)")
  }

  private func addSelection(_ chosen: [LorvexTask]) -> some View {
    let estimates = chosen.compactMap(\.estimatedMinutes)
    let count = MobileTodayPlanMenu.count(chosen.count)
    let summary =
      estimates.count == chosen.count
      ? count + " · " + LorvexDurationFormat.hoursAndMinutes(estimates.reduce(0, +)) : count
    return HStack(spacing: LorvexDesign.Spacing.m) {
      Text(verbatim: summary)
        .font(.subheadline.weight(.medium))
        .monospacedDigit()
        .fixedSize(horizontal: false, vertical: true)
      Spacer(minLength: 0)
      Button {
        save(chosen)
      } label: {
        if saving {
          ProgressView()
        } else {
          Text(String(localized: "common.add", defaultValue: "Add", table: "Localizable", bundle: MobileL10n.bundle))
        }
      }
      .buttonStyle(LorvexWorkButtonStyle())
      .accessibilityIdentifier("today.chooseTask.add")
      .disabled(saving || loading)
    }
    .padding(.horizontal)
    .padding(.vertical, LorvexDesign.Spacing.s)
    .background(.bar)
  }

  private func save(_ chosen: [LorvexTask]) {
    guard !saving, !chosen.isEmpty else { return }
    saving = true
    Task {
      if await store.addExistingTasksToToday(chosen, on: day) {
        dismiss()
      } else {
        saving = false
      }
    }
  }

  private func load(offset: Int) async {
    let query = text
    let revision = store.taskWorkspaceRevision
    if offset == 0 {
      if loadedText != query {
        tasks = []
        nextOffset = nil
      }
    } else if loading || offset != nextOffset {
      return
    }
    loading = true
    do {
      let page =
        offset == 0
        ? try await store.unplannedTodayCandidates(text: query, covering: tasks.count)
        : try await store.unplannedTodayCandidates(text: query, offset: offset)
      guard !Task.isCancelled, query == text, revision == store.taskWorkspaceRevision else { return }
      let blockedIDs = await store.blockedTaskIDs(in: page.tasks)
      guard !Task.isCancelled, query == text, revision == store.taskWorkspaceRevision else { return }
      blocked = offset == 0 ? blockedIDs : blocked.union(blockedIDs)
      if offset == 0 {
        tasks = page.tasks
        loadedText = query
        batch.ids.formIntersection(tasks.map(\.id))
      } else {
        let existing = Set(tasks.map(\.id))
        tasks.append(contentsOf: page.tasks.filter { !existing.contains($0.id) })
      }
      nextOffset = page.nextOffset
      loading = false
      if tasks.isEmpty && query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { dismiss() }
    } catch {
      guard !Task.isCancelled, query == text, revision == store.taskWorkspaceRevision else { return }
      loading = false
      await store.presentUserFacingError(error)
    }
  }
}
