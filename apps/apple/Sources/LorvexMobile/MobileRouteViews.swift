import LorvexCore
import SwiftUI
#if os(iOS)
  import UIKit
#endif

struct MobileStoreRouteView: View {
  let route: MobileRoute
  @Bindable var store: MobileStore
  /// Only the Tasks stack can return a scoped search to its own home.
  var broadenSearch: (@MainActor (String) -> Void)? = nil
  @State private var taskFailure: (id: LorvexTask.ID, missing: Bool)?
  @State private var retryCount = 0
  @State private var failedRouteHabitIDs: Set<LorvexHabit.ID> = []
  @State private var editingHabit: LorvexHabit?
  @State private var editingMemoryEntry: MemoryEntry?
  @Environment(\.dismiss) private var dismiss
  @Environment(\.scenePhase) private var scenePhase

  private struct TaskReadKey: Equatable {
    let taskID: LorvexTask.ID
    let revision: UInt64
    let isActive: Bool
    let retry: Int
  }

  var body: some View {
    routeContent
      .mobileReadableWidth()
      .belowNavigationBar()
  }

  @ViewBuilder
  private var routeContent: some View {
    Group {
      switch route {
      case .capturedTasks(let receipt):
        MobileCapturedTasksView(receipt: receipt, store: store)
      case .task(let id):
        Group {
          if let task = store.resolveTask(id) {
            MobileStoreTaskDetailView(
              store: store,
              task: task,
              isMutating: store.taskIsMutating(task.id),
              saveEditDraft: { draft in await store.saveTaskEditDraft(draft) },
              actions: store.rowActions(for: task.id),
              reopen: { await store.reopenTask(task.id) },
              markSomeday: { await store.markTaskSomeday(task.id) },
              toggleChecklistItem: { item in await store.toggleChecklistItem(item) },
              addChecklistItem: { text in
                await store.addChecklistItem(taskID: task.id, text: text)
              },
              removeChecklistItem: { item in await store.removeChecklistItem(item) },
              addReminder: { date in try await store.addReminder(taskID: task.id, date: date) },
              removeReminder: { reminder in
                await store.removeReminder(taskID: task.id, reminder: reminder)
              },
              cancel: { await store.cancelTask(task.id) },
              cancelRecurring: { scope in
                await store.cancelRecurringTask(id: task.id, scope: scope)
              },
              tagSuggestions: store.knownTagSuggestions,
              searchDependencyCandidates: { query, excluded in
                await store.dependencyCandidates(
                  for: task.id, matching: query, excluding: excluded)
              },
              resolveDependencyTasks: { ids in await store.dependencyTasks(for: ids) }
            )
            // Words being written belong to this task, also where a split
            // shows another one in the same place.
            .id(task.id)
            .onAppear {
              store.selectTask(task.id)
            }
          } else if let taskFailure, taskFailure.id == id {
            taskRecovery(id, missing: taskFailure.missing)
          } else {
            List {
              MobileDetailSkeleton()
            }
          }
        }
        // The task belongs to the whole route state machine, including the
        // not-found branch. A transient read failure or later peer recreation
        // therefore retries when the canonical task revision advances instead
        // of leaving this route permanently stuck on its error placeholder.
        .task(
          id: TaskReadKey(
            taskID: id, revision: store.taskWorkspaceRevision, isActive: scenePhase == .active, retry: retryCount)
        ) {
          // Incoming links can push the route before the scene resumes its
          // database. Becoming active retries from any visible route state.
          guard scenePhase == .active, !DatabaseSuspension.isSuspended else { return }
          await loadRouteTask(id)
        }
      case .habit(let id):
        Group {
          if let habit = store.habits?.habits.first(where: { $0.id == id }) {
            MobileHabitDetailPanel(
              habit: habit,
              detail: store.habitDetail(for: id),
              isMutating: store.isMutatingHabit || store.isDeletingHabit
                || store.isMutatingHabitReminder,
              editHabit: {
                store.prepareHabitDraft(for: habit)
                editingHabit = habit
              },
              // Archive and Delete pop the page before the habit leaves the
              // list, so it slides away intact and the row then disappears from
              // the list beneath it. A failure surfaces as the store's error.
              deleteHabit: {
                dismiss()
                return await store.deleteHabit(habit)
              },
              archiveHabit: {
                dismiss()
                return await store.setHabitArchived(habit, archived: true)
              },
              today: store.logicalTodayString,
              changeDay: { day, change in await store.changeHabitDay(day, by: change) },
              addReminder: { time in await store.addHabitReminder(habitID: habit.id, time: time) },
              setReminderTime: { policy, time in
                await store.setHabitReminderTime(policy: policy, to: time)
              },
              toggleReminder: { policy in await store.toggleHabitReminderEnabled(policy: policy) },
              removeReminder: { policy in
                await store.removeHabitReminder(habitID: habit.id, policyID: policy.id)
              }
            )
            .onAppear {
              store.selectHabit(id)
              #if DEBUG
                // Screenshot hook: open the editor as the Edit button does.
                if MobileStore.debugOpenHabitEditor, editingHabit == nil {
                  store.prepareHabitDraft(for: habit)
                  editingHabit = habit
                }
              #endif
            }
            .task(id: "\(id)|\(store.habitDetailRevision)") {
              await store.loadHabitDetail(id: id)
            }
          } else if failedRouteHabitIDs.contains(id) {
            // Shown only after an authoritative reload confirmed the habit is
            // absent — never as a first guess against a not-yet-loaded list.
            MobileEmptyState(
              icon: "questionmark.circle",
              title: String(
                localized: "route.habit_not_found", defaultValue: "Habit Not Found",
                table: "Localizable", bundle: MobileL10n.bundle)
            )
            .detailPlaceholder()
            .navigationTitle(Self.habitTitle)
          } else {
            // The list hasn't loaded yet, or a reload is confirming the target:
            // show a skeleton rather than a false "Habit Not Found". A peer/MCP
            // addition resolves here too, since the branch reads the observed list.
            List {
              MobileDetailSkeleton()
            }
            .navigationTitle(Self.habitTitle)
          }
        }
        // Re-key on the observed presence of this habit, not just its id: if the
        // habit disappears out-of-band (a peer/MCP deletion refreshes the list
        // without it) while its detail is open, this re-runs the reconcile so the
        // route reaches "Habit Not Found" instead of a perpetual skeleton.
        .task(id: "\(id)|\(store.habits?.habits.contains(where: { $0.id == id }) == true)") {
          await loadRouteHabit(id)
        }
        .toolbarTitleDisplayMode(.inline)
      case .workspace(let destination):
        MobileDestinationView(destination: destination, store: store)
      case .tasksScope(let scope):
        if let listID = scope.listID, let lists = store.lists,
          !lists.lists.contains(where: { $0.id == listID })
        {
          // The loaded catalog has no such list: it was deleted elsewhere, or a
          // stale link named it. Say so rather than show an empty task list.
          MobileEmptyState(
            icon: "questionmark.circle",
            title: String(
              localized: "route.list_not_found", defaultValue: "List Not Found",
              table: "Localizable", bundle: MobileL10n.bundle)
          )
          .detailPlaceholder()
        } else {
          MobileStoreTasksView(
            store: store, scope: scope, scopeTitle: scope.displayTitle(store: store), broadenSearch: broadenSearch)
        }
      case .memoryEntry(let id):
        MobileStoreMemoryDetailDestination(
          store: store, initialEntryID: id, edit: { editingMemoryEntry = $0 })
      }
    }
    .sheet(item: $editingMemoryEntry) { entry in
      MobileStoreMemoryEditorSheet(store: store, entry: entry)
    }
    .sheet(item: $editingHabit) { habit in
      MobileStoreEditHabitSheet(
        habit: habit,
        store: store,
        isPresented: Binding(
          get: { editingHabit != nil },
          set: { if !$0 { editingHabit = nil } }
        )
      )
    }
  }

