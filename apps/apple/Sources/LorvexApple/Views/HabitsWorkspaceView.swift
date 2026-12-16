import LorvexCore
import SwiftUI

struct HabitsWorkspaceView: View {
  @Bindable var store: AppStore
  /// The form of the New Habit sheet this workspace shows, if any.
  @State private var habitSheet: HabitDraft?
  // Non-private so the archived-section view, split into
  // `HabitsWorkspaceArchivedSection.swift`, can drive the same confirmation.
  @State var archivedHabitPendingDeletion: LorvexHabit?

  /// The board's empty state. It carries no create action: the toolbar's add
  /// button is the one way to start a habit.
  private var habitsEmptyState: LorvexEmptyStateModel? {
    if store.habits?.habits.isEmpty == true {
      return LorvexEmptyStateModel(
        title: String(localized: "habits.empty.no_habits_title", defaultValue: "No Habits", table: "Localizable", bundle: LorvexL10n.bundle),
        message: String(
          localized: "habits.empty.no_habits_description",
          defaultValue: "Click ＋ to start a habit you want to build.",
          table: "Localizable",
          bundle: LorvexL10n.bundle
        ),
        systemImage: "repeat.circle",
        tint: .accentColor
      )
    }

    return nil
  }

  var body: some View {
    let habits = store.orderedHabits
    let groups = habitGroups(habits)
    return VStack(spacing: 0) {
      HabitsWorkspaceHeader(stats: HabitCatalogProgress(habits: habits))
      Divider()

      GeometryReader { area in
        let width = min(area.size.width, WorkspaceDashboardLaneMetrics.maxWidth) - 2 * LorvexDesign.Spacing.l
        LorvexScrollView {
          WorkspaceDashboardLane {
            LazyVStack(alignment: .leading, spacing: 0, pinnedViews: [.sectionHeaders]) {
              ForEach(groups, id: \.bucket) { group in
                let board = group.habits.first.flatMap {
                  HabitBoardLayout(width: width, habit: $0, day: store.logicalTodayDateString)
                }
                Section {
                  habitGrid(group.habits, board: board)
                    .padding(.bottom, LorvexDesign.Spacing.m)
                } header: {
                  if let board {
                    HStack {
                      habitGroupHeader(group.bucket)
                      Spacer(minLength: 0)
                      HabitBoardDates(board: board)
                    }
                    .padding(.horizontal, LorvexDesign.Spacing.m)
                    .padding(.vertical, LorvexDesign.Spacing.s)
                    .background(LorvexDesign.Palette.groupedBackground)
                  } else if groups.count > 1 {
                    habitGroupHeader(group.bucket)
                      .frame(maxWidth: .infinity, alignment: .leading)
                      .padding(.vertical, LorvexDesign.Spacing.s)
                      .background(LorvexDesign.Palette.groupedBackground)
                  }
                }
              }
            }
            .padding(.horizontal, LorvexDesign.Spacing.l)
            .padding(.top, LorvexDesign.Spacing.sm)
          }

          archivedSection
        }
      }
      .background(LorvexDesign.Palette.groupedBackground)
      .overlay {
        // Suppress the "No Habits" empty state while archived habits remain, so
        // the restore section below stays reachable when every habit is archived.
        if let habitsEmptyState, store.archivedHabits.isEmpty {
          LorvexEmptyStatePanel(model: habitsEmptyState)
        }
      }
    }
    .navigationTitle(String(localized: "sidebar.item.habits", defaultValue: "Habits", table: "Localizable", bundle: LorvexL10n.bundle))
    .toolbar {
      if #available(macOS 26, *) {
        ToolbarSpacer(.flexible)
      }

      ToolbarItem(placement: .primaryAction) {
        Button {
          habitSheet = HabitDraft()
        } label: {
          Label(
            String(localized: "habits.workspace.create_a11y", defaultValue: "Create Habit", table: "Localizable", bundle: LorvexL10n.bundle),
            systemImage: "plus")
        }
        .help(String(localized: "habits.workspace.create_help", defaultValue: "Create Habit", table: "Localizable", bundle: LorvexL10n.bundle))
        .accessibilityIdentifier("habits.create")
      }
    }
    .lorvexOpenDestinationActivity(selection: .habits, isActive: store.selection == .habits)
    .task {
      await store.loadAllHabitStats()
      await store.loadArchivedHabits()
    }
    .sheet(item: $habitSheet) { draft in
      CreateHabitSheet(
        store: store,
        draft: draft,
        isPresented: Binding(get: { habitSheet != nil }, set: { if !$0 { habitSheet = nil } }))
    }
  }

  @ViewBuilder
  private func habitGrid(_ habits: [LorvexHabit], board: HabitBoardLayout?) -> some View {
    LazyVStack(spacing: board == nil ? LorvexDesign.Spacing.m : 0) {
      ForEach(Array(habits.enumerated()), id: \.element.id) { position, habit in
        HabitMomentumCard(
          habit: habit,
          stats: store.habitStats(for: habit.id),
          isSelected: store.selectedHabitID == habit.id,
          adjust: { delta in Task { await store.adjustHabitCompletion(habit, delta: delta) } },
          reset: { Task { await store.uncompleteHabit(habit) } },
          toggleSkip: { Task { await store.toggleHabitSkip(habit) } },
          select: { store.toggleHabitInspector(habit.id) },
          // A habit is edited in its inspector; Edit opens it with the
          // name ready to type.
          edit: {
            store.selectedHabitID = habit.id
            store.habitNameFocusRequest = habit.id
          },
          archive: { Task { await store.setHabitArchived(habit, archived: true) } },
          delete: { Task { await store.deleteHabit(habit) } },
          canMoveUp: position > 0,
          canMoveDown: position < habits.count - 1,
          moveUp: { moveHabitWithinGroup(habit.id, by: -1) },
          moveDown: { moveHabitWithinGroup(habit.id, by: 1) },
          historyStore: store,
          board: board
        )
        if board != nil, position < habits.count - 1 {
          Divider().padding(.horizontal, LorvexDesign.Spacing.m)
        }
      }
    }
    .background {
      if board != nil {
        RoundedRectangle(cornerRadius: LorvexDesign.Radius.m, style: .continuous)
          .fill(LorvexDesign.Palette.card)
      }
    }
  }

  @ViewBuilder
  /// A cadence group's title. It carries no count: the group's cards sit
  /// right under it and never fold away.
  private func habitGroupHeader(_ bucket: HabitCadenceBucket) -> some View {
    Text(bucket.title)
      .font(LorvexDesign.Typography.primaryEmphasis)
      .foregroundStyle(.primary)
      .accessibilityAddTraits(.isHeader)
      .accessibilityIdentifier("habits.group.\(bucket.rawValue)")
  }

  /// Reorder within the habit's own cadence group: swap with its neighbor in the
  /// same bucket. Grouping is by cadence, not stored order, so a global-index
  /// move would read as a no-op when the adjacent habit sits in another group.
  private func moveHabitWithinGroup(_ habitID: LorvexHabit.ID, by delta: Int) {
    let all = store.orderedHabits
    guard let habit = all.first(where: { $0.id == habitID }) else { return }
    let bucket = HabitCadenceBucket(frequencyType: habit.frequencyType)
    let groupIDs = all.filter { HabitCadenceBucket(frequencyType: $0.frequencyType) == bucket }
      .map(\.id)
    guard let posInGroup = groupIDs.firstIndex(of: habitID),
      groupIDs.indices.contains(posInGroup + delta)
    else { return }
    let neighborID = groupIDs[posInGroup + delta]
    Task { await store.moveHabit(habitID, beside: neighborID, after: delta > 0) }
  }
}
