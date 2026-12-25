import LorvexCore
import SwiftUI

/// A daily check-in should not require discovering the header ring. Match
/// the task inspector's primary action and preserve the count for a week or
/// month, even when today has been set aside. Keep Undo away from Complete
/// so a second click at the same spot cannot silently undo a check-in.
struct HabitDetailActions: View {
  let store: AppStore
  let habit: LorvexHabit
  let progress: HabitPeriodProgress.Value
  @Binding var isChoosingAppearance: Bool

  @State private var isConfirmingDelete = false
  @State private var isConfirmingReset = false

  private var ringAction: HabitRingAction { HabitRingAction.action(habit: habit) }

  private var offersCheckIn: Bool { !habit.isSkipped && ringAction == .checkIn }

  private var showsStepper: Bool { !habit.isSkipped && habit.usesCheckInCount }

  private var completeTitle: String {
    String(
      localized: "habits.row.complete_today.title_case", defaultValue: "Complete Today", table: "Localizable",
      bundle: LorvexL10n.bundle)
  }

  var body: some View {
    VStack(alignment: .leading, spacing: LorvexDesign.Spacing.s) {
      if (offersCheckIn || showsStepper) && HabitPeriodProgress.period(for: habit) != .day {
        standing(wrapping: true)
      }
      ViewThatFits(in: .horizontal) {
        HStack(spacing: LorvexDesign.Spacing.s) {
          leading(wrapping: false)
          if offersCheckIn { skipChip }
          Spacer(minLength: 0)
          if !offersCheckIn { secondaryAction }
          overflowMenu
        }
        VStack(alignment: .leading, spacing: LorvexDesign.Spacing.s) {
          leading(wrapping: true)
          HStack(spacing: LorvexDesign.Spacing.s) {
            if ringAction == .undoToday { Spacer(minLength: 0) }
            secondaryAction
            if ringAction != .undoToday { Spacer(minLength: 0) }
            overflowMenu
          }
        }
      }
    }
    // The overflow chip fills the row's height, which is the tallest control's.
    .fixedSize(horizontal: false, vertical: true)
    .accessibilityIdentifier("habit.detail.actions")
    .confirmationDialog(
      String(
        format: String(
          localized: "habits.row.delete_confirm.title", defaultValue: "Delete habit “%@”?", table: "Localizable",
          bundle: LorvexL10n.bundle),
        habit.name),
      isPresented: $isConfirmingDelete,
      titleVisibility: .visible
    ) {
      Button(
        String(
          localized: "habits.row.delete_confirm.delete", defaultValue: "Delete Habit", table: "Localizable",
          bundle: LorvexL10n.bundle), role: .destructive
      ) {
        Task { await store.deleteHabit(habit) }
      }
      Button(
        String(localized: "common.keep", defaultValue: "Keep", table: "Localizable", bundle: LorvexL10n.bundle),
        role: .cancel
      ) {}
    } message: {
      Text(
        LocalizedStringResource(
          "habits.row.delete_confirm.message", defaultValue: "This removes its completion history.",
          table: "Localizable", bundle: LorvexL10n.bundle))
    }
    .confirmationDialog(
      String(
        localized: "habits.row.reset_confirm.title", defaultValue: "Reset today’s progress?", table: "Localizable",
        bundle: LorvexL10n.bundle),
      isPresented: $isConfirmingReset,
      titleVisibility: .visible
    ) {
      Button(
        String(
          localized: "habits.row.reset_today", defaultValue: "Reset Today", table: "Localizable",
          bundle: LorvexL10n.bundle), role: .destructive
      ) {
        Task { await store.uncompleteHabit(habit) }
      }
      Button(
        String(localized: "common.keep", defaultValue: "Keep", table: "Localizable", bundle: LorvexL10n.bundle),
        role: .cancel
      ) {}
    } message: {
      Text(
        LocalizedStringResource(
          "habits.row.reset_confirm.message", defaultValue: "This clears today’s check-ins for this habit.",
          table: "Localizable", bundle: LorvexL10n.bundle))
    }
  }

  // MARK: - Standing

  @ViewBuilder
  private func leading(wrapping: Bool) -> some View {
    if offersCheckIn {
      Button {
        Task { await store.completeHabit(habit) }
      } label: {
        InspectorActionChip(
          systemImage: "checkmark", title: ReviewCalmCopy.checkIn, isPrimary: true, wrapsTitle: wrapping)
      }
      .buttonStyle(.plain)
      .help(completeTitle)
      .accessibilityLabel(completeTitle)
      .accessibilityIdentifier("habit.detail.complete")
    } else if showsStepper {
      dayCountStepper
    } else {
      standing(wrapping: wrapping)
    }
  }