  private func loadRouteTask(_ id: LorvexTask.ID) async {
    let result = await store.readRoutedTask(id)
    guard !Task.isCancelled, !DatabaseSuspension.isSuspended else { return }
    switch result {
    case .loaded: taskFailure = nil
    case .interrupted: break
    case .failed: taskFailure = (id, false)
    case .missing: taskFailure = (id, true)
    }
  }

  private func taskRecovery(_ id: LorvexTask.ID, missing: Bool) -> some View {
    let title =
      missing
      ? String(
        localized: "route.task_not_found", defaultValue: "Task Not Found",
        table: "Localizable", bundle: MobileL10n.bundle)
      : String(
        localized: "route.task_load_failed", defaultValue: "Couldn’t Load Task",
        table: "Localizable", bundle: MobileL10n.bundle)
    return ScrollView {
      VStack(spacing: LorvexDesign.Spacing.l) {
        if missing {
          LorvexSearchIllustration()
        } else {
          MobileIconTile(symbol: "exclamationmark.triangle", tint: LorvexDesign.Palette.warning, size: 48)
        }
        Text(title, serifVoice: .panelSentence)
          .accessibilityAddTraits(.isHeader)
        if missing {
          MissingTaskSearch { words in
            store.searchInsteadOfMissingTask(id, for: words)
          }
          .id(id)
        } else {
          Button {
            taskFailure = nil
            retryCount += 1
          } label: {
            Label(
              String(
                localized: "common.try_again", defaultValue: "Try Again",
                table: "Localizable", bundle: MobileL10n.bundle), systemImage: "arrow.clockwise"
            )
            .fixedSize(horizontal: false, vertical: true)
          }
          .buttonStyle(LorvexWorkButtonStyle())
          .accessibilityIdentifier("mobileRoute.retryTask")
        }
      }
      .multilineTextAlignment(.center)
      .padding(LorvexDesign.Spacing.l)
      .frame(maxWidth: .infinity)
    }
    .defaultScrollAnchor(.center, for: .alignment)
  }

