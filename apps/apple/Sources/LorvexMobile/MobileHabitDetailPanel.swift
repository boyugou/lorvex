import LorvexCore
import SwiftUI

/// Lead with the habit and a correction for one named day. The summary
/// below always describes progress through today. Edit and the rarer actions
/// stay away from the everyday check-in controls: in the navigation bar of a
/// screen, or at the end of a pane's header.
struct MobileHabitDetailPanel: View {
  let habit: LorvexHabit
  let detail: MobileStore.HabitDetail?
  let isMutating: Bool
  let editHabit: () -> Void
  let deleteHabit: () async -> Bool
  let archiveHabit: () async -> Bool
  let today: String
  let changeDay: (MobileHabitDay, MobileHabitDay.Change) async -> Bool
  // Reminder-editing closures. When supplied the reminders block is interactive
  // (add / retime / enable-disable / remove); when nil it renders read-only.
  var addReminder: ((String) async -> Void)? = nil
  var setReminderTime: ((HabitReminderPolicy, String) async -> Void)? = nil
  var toggleReminder: ((HabitReminderPolicy) async -> Void)? = nil
  var removeReminder: ((HabitReminderPolicy) async -> Void)? = nil

  @State private var isConfirmingDelete = false

  @State private var selection: String?
  @State private var fitsDayRow = false
  @Environment(\.dynamicTypeSize) private var typeSize
  @Environment(\.mobileDetailPresentation) private var presentation

  private var usesDateMenu: Bool { typeSize.isAccessibilitySize || !fitsDayRow }