  @ViewBuilder
  private var secondaryAction: some View {
    if ringAction == .undoToday {
      Button {
        Task { await store.uncompleteHabit(habit) }
      } label: {
        InspectorActionChip(
          systemImage: "arrow.uturn.backward",
          title: String(
            localized: "habit_detail.history.undo", defaultValue: "Undo", table: "Localizable",
            bundle: LorvexL10n.bundle), wrapsTitle: true)
      }
      .buttonStyle(.plain)
      .help(ringAction.label(for: habit))
      .accessibilityLabel(ringAction.label(for: habit))
      .accessibilityIdentifier("habit.detail.undo")
    } else if habit.isSkipped || !progress.isComplete {
      skipChip
    }
  }

  /// The icon follows the ring so a check-in today never looks outstanding.
  private func standing(wrapping: Bool) -> some View {
    Label {
      Text(HabitDisplayText.ringProgress(progress, habit: habit))
        .fixedSize(horizontal: !wrapping, vertical: true)
    } icon: {
      if habit.isSkipped {
        Image(systemName: LorvexHabitSkip.glyph)
      } else {
        Image(systemName: progress.isComplete || ringAction == .undoToday ? "checkmark.circle.fill" : "circle.dashed")
      }
    }
    .font(LorvexDesign.Typography.secondaryText.weight(.medium))
    .foregroundStyle(
      !habit.isSkipped && (progress.isComplete || ringAction == .undoToday)
        ? LorvexDesign.Palette.textTint(LorvexDesign.Palette.done) : LorvexDesign.Palette.taskMetadata
    )
    .accessibilityIdentifier(HabitPeriodProgress.isSetAside(habit) ? "habit.detail.skipped" : "habit.detail.standing")
  }

  /// The day's count between a remove-one and an add-one button, on the same
  /// faint surface as the task inspector's action chips.
  private var dayCountStepper: some View {
    HStack(spacing: 0) {
      stepButton(
        systemImage: "minus",
        label: String(
          localized: "habits.row.decrement", defaultValue: "Remove one", table: "Localizable", bundle: LorvexL10n.bundle
        ),
        identifier: "habit.detail.decrement",
        isDisabled: habit.completionsToday <= 0
      ) { Task { await store.adjustHabitCompletion(habit, delta: -1) } }
      Text(
        HabitDisplayText.periodCountLabel(
          completed: habit.completionsToday, required: habit.targetCount, period: .day)
      )
      .font(LorvexDesign.Typography.tertiaryText.weight(.medium).monospacedDigit())
      .foregroundStyle(
        habit.completionsToday >= habit.targetCount
          ? AnyShapeStyle(LorvexDesign.Palette.textTint(LorvexDesign.Palette.done)) : AnyShapeStyle(.primary)
      )
      .fixedSize()
      .padding(.horizontal, LorvexDesign.Spacing.xxs)
      .accessibilityIdentifier("habit.detail.dayCount")
      stepButton(
        systemImage: "plus",
        label: String(
          localized: "habits.row.add_one", defaultValue: "Add one", table: "Localizable", bundle: LorvexL10n.bundle),
        identifier: "habit.detail.increment",
        isDisabled: habit.completionsToday >= habit.targetCount
      ) { Task { await store.adjustHabitCompletion(habit, delta: 1) } }
    }
    .background {
      RoundedRectangle(cornerRadius: LorvexDesign.Radius.s, style: .continuous).fill(.quaternary.opacity(0.5))
    }
  }

