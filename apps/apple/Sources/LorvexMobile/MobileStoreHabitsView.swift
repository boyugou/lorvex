import LorvexCore
import SwiftUI

/// Full-screen Habits workspace for iPhone/iPad. Wraps the shared habits section
/// into a standalone navigation destination with full create and edit affordances.
@MainActor
public struct MobileStoreHabitsView: View {
  @Bindable var store: MobileStore
  @Environment(\.horizontalSizeClass) private var horizontalSizeClass
  @State private var isShowingCreateHabit = false
  // Non-private so the row-action builders in MobileStoreHabitsView+RowActions
  // can drive them.
  @State var editingHabit: LorvexHabit?
  @State private var batch = MobileCatalogSelection<LorvexHabit.ID>()
  @State var isBatchSelecting = false
  /// The habit whose row, in the catalog or the archived section, is asking to
  /// confirm its deletion.
  @State var confirmingDeleteHabit: LorvexHabit?

  public init(store: MobileStore) {
    self.store = store
  }

  public var body: some View {
    Group {
      if store.habits != nil, allActiveHabits.isEmpty, store.archivedHabitsAreLoaded,
        store.archivedHabits.isEmpty, !isBatchSelecting, !isFilteringHabits
      {
        MobileCatalogInvitation(
          minutes: store.nowMinutesInProductDay ?? 720,
          title: String(
            localized: "habits.empty.no_active", defaultValue: "No Active Habits",
            table: "Localizable", bundle: MobileL10n.bundle),
          question: String(
            localized: "habits.empty.no_habits_description",
            defaultValue: "What would you like to do regularly?", table: "Localizable", bundle: MobileL10n.bundle),
          buttonTitle: newHabitTitle, identifier: "mobileHabits.first.create"
        ) { isShowingCreateHabit = true }
      } else {
        catalog
      }
    }
    .navigationTitle(batchTitle ?? MobileDestination.habits.title)
    .task {
      if store.habits == nil {
        await store.refresh()
      }
    }
    // A search narrows batch actions but keeps an open detail on iPad.
    .task(id: allActiveHabitIDs) {
      if let selectedHabitID = store.selectedHabitID,
        !allActiveHabits.contains(where: { $0.id == selectedHabitID })
      {
        store.selectHabit(nil)
      }
      // A habit archived or restored on another device moves between the two
      // lists, so the archived one follows the active set.
      await store.loadArchivedHabits()
    }
    .onChange(of: isBatchSelecting ? activeHabits.map(\.id) : []) { _, matches in
      batch.ids.formIntersection(matches)
    }
    .refreshable {
      await store.refresh()
    }
    .sheet(isPresented: $isShowingCreateHabit) {
      MobileStoreCreateHabitSheet(store: store, isPresented: $isShowingCreateHabit)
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
    .safeAreaInset(edge: .bottom) {
      if let batchTitle {
        let selected = batch.selected(in: activeHabits)
        MobileHabitBatchActionBar(
          selected: selected, count: batchTitle,
          canComplete: selected.contains(where: \.offersCompleteToday),
          canReset: selected.contains(where: \.offersResetToday),
          isMutating: store.isMutatingHabit || store.isDeletingHabit,
          complete: { Task { await performBatchComplete() } },
          reset: { Task { await performBatchReset() } },
          delete: { Task { await performBatchDelete() } },
          clear: { batch.ids.removeAll() }
        )
        .transition(.move(edge: .bottom).combined(with: .opacity))
      }
    }
    #if DEBUG
      .onAppear {
        if let query = MobileSearchDebugState.takeInitialQuery(for: .habits) {
          batch.text = query
        }
        if MobileSheetDebugState.take(.newHabit) { isShowingCreateHabit = true }
      }
    #endif
    .accessibilityIdentifier("mobileHabits.root")
  }

  private var newHabitTitle: String {
    String(localized: "habits.new", defaultValue: "New Habit", table: "Localizable", bundle: MobileL10n.bundle)
  }

  private var catalog: some View {
    Group {
      if horizontalSizeClass == .regular {
        regularBody
      } else {
        compactBody
      }
    }
    .toolbar {
      Button {
        toggleBatchSelectionMode()
      } label: {
        // Words, as Mail and Files write them: a glyph here would repeat the
        // Tasks tab's checklist and read as a jump to Tasks.
        Text(
          isBatchSelecting
            ? String(localized: "common.done", defaultValue: "Done", table: "Localizable", bundle: MobileL10n.bundle)
            : String(
              localized: "habits.batch.select", defaultValue: "Select", table: "Localizable", bundle: MobileL10n.bundle)
        )
      }
      .tint(.primary)
      // Done stays available even when the search has no matches.
      .disabled(!isBatchSelecting && (store.habits == nil || activeHabits.isEmpty))
      .lorvexToolbarHoverEffect()
      .accessibilityIdentifier("mobileHabits.batch.toggle")

      // Selection mode offers only its own actions, as on the Memory screen.
      if !isBatchSelecting {
        Button {
          isShowingCreateHabit = true
        } label: {
          Label(newHabitTitle, systemImage: "plus")
        }
        .lorvexToolbarHoverEffect()
        .accessibilityIdentifier("mobileHabits.toolbarCreate")
      }
    }
    .mobileCatalogSearch(
      text: $batch.text,
      prompt: String(
        localized: "habits.search.prompt", defaultValue: "Search habits", table: "Localizable",
        bundle: MobileL10n.bundle)
    )
  }

  @ViewBuilder
  private var compactBody: some View {
    if isBatchSelecting {
      regularList
    } else {
      List {
        if let habits = store.habits?.habits {
          MobileStoreHabitsSection(
            habits: habits,
            isMutating: store.isMutatingHabit || store.isDeletingHabit,
            editHabit: {
              store.prepareHabitDraft(for: $0)
              editingHabit = $0
            },
            deleteHabit: { await store.deleteHabit($0) },
            archiveHabit: { await store.setHabitArchived($0, archived: true) },
            complete: { await store.completeHabit($0) },
            reset: { await store.uncompleteHabit($0) },
            toggleSkip: { await store.toggleHabitSkip($0) },
            move: move,
            searchQuery: batch.text,
            detailRoute: { .habit($0.id) }
          )
          archivedSection
        } else {
          Section {
            MobileSkeletonRows(count: 4, showsTrailingDetail: true)
          }
        }
      }
    }
  }

  private var regularBody: some View {
    MobileAdaptiveListDetail(selection: habitSelection, first: isBatchSelecting ? nil : activeHabits.first?.id) {
      regularList
    } detail: { id in
      // Resolve from the UNFILTERED active set: an active search filters
      // `activeHabits`, and resolving detail from it would blank the open habit's
      // detail pane to the placeholder just because the user typed a non-matching
      // query — matching how Tasks/Lists/Memory keep their detail during search.
      if let habit = allActiveHabits.first(where: { $0.id == id }) {
        detailPanel(for: habit)
      } else {
        placeholder
      }
    } placeholder: {
      placeholder
    }
  }

  private var regularList: some View {
    List(selection: habitSelection) {
      Section {
        if store.habits == nil {
          MobileSkeletonRows(count: 4, showsTrailingDetail: true)
        } else if allActiveHabits.isEmpty {
          MobileEmptyState(
            icon: "repeat",
            title: String(
              localized: "habits.empty.no_active", defaultValue: "No Active Habits", table: "Localizable",
              bundle: MobileL10n.bundle))
        } else if activeHabits.isEmpty {
          MobileEmptyState.search(text: batch.text)
        } else {
          ForEach(activeHabits) { habit in
            habitCatalogRow(habit)
              .lorvexRowHoverEffect()
              .swipeActions(edge: .leading, allowsFullSwipe: false) {
                habitSkipAction(habit)
                habitEditAction(habit)
              }
              .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                habitCompletionAction(habit)
                habitDeleteSwipeAction(habit)
                habitArchiveAction(habit)
                  .mobileNeutralSwipeStyle()
              }
              .contextMenu {
                habitCompletionMenuActions(habit)
                habitSkipAction(habit)
                habitEditAction(habit)
                if !isFilteringHabits {
                  Divider()
                  MobileReorderMenuItems(
                    canMoveUp: canMove(habit, .up), canMoveDown: canMove(habit, .down),
                    moveUp: { move(habit, .up) }, moveDown: { move(habit, .down) })
                  Divider()
                }
                habitArchiveAction(habit)
                habitDeleteAction(habit)
              }
              .mobileReorderActions(
                canMoveUp: canMove(habit, .up), canMoveDown: canMove(habit, .down),
                moveUp: { move(habit, .up) }, moveDown: { move(habit, .down) }
              )
              .mobileDeleteConfirmation(
                of: habit,
                pending: $confirmingDeleteHabit,
                title: MobileHabitDeleteCopy.title(for: habit),
                message: MobileHabitDeleteCopy.message
              ) { habit in
                Task { await store.deleteHabit(habit) }
              }
              .tag(habit.id)
          }
        }
        // No inline "New Habit" row — the toolbar ＋ is the single add affordance.
      } header: {
        if !isBatchSelecting && !isFilteringHabits {
          MobileHabitCatalogHeader(habits: allActiveHabits)
        }
      }
      if !isBatchSelecting {
        archivedSection
      }
    }
    // Focusable like the Tasks list, so a selected row shows the focus
    // system's quiet fill; the accent fill of a list outside the focus system
    // hides the row's own tint and its trailing control.
    .focusable()
  }

