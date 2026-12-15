import LorvexCore
import SwiftUI

extension MobileStore {
  func unplannedTodayCandidates(text: String = "", offset: Int = 0, limit: Int = 40) async throws -> TaskPageResult {
    try await core.listTasks(query: TaskListQueryRequest(
      status: LorvexTask.Status.actionableFilter, text: text, availability: "visible",
      plannedPresence: "absent", limit: limit, offset: offset))
  }

  func addExistingTaskToToday(_ task: LorvexTask, on day: String) async -> Bool {
    guard day == logicalTodayString else { return false }
    var changed = false
    _ = await mutateTaskReturningToday(id: task.id) {
      if let change = try await core.planUnscheduledTask(id: task.id, on: day) {
        changed = true
        offerUndo("\(task.title) · \(MobileTab.today.title)") { [weak self] in
          guard let self else { return }
          _ = await self.mutateTaskReturningToday(id: task.id) {
            try await self.core.restoreReviewTasks([change], undo: true)
            return await self.todayAfterCommittedMutation(source: "ios.today.plan.undo.reconcile")
          }
        }
      }
      return await todayAfterCommittedMutation(source: "ios.today.plan.reconcile")
    }
    return changed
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
        let title = String(localized: "today.new_task", defaultValue: "New Task for Today",
          table: "Localizable", bundle: MobileL10n.bundle)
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
          Text(String(localized: "today.choose_existing", defaultValue: "Choose Existing Task",
            table: "Localizable", bundle: MobileL10n.bundle))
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
  @State private var text = ""
  @State private var tasks: [LorvexTask] = []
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
          Button {
            guard !saving else { return }
            saving = true
            Task {
              if await store.addExistingTaskToToday(task, on: day) {
                dismiss()
              } else {
                saving = false
              }
            }
          } label: {
            VStack(alignment: .leading, spacing: LorvexDesign.Spacing.xs) {
              Text(verbatim: task.title).foregroundStyle(.primary)
              if let detail = details(task) {
                Text(verbatim: detail).font(.subheadline).foregroundStyle(.secondary)
              }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
          }
          .disabled(saving)
          .accessibilityIdentifier("today.chooseTask.row.\(task.id)")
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
      .searchable(text: $text)
      .mobileSheetTitle(String(localized: "today.plan_for_today", defaultValue: "Plan for Today",
        table: "Localizable", bundle: MobileL10n.bundle))
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button(MobileTodayCalmCopy.cancel) { dismiss() }
        }
      }
      .task(id: Search(text: text, revision: store.taskWorkspaceRevision, saving: saving)) {
        guard !saving else { return }
        await load(offset: 0)
      }
      .onChange(of: store.logicalTodayString) { dismiss() }
    }
    .mobileCompactEditorSheetPresentation()
  }

  private func details(_ task: LorvexTask) -> String? {
    let list = store.lists?.lists.first { $0.id == task.listID }?.displayName
      ?? (task.listID == LorvexListNaming.inboxID ? LorvexListNaming.localizedInboxName : nil)
    guard let due = task.dueDate else { return list }
    let deadline = LorvexTaskRowPlan.dueLabel(LorvexDayPhrase.phrase(for: due, logicalDay: day, position: .inline))
    return [list, deadline].compactMap { $0 }.joined(separator: " · ")
  }

  private func load(offset: Int) async {
    let query = text
    let revision = store.taskWorkspaceRevision
    if offset == 0 {
      tasks = []
      nextOffset = nil
    } else if loading || offset != nextOffset { return }
    loading = true
    do {
      let page = try await store.unplannedTodayCandidates(text: query, offset: offset)
      guard !Task.isCancelled, query == text, revision == store.taskWorkspaceRevision else { return }
      let existing = Set(tasks.map(\.id))
      tasks.append(contentsOf: page.tasks.filter { !existing.contains($0.id) })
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