  private func stepButton(
    systemImage: String, label: String, identifier: String, isDisabled: Bool,
    action: @escaping () -> Void
  ) -> some View {
    Button(action: action) {
      Image(systemName: systemImage)
        .font(LorvexDesign.Typography.tertiaryText.weight(.semibold))
        .frame(width: 26, height: 24)
        .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .disabled(isDisabled)
    .help(label)
    .accessibilityLabel(label)
    .accessibilityIdentifier(identifier)
  }

  // MARK: - Skip

  /// Skip Today or Undo Skip, by the shared rule (``LorvexHabitSkip``).
  @ViewBuilder
  private var skipChip: some View {
    if let action = LorvexHabitSkip.action(for: habit) {
      Button {
        Task { await store.toggleHabitSkip(habit) }
      } label: {
        InspectorActionChip(
          systemImage: HabitSkipText.systemImage(for: action),
          title: HabitSkipText.title(for: action), wrapsTitle: true)
      }
      .buttonStyle(.plain)
      .help(HabitSkipText.title(for: action))
      .accessibilityIdentifier("habit.detail.skip")
    }
  }

  // MARK: - Overflow menu

  private var overflowMenu: some View {
    Menu {
      checkInItems
      Divider()
      Button {
        // The menu finishes closing before the popover opens on the ring.
        Task { @MainActor in isChoosingAppearance = true }
      } label: {
        Label(
          String(
            localized: "habit_detail.menu.appearance", defaultValue: "Icon and Color…", table: "Localizable",
            bundle: LorvexL10n.bundle),
          systemImage: "paintpalette")
      }
      .accessibilityIdentifier("habit.detail.appearance")
      Divider()
      Button {
        Task { await store.setHabitArchived(habit, archived: true) }
      } label: {
        Label(
          String(
            localized: "habit_detail.menu.archive", defaultValue: "Archive Habit", table: "Localizable",
            bundle: LorvexL10n.bundle),
          systemImage: "archivebox")
      }
      .accessibilityIdentifier("habit.detail.archive")
      Button(role: .destructive) {
        isConfirmingDelete = true
      } label: {
        Label(
          String(
            localized: "habit_detail.menu.delete", defaultValue: "Delete Habit…", table: "Localizable",
            bundle: LorvexL10n.bundle),
          systemImage: "trash")
      }
      .accessibilityIdentifier("habit.detail.delete")
    } label: {
      InspectorActionChip(systemImage: "ellipsis", title: nil)
    }
    .menuStyle(.button)
    .buttonStyle(.plain)
    .menuIndicator(.hidden)
    .fixedSize(horizontal: true, vertical: false)
    .help(String(localized: "common.more", defaultValue: "More", table: "Localizable", bundle: LorvexL10n.bundle))
    .accessibilityLabel(
      String(localized: "common.more", defaultValue: "More", table: "Localizable", bundle: LorvexL10n.bundle)
    )
    .accessibilityIdentifier("habit.detail.more")
  }

  /// The check-in commands: Complete Today or Reset Today for a habit checked
  /// in once a day, Add One, Remove One, and Reset Today for one counted
  /// several times a day; then Skip Today or Undo Skip while today holds no
  /// check-in.
  @ViewBuilder
  private var checkInItems: some View {
    if habit.usesCheckInCount {
      Button {
        Task { await store.adjustHabitCompletion(habit, delta: 1) }
      } label: {
        Label(
          String(
            localized: "habit_detail.menu.add_one", defaultValue: "Add One", table: "Localizable",
            bundle: LorvexL10n.bundle),
          systemImage: "plus")
      }
      .disabled(habit.completionsToday >= habit.targetCount)
      Button {
        Task { await store.adjustHabitCompletion(habit, delta: -1) }
      } label: {
        Label(
          String(
            localized: "habit_detail.menu.remove_one", defaultValue: "Remove One", table: "Localizable",
            bundle: LorvexL10n.bundle),
          systemImage: "minus")
      }
      .disabled(habit.completionsToday <= 0)
      Button {
        if habit.completionsToday > 1 {
          isConfirmingReset = true
        } else {
          Task { await store.uncompleteHabit(habit) }
        }
      } label: {
        Label(
          String(
            localized: "habits.row.reset_today.title_case", defaultValue: "Reset Today", table: "Localizable",
            bundle: LorvexL10n.bundle),
          systemImage: "arrow.counterclockwise")
      }
      .disabled(habit.completionsToday <= 0)
    } else if ringAction == .undoToday {
      Button {
        Task { await store.uncompleteHabit(habit) }
      } label: {
        Label(
          String(
            localized: "habits.row.reset_today.title_case", defaultValue: "Reset Today", table: "Localizable",
            bundle: LorvexL10n.bundle),
          systemImage: "arrow.counterclockwise")
      }
    } else {
      Button {
        Task { await store.completeHabit(habit) }
      } label: {
        Label(completeTitle, systemImage: "checkmark.circle")
      }
      .disabled(ringAction == .none)
    }
    if let action = LorvexHabitSkip.action(for: habit) {
      Button {
        Task { await store.toggleHabitSkip(habit) }
      } label: {
        Label(HabitSkipText.title(for: action), systemImage: HabitSkipText.systemImage(for: action))
      }
      .accessibilityIdentifier("habit.detail.skipItem")
    }
  }
}