  /// The bar's title until the habit is there to give its name.
  private static var habitTitle: String {
    String(localized: "detail.habit", defaultValue: "Habit", table: "Localizable", bundle: MobileL10n.bundle)
  }

  private func loadRouteHabit(_ id: LorvexHabit.ID) async {
    if store.habits?.habits.contains(where: { $0.id == id }) == true {
      failedRouteHabitIDs.remove(id)
      return
    }
    let reloaded = await store.reloadHabitsForRoute()
    if store.habits?.habits.contains(where: { $0.id == id }) == true {
      failedRouteHabitIDs.remove(id)
    } else if reloaded {
      // The authoritative list loaded and this id isn't in it — genuinely gone.
      // A transient read failure (`reloaded == false`) instead keeps the
      // skeleton; the next refresh repopulates `habits` and re-resolves here.
      failedRouteHabitIDs.insert(id)
    }
  }
}

private struct MissingTaskSearch: View {
  let search: (String) -> Void
  @State private var text = ""

  var body: some View {
    let prompt = String(
      localized: "tasks.search.prompt", defaultValue: "Search tasks",
      table: "Localizable", bundle: MobileL10n.bundle)
    let query = text.trimmingCharacters(in: .whitespacesAndNewlines)
    HStack(spacing: LorvexDesign.Spacing.s) {
      Image(systemName: "magnifyingglass").foregroundStyle(.secondary).accessibilityHidden(true)
      TextField(prompt, text: $text)
        .textFieldStyle(.plain)
        .multilineTextAlignment(.leading)
        .autocorrectionDisabled()
        #if os(iOS)
          .textInputAutocapitalization(.never)
        #endif
        .submitLabel(.search)
        .onSubmit { if !query.isEmpty { search(query) } }
        .accessibilityAddTraits(.isSearchField)
        .accessibilityIdentifier("mobileRoute.searchTasks")
        .frame(minHeight: 44)
      Button {
        search(query)
      } label: {
        Image(systemName: "arrow.forward.circle.fill")
          .font(.title2)
          .frame(width: 44, height: 44)
          .contentShape(Rectangle())
      }
      .buttonStyle(.borderless)
      .accessibilityLabel(prompt)
      .accessibilityIdentifier("mobileRoute.submitSearch")
      .disabled(query.isEmpty)
    }
    .padding(.leading, LorvexDesign.Spacing.m)
    .padding(.trailing, LorvexDesign.Spacing.xs)
    .frame(maxWidth: 360)
    .background(.quaternary, in: Capsule())
  }
}