  private var days: [MobileHabitDay] {
    MobileHabitDay.recent(habit: habit, today: today, detail: detail)
  }

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: LorvexDesign.Spacing.l) {
        header
        let recent = days
        if let selected = recent.first(where: { $0.id == selection }) ?? recent.last {
          checkInCard(recent, selected: selected)
        }
        if typeSize.isAccessibilitySize { facts }
        if !isFirstDay {
          MobileHabitVisualizationSection(habit: habit, detail: detail, today: today)
        }
        MobileHabitReminderList(
          policies: detail?.reminderPolicies ?? [],
          isMutating: isMutating,
          addReminder: addReminder,
          setReminderTime: setReminderTime,
          toggleReminder: toggleReminder,
          removeReminder: removeReminder)
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      .mobileDetailPanelPadding()
    }
    // Offset and growth only, not alignment: a page shorter than the screen
    // still starts at the top.
    .defaultScrollAnchor(Self.initialScrollAnchor, for: .initialOffset)
    .defaultScrollAnchor(Self.initialScrollAnchor, for: .sizeChanges)
    .mobileReadableScrollMargins()
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background(LorvexDesign.Palette.groupedBackground)
    .mobileDetailScreenChrome(title: habit.name) {
      ToolbarItemGroup(placement: .primaryAction) {
        editAction
        moreActions
      }
    }
    .onChange(of: habit.id) {
      selection = nil
      isConfirmingDelete = false
    }
    .onChange(of: today) { selection = nil }
    .accessibilityIdentifier("mobileHabits.detail.panel")
  }

  /// Where the page first rests: its top, except in DEBUG builds launched with
  /// `-lorvexScrollHabitDetailToEnd`, which open it at its end for a
  /// screenshot of the reminders, or with
  /// `-lorvexScrollHabitDetailToMiddle`, which open it on the middle of its
  /// content for a screenshot of the Progress panels on a tall page.
  private static var initialScrollAnchor: UnitPoint? {
    #if DEBUG
      if MobileStore.debugScrollHabitDetailToEnd { return .bottom }
      if MobileStore.debugScrollHabitDetailToMiddle { return .center }
      return nil
    #else
      nil
    #endif
  }

  private var isFirstDay: Bool {
    detail?.isFirstDailyCheckIn(for: habit) == true
  }

  private var header: some View {
    let tile = MobileIconTile(symbol: habit.tileSymbol, tint: habit.tileTint, size: 48)
    let title = Text(userContent: habit.name)
      .font(LorvexDesign.Typography.detailTitle)
      .accessibilityAddTraits(.isHeader)
    let identity = VStack(alignment: .leading, spacing: LorvexDesign.Spacing.xs) {
      title.fixedSize(horizontal: false, vertical: true).mobileDetailHeadline()
      if !typeSize.isAccessibilitySize { facts }
    }
    return ViewThatFits(in: .horizontal) {
      if !typeSize.isAccessibilitySize {
        HStack(alignment: .top, spacing: LorvexDesign.Spacing.m) {
          tile
          identity.fixedSize()
          Spacer(minLength: 0)
          if presentation == .pane { paneActions }
        }
      }
      VStack(alignment: .leading, spacing: LorvexDesign.Spacing.s) {
        HStack {
          tile
          Spacer()
          if presentation == .pane { paneActions }
        }
        identity
      }
    }
  }

  private var facts: some View {
    let cue = habit.cue?.trimmedNilIfEmpty
    let separator = isFirstDay ? " · " : "\n"
    return Text(userContent: (cue.map { $0 + separator } ?? "") + factsLine)
      .font(LorvexDesign.Typography.secondaryText)
      .foregroundStyle(LorvexDesign.Palette.taskMetadata)
      .monospacedDigit()
      .fixedSize(horizontal: false, vertical: true)
      .accessibilityIdentifier("mobileHabits.detail.facts")
  }

  /// "Mon, Wed · 12 completions": how the habit repeats
  /// (``MobileHabitDisplayText/repeatSummary(_:)``) and its lifetime count, the
  /// two facts about it that are not progress.
  private var factsLine: String {
    let cadence = MobileHabitDisplayText.repeatSummary(habit)
    if isFirstDay { return cadence }
    let count = habit.totalCompletions
    let completions =
      count == 0
      ? String(
        localized: "habits.detail.completions_none", defaultValue: "No completions yet", table: "Localizable",
        bundle: MobileL10n.bundle)
      : String(
        localized: "habits.detail.completions_count", defaultValue: "\(count) completions", table: "Localizable",
        bundle: MobileL10n.bundle)
    return String(
      format: String(
        localized: "habits.detail.facts", defaultValue: "%1$@ · %2$@", table: "Localizable", bundle: MobileL10n.bundle),
      cadence, completions)
  }

  private func checkInCard(_ recent: [MobileHabitDay], selected day: MobileHabitDay) -> some View {
    VStack(alignment: .leading, spacing: LorvexDesign.Spacing.m) {
      if recent.count > 1 {
        MobileHabitDaysStrip(days: recent, selected: day, usesMenu: usesDateMenu) { picked in
          lorvexAnimated(LorvexDesign.Motion.quick) { selection = picked.id }
        }
        .frame(maxWidth: .infinity)
        .onGeometryChange(for: Bool.self) { proxy in
          proxy.size.width >= CGFloat(recent.count) * 44
        } action: {
          fitsDayRow = $0
        }
        .disabled(isMutating)
        Divider()
      }
      if day.periodAlreadyMet {
        periodStanding
        if day.skipped { skipAction(day) }
      } else if day.target > 1 || day.count > 1 {
        ViewThatFits(in: .horizontal) {
          HStack {
            dateHeading(day).fixedSize()
            Spacer()
            skipAction(day).fixedSize()
          }
          VStack(alignment: .leading) {
            dateHeading(day)
            skipAction(day)
          }
        }
        .frame(minHeight: 44)
        countActions(day)
      } else {
        ViewThatFits(in: .horizontal) {
          HStack(spacing: LorvexDesign.Spacing.m) {
            dateHeading(day).fixedSize()
            Spacer(minLength: 0)
            completeAction(day).fixedSize()
            skipAction(day).fixedSize()
          }
          VStack(alignment: .leading, spacing: LorvexDesign.Spacing.s) {
            dateHeading(day)
            ViewThatFits(in: .horizontal) {
              HStack(spacing: LorvexDesign.Spacing.m) {
                completeAction(day).fixedSize()
                skipAction(day).fixedSize()
              }
              VStack(alignment: .leading, spacing: LorvexDesign.Spacing.s) {
                completeAction(day)
                skipAction(day)
              }
            }
          }
        }
      }
      if isFirstDay, let milestone = habit.milestone {
        Divider()
        MobileHabitMilestoneProgressView(
          milestone: milestone, frequencyType: habit.frequencyType,
          tint: habit.tileTint, style: .firstGoal)
      }
    }
    .padding(LorvexDesign.Spacing.m)
    .frame(maxWidth: .infinity, alignment: .leading)
    .background(LorvexDesign.Palette.card, in: RoundedRectangle(cornerRadius: LorvexDesign.Radius.card))
  }

  private func dateHeading(_ day: MobileHabitDay) -> some View {
    VStack(alignment: .leading, spacing: LorvexDesign.Spacing.xxs) {
      if !usesDateMenu || detail == nil {
        Text(
          day.isToday
            ? String(
              localized: "habits.detail.today", defaultValue: "Today", table: "Localizable", bundle: MobileL10n.bundle)
            : LorvexDateFormatters.string(day.date, template: "EEEMMMd", timeZone: .gmt)
        )
        .font(LorvexDesign.Typography.sectionHeader)
        .accessibilityAddTraits(.isHeader)
        .accessibilityIdentifier("mobileHabits.detail.date")
      }
      if day.skipped {
        Label(day.reading, systemImage: LorvexHabitSkip.glyph)
          .font(.subheadline)
          .foregroundStyle(Color.primary.opacity(0.68))
          .accessibilityIdentifier("mobileHabits.detail.skipped")
      }
    }
  }

  /// Capture the displayed day before launching the write. Date selection
  /// alone never modifies the record.
  private func apply(_ change: MobileHabitDay.Change, to day: MobileHabitDay) {
    Task { _ = await changeDay(day, change) }
  }

  @ViewBuilder
  private func completeAction(_ day: MobileHabitDay) -> some View {
    if day.canAdd {
      Button {
        apply(.add, to: day)
      } label: {
        Label(
          String(
            localized: "habits.batch.complete", defaultValue: "Complete", table: "Localizable",
            bundle: MobileL10n.bundle),
          systemImage: "checkmark")
      }
      .buttonStyle(.borderedProminent)
      .tint(LorvexDesign.Palette.doneFill)
      .controlSize(.large)
      .disabled(isMutating)
      .accessibilityValue(day.spokenDate)
      .accessibilityIdentifier("mobileHabits.detail.complete")
    } else {
      Button {
        apply(.remove, to: day)
      } label: {
        Label(
          String(
            localized: "habits.batch.reset", defaultValue: "Reset", table: "Localizable", bundle: MobileL10n.bundle),
          systemImage: "arrow.counterclockwise")
      }
      .buttonStyle(.bordered)
      .controlSize(.large)
      .disabled(isMutating)
      .accessibilityValue(day.spokenDate)
      .accessibilityIdentifier("mobileHabits.detail.complete")
    }
  }

  private func countActions(_ day: MobileHabitDay) -> some View {
    HStack(spacing: LorvexDesign.Spacing.s) {
      Button {
        apply(.remove, to: day)
      } label: {
        Image(systemName: "minus").frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
      }
      .disabled(day.count == 0 || isMutating)
      .accessibilityLabel(
        String(
          localized: "habits.row.decrement", defaultValue: "Remove one",
          table: "Localizable", bundle: MobileL10n.bundle)
      )
      .accessibilityValue(day.spokenDate)
      .accessibilityIdentifier("mobileHabits.detail.decrement")
      Text(verbatim: day.reading)
        .monospacedDigit()
        .contentTransition(.numericText())
        .frame(maxWidth: .infinity)
        .accessibilityIdentifier("mobileHabits.detail.count")
      Button {
        apply(.add, to: day)
      } label: {
        Image(systemName: "plus").frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
      }
      .disabled(!day.canAdd || isMutating)
      .accessibilityLabel(
        String(
          localized: "habits.row.add_one", defaultValue: "Add one",
          table: "Localizable", bundle: MobileL10n.bundle)
      )
      .accessibilityValue(day.spokenDate)
      .accessibilityIdentifier("mobileHabits.detail.increment")
    }
    .font(LorvexDesign.Typography.primaryEmphasis)
    .buttonStyle(.borderless)
    .background(LorvexDesign.Palette.accent.opacity(0.08), in: RoundedRectangle(cornerRadius: LorvexDesign.Radius.m))
  }

  /// "Done this week", in the done green with a check, where Complete Today
  /// would otherwise sit. It is not a control: the period is met and today holds
  /// no check-in to undo.
  private var periodStanding: some View {
    Label(
      MobileHabitCheckInCopy.periodDone(HabitPeriodProgress.period(for: habit)),
      systemImage: "checkmark.circle.fill"
    )
    .font(LorvexDesign.Typography.primaryEmphasis)
    .foregroundStyle(LorvexDesign.Palette.textTint(LorvexDesign.Palette.done))
    .padding(.vertical, LorvexDesign.Spacing.s)
    .accessibilityIdentifier("mobileHabits.detail.standing")
  }

  @ViewBuilder
  private func skipAction(_ day: MobileHabitDay) -> some View {
    if day.allowsSkip || day.skipped {
      Button {
        apply(day.skipped ? .unskip : .skip, to: day)
      } label: {
        Label(
          day.skipped
            ? MobileHabitSkipCopy.undoSkip
            : String(localized: "setup.skip", defaultValue: "Skip", table: "Localizable", bundle: MobileL10n.bundle),
          systemImage: MobileHabitSkipCopy.systemImage(for: day.skipped ? .unskip : .skip)
        )
        .frame(minWidth: 44, minHeight: 44)
        .contentShape(Rectangle())
      }
      .buttonStyle(.borderless)
      .tint(LorvexDesign.Palette.accent.mix(with: .primary, by: 0.32))
      .disabled(isMutating)
      .accessibilityValue(day.spokenDate)
      .accessibilityIdentifier("mobileHabits.detail.skip")
    }
  }

  private var paneActions: some View {
    MobileDetailPaneActions {
      editAction
      moreActions
    }
  }

  private var editAction: some View {
    Button(
      String(localized: "common.edit", defaultValue: "Edit", table: "Localizable", bundle: MobileL10n.bundle),
      action: editHabit
    )
    .disabled(isMutating)
    .accessibilityIdentifier("mobileHabits.detail.edit")
  }

  private var moreActions: some View {
    Menu {
      Button {
        Task { _ = await archiveHabit() }
      } label: {
        Label(MobileHabitArchiveCopy.archiveHabit, systemImage: "archivebox")
      }
      .accessibilityIdentifier("mobileHabits.detail.archive")
      Divider()
      Button(role: .destructive) {
        isConfirmingDelete = true
      } label: {
        Label(
          String(
            localized: "habits.detail.delete_habit", defaultValue: "Delete Habit", table: "Localizable",
            bundle: MobileL10n.bundle), systemImage: "trash")
      }
      .accessibilityIdentifier("mobileHabits.detail.delete")
    } label: {
      Label(
        String(localized: "common.more", defaultValue: "More", table: "Localizable", bundle: MobileL10n.bundle),
        systemImage: "ellipsis"
      )
    }
    .disabled(isMutating)
    .accessibilityIdentifier("mobileHabits.detail.more")
    .mobileDeleteConfirmation(
      isPresented: $isConfirmingDelete,
      title: MobileHabitDeleteCopy.title(for: habit),
      message: MobileHabitDeleteCopy.message
    ) {
      Task { _ = await deleteHabit() }
    }
  }
}