  /// Batch mode wraps the whole row in one toggle button (the ring is passive);
  /// normal mode renders the interactive catalog row (select button + tappable
  /// completion ring as siblings), relying on `List(selection:)` for the tap-to-
  /// select highlight rather than an outer button that would nest the ring.
  @ViewBuilder
  private func habitCatalogRow(_ habit: LorvexHabit) -> some View {
    if isBatchSelecting {
      Button {
        batch.toggle(habit.id)
      } label: {
        HStack(spacing: LorvexDesign.Spacing.m) {
          batchSelectionCheckbox(habit)
          MobileHabitCatalogRow(habit: habit)
        }
      }
      .buttonStyle(.plain)
      .accessibilityAddTraits(batch.ids.contains(habit.id) ? .isSelected : [])
      .accessibilityIdentifier("mobileHabits.selectable.\(habit.id)")
    } else {
      MobileHabitCatalogRow(
        habit: habit,
        isMutating: store.isMutatingHabit || store.isDeletingHabit,
        onSelect: { store.selectHabit(habit.id) },
        complete: { await store.completeHabit(habit) },
        reset: { await store.uncompleteHabit(habit) }
      )
    }
  }

  private func batchSelectionCheckbox(_ habit: LorvexHabit) -> some View {
    let isSelected = batch.ids.contains(habit.id)
    return MobileBatchSelectionIndicator(
      isSelected: isSelected,
      accessibilityLabel: isSelected
        ? String(
          localized: "habits.batch.deselect", defaultValue: "Deselect habit", table: "Localizable",
          bundle: MobileL10n.bundle)
        : String(
          localized: "habits.batch.select_habit", defaultValue: "Select habit", table: "Localizable",
          bundle: MobileL10n.bundle))
  }

  private func detailPanel(for habit: LorvexHabit) -> some View {
    MobileHabitDetailPanel(
      habit: habit,
      detail: store.habitDetail(for: habit.id),
      isMutating: store.isMutatingHabit || store.isDeletingHabit
        || store.isMutatingHabitReminder,
      editHabit: {
        store.prepareHabitDraft(for: habit)
        editingHabit = habit
      },
      deleteHabit: { await store.deleteHabit(habit) },
      archiveHabit: { await store.setHabitArchived(habit, archived: true) },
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
    .task(id: "\(habit.id)|\(store.habitDetailRevision)") {
      await store.loadHabitDetail(id: habit.id)
    }
  }

  /// The archived habits that match the search, below the active catalog.
  private var archivedSection: some View {
    MobileHabitArchivedSection(
      habits: LorvexCatalogSearch.habits(store.archivedHabits, query: batch.text),
      isMutating: store.isMutatingHabit || store.isDeletingHabit,
      restore: { habit in Task { await store.setHabitArchived(habit, archived: false) } },
      pendingDelete: $confirmingDeleteHabit,
      delete: { habit in Task { await store.deleteHabit(habit) } })
  }

  @ViewBuilder private var placeholder: some View {
    if isBatchSelecting || activeHabits.isEmpty {
      Color.clear.accessibilityHidden(true)
    } else {
      MobileEmptyState(
        icon: "repeat",
        title: String(
          localized: "habits.detail.empty.title", defaultValue: "Select a Habit", table: "Localizable",
          bundle: MobileL10n.bundle),
        message: String(
          localized: "habits.detail.empty.description", defaultValue: "Choose a habit to see its progress.",
          table: "Localizable", bundle: MobileL10n.bundle)
      )
      .detailPlaceholder()
    }
  }

  private var habitSelection: Binding<LorvexHabit.ID?> {
    Binding(
      get: { store.selectedHabitID },
      set: { store.selectHabit($0) }
    )
  }

  private var allActiveHabits: [LorvexHabit] {
    (store.habits?.habits ?? []).filter { !$0.archived }
  }

  private var activeHabits: [LorvexHabit] {
    LorvexCatalogSearch.habits(allActiveHabits, query: batch.text)
  }

  private var allActiveHabitIDs: [LorvexHabit.ID] {
    allActiveHabits.map(\.id)
  }

  /// Whether a search narrows the rows. A narrowed list hides habits between
  /// the ones shown, so a move up or down there would be ambiguous and is not
  /// offered.
  private var isFilteringHabits: Bool {
    LorvexCatalogSearch.isFiltering(batch.text)
  }

  private func canMove(_ habit: LorvexHabit, _ direction: MobileReorderDirection) -> Bool {
    !isFilteringHabits
      && MobileReorderDirection.moved(habit.id, in: allActiveHabitIDs, direction) != nil
  }

  private func move(_ habit: LorvexHabit, _ direction: MobileReorderDirection) {
    Task { await store.moveHabit(habit.id, direction) }
  }

  private var batchTitle: String? {
    guard isBatchSelecting, !batch.ids.isEmpty else { return nil }
    let count = batch.selected(in: activeHabits).count
    guard count > 0 else { return nil }
    return String(
      localized: "habits.batch.selected_count", defaultValue: "\(count) selected",
      table: "Localizable", bundle: MobileL10n.bundle)
  }

  private func toggleBatchSelectionMode() {
    lorvexAnimated(LorvexDesign.Motion.standard) {
      isBatchSelecting.toggle()
      if !isBatchSelecting {
        batch.ids.removeAll()
      }
    }
  }

  private func performBatchComplete() async {
    let ids = batch.selected(in: activeHabits).filter(\.offersCompleteToday).map(\.id)
    guard await store.completeHabits(ids) else { return }
    batch.ids.subtract(ids)
  }

  private func performBatchReset() async {
    let ids = batch.selected(in: activeHabits).filter(\.offersResetToday).map(\.id)
    guard await store.uncompleteHabits(ids) else { return }
    batch.ids.subtract(ids)
  }

  private func performBatchDelete() async {
    let ids = batch.selected(in: activeHabits).map(\.id)
    guard await store.deleteHabits(ids) else { return }
    batch.ids.removeAll()
    lorvexAnimated(LorvexDesign.Motion.standard) {
      isBatchSelecting = false
    }
  }
}
