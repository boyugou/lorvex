import LorvexCore
import SwiftUI

/// The arc measures the whole period. A check at the center means the
/// next click will undo today's check-in, or the goal is fully met.
/// When an earlier day met the goal there is no button to press.
/// A habit awaiting its first check-in today shows its icon at the
/// center. Clicking it checks the habit in (``HabitRingAction``) — the primary
/// check-in target on a habit's card and in its inspector's header. The track
/// is the neutral tertiary style, not a wash of `tint`: until something is
/// logged the track outlines the whole control, and a hue at low alpha all but
/// vanishes on the card for deep hues in dark mode and for every hue in light
/// mode. The stroke and the center glyphs scale with `diameter`, so the ring
/// reads the same at the different sizes used on the board and in the inspector.
///
/// A habit set aside for today (`isSkipped`) draws its track as dots and shows
/// the skip glyph (``LorvexHabitSkip/glyph``) in place of its icon, until the
/// period is complete: set apart by shape rather than by color. Any period
/// progress from earlier days still fills the arc.
struct HabitProgressRing: View {
  let completed: Int
  let target: Int
  let tint: Color
  let icon: String
  var diameter: CGFloat = 46
  var isSkipped = false
  /// How many check-ins the ring counts: a habit kept several times a day draws
  /// one arc per check-in (``LorvexRingSegments``), as the Today grid and the
  /// iPhone do. Any other count is one continuous arc.
  var segments = 1
  var checkIn: HabitRingAction = .checkIn
  let action: () -> Void

  @Environment(\.colorScheme) private var scheme
  @State private var hovering = false

  private var isComplete: Bool { completed >= max(target, 1) }
  private var showsSkipped: Bool { isSkipped && !isComplete }
  /// 4 pt on a 46 pt ring.
  private var lineWidth: CGFloat { (diameter * 0.087).rounded(.toNearestOrEven) }
  private var fraction: Double {
    guard target > 0 else { return isComplete ? 1 : 0 }
    return min(1, Double(completed) / Double(target))
  }

  /// Keep the identity visible on a matching card, even for white or black custom colors.
  private var ink: Color { LorvexHabitPalette.ringInk(tint, scheme: scheme) }
  private var strokeTint: Color { isComplete ? tint : ink }

  var body: some View {
    Group {
      if checkIn != .none {
        Button(action: action) {
          dial.scaleEffect(hovering ? 1.06 : 1)
        }
        .buttonStyle(.plain)
        .onHover { h in lorvexAnimated(LorvexDesign.Motion.quick) { hovering = h } }
      } else {
        dial
          // A final click in a burst must not open the enclosing row.
          .gesture(TapGesture())
          .accessibilityElement(children: .ignore)
          .accessibilityAddTraits(.isImage)
      }
    }
    .reduceMotionAnimation(LorvexDesign.Motion.progress, value: fraction)
  }

  private var dial: some View {
    ZStack {
      if showsSkipped {
        LorvexDottedRing(dotDiameter: lineWidth)
          .fill(.tertiary)
        LorvexProgressArc(fraction: fraction, style: strokeTint.gradient, lineWidth: lineWidth)
      } else if LorvexRingSegments.isSegmented(segments) {
        LorvexRingSegments(
          segments: segments, fraction: fraction, tint: AnyShapeStyle(strokeTint), lineWidth: lineWidth,
          diameter: diameter)
      } else {
        Circle()
          .stroke(.tertiary, lineWidth: lineWidth)
        LorvexProgressArc(fraction: fraction, style: strokeTint.gradient, lineWidth: lineWidth)
      }
      if isComplete || checkIn == .undoToday {
        Image(systemName: "checkmark")
          .font(.system(size: diameter * 0.35, weight: .bold))  // lorvex-design-token: allow
          .foregroundStyle(LorvexDesign.Palette.done.mix(with: .primary, by: 0.28))
      } else if showsSkipped {
        Image(systemName: LorvexHabitSkip.glyph)
          .font(.system(size: diameter * 0.33, weight: .medium))  // lorvex-design-token: allow
          .foregroundStyle(hovering ? AnyShapeStyle(ink) : AnyShapeStyle(.secondary))
      } else {
        Image(systemName: icon)
          .font(.system(size: diameter * 0.33, weight: .medium))  // lorvex-design-token: allow
          .foregroundStyle(ink)
      }
    }
    .frame(width: diameter, height: diameter)
    .contentShape(Circle())
  }
}

/// The ring checks in the current period. The body opens the inspector.
/// The strip keeps the habit's own identity color, even as the ring turns
/// green. The meaning of earlier check-ins doesn't change with today's tap.
struct HabitMomentumCard: View {
  let habit: LorvexHabit
  /// Real per-habit stats (streak + recent completions). Nil only briefly before
  /// the first stats load; the card degrades to 0 streak / empty strip, never to
  /// estimated values.
  let stats: HabitStats?
  let isSelected: Bool
  /// Adjust today's count by a delta (+1 / −1); `0` toggles the day. The core
  /// stops adding at the target, so `adjust(1)` at or above it is a safe no-op.
  let adjust: (Int) -> Void
  /// Clear today's count to zero (the context-menu "Reset today").
  let reset: () -> Void
  /// Set today aside for the habit, or take that back (the context menu's
  /// Skip Today and Undo Skip).
  let toggleSkip: () -> Void
  let select: () -> Void
  let edit: () -> Void
  let archive: () -> Void
  let delete: () -> Void
  let canMoveUp: Bool
  let canMoveDown: Bool
  let moveUp: () -> Void
  let moveDown: () -> Void
  var historyStore: AppStore? = nil
  var board: HabitBoardLayout? = nil

  @State private var editing: HabitHistorySelection?
  @State private var hoveredDay: String?
  @State private var lastEdit: Task<Void, Never>?

  @State private var hovering = false
  @State private var isShowingDeleteConfirmation = false
  @State private var isShowingResetConfirmation = false
  /// The zone the completion keys are written in, which places today's cell.
  @Environment(\.lorvexProductTimeZone) private var productTimeZone

  /// Progress toward the *current period's* plan — today for daily, this week
  /// for weekly/custom, this month for monthly — so the ring fills and checks
  /// off by period (persisting across days) rather than because the habit was
  /// logged once today. Read from the habit itself, which the core loads for
  /// the same day as its check-ins.
  private var progress: HabitPeriodProgress.Value { HabitPeriodProgress.current(habit: habit) }
  private var isComplete: Bool { progress.isComplete }
  private var tint: Color { isComplete ? LorvexDesign.Palette.done : LorvexHabitPalette.baseColor(for: habit) }
  /// Real current streak from the core; 0 until stats load.
  private var streak: Int { stats?.currentStreak ?? 0 }

  /// Real recent-activity cells at the habit's cadence granularity: days for a
  /// daily habit, rolling weeks for weekly/custom, months for monthly — so a
  /// weekly or monthly habit isn't shown a near-empty last-7-days strip.
  private func rhythmCells(at now: Date, timeZone: TimeZone) -> [HabitRhythmStrip.Cell] {
    HabitRhythmStrip.cells(
      completions: Set(stats?.recentCompletions ?? []),
      dailyCounts: stats?.recentDailyCounts ?? [:],
      skips: Set(stats?.recentSkips ?? []),
      habit: habit,
      today: now,
      timeZone: timeZone)
  }

  var body: some View {
    Group {
      if let board {
        boardRow(board)
      } else {
        compactCard
      }
    }
    .contentShape(RoundedRectangle(cornerRadius: LorvexDesign.Radius.m, style: .continuous))
    .onTapGesture { select() }
    .onHover { h in lorvexAnimated(LorvexDesign.Motion.fade) { hovering = h } }
    .lorvexKeyboardActivation(select)
    .lorvexDeleteKey { isShowingDeleteConfirmation = true }
    .accessibilityElement(children: .contain)
    // The card opens the inspector on tap / Return / Space, but a raw
    // `.onTapGesture` is invisible to VoiceOver. Expose the same affordance as
    // an accessibility action so VO users can open the detail.
    .accessibilityAction { select() }
    .accessibilityIdentifier("habit.tracker.card.\(habit.id)")
    .contextMenu { contextMenu }
    .confirmationDialog(
      String(
        format: String(
          localized: "habits.row.delete_confirm.title", defaultValue: "Delete habit “%@”?", table: "Localizable",
          bundle: LorvexL10n.bundle),
        habit.name),
      isPresented: $isShowingDeleteConfirmation,
      titleVisibility: .visible
    ) {
      Button(
        String(
          localized: "habits.row.delete_confirm.delete", defaultValue: "Delete Habit", table: "Localizable",
          bundle: LorvexL10n.bundle), role: .destructive, action: delete)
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
      isPresented: $isShowingResetConfirmation,
      titleVisibility: .visible
    ) {
      Button(
        String(
          localized: "habits.row.reset_today", defaultValue: "Reset Today", table: "Localizable",
          bundle: LorvexL10n.bundle), role: .destructive, action: reset)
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

  private func boardRow(_ layout: HabitBoardLayout) -> some View {
    HStack(spacing: LorvexDesign.Spacing.m) {
      ring(diameter: HabitBoardMetrics.ringDiameter)
        .padding(.trailing, HabitBoardMetrics.nameSpacing - LorvexDesign.Spacing.m)
      VStack(alignment: .leading, spacing: LorvexDesign.Spacing.xs) {
        name
        if layout.progressWidth == nil {
          progressSummary
        }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      if let width = layout.progressWidth {
        progressSummary.frame(width: width, alignment: .leading)
      }
      rhythmRow.frame(width: layout.historyWidth)
    }
    .padding(.leading, HabitBoardMetrics.ringInset)
    .padding(.trailing, LorvexDesign.Spacing.m)
    .padding(.vertical, LorvexDesign.Spacing.s)
    .frame(minHeight: 60)
    .background {
      RoundedRectangle(cornerRadius: LorvexDesign.Radius.m, style: .continuous)
        .fill(isSelected ? Color.accentColor.opacity(0.12) : (hovering ? LorvexDesign.Palette.insetFill : .clear))
    }
  }

  private var progressSummary: some View {
    VStack(alignment: .leading, spacing: LorvexDesign.Spacing.xxs) {
      if habit.usesCheckInCount { accumulativeStepper }
      if HabitPeriodProgress.period(for: habit) != .day {
        Text(HabitDisplayText.ringProgress(progress, habit: habit))
          .font(LorvexDesign.Typography.secondaryText.monospacedDigit())
          .foregroundStyle(LorvexDesign.Palette.taskMetadata)
      }
      if streak > 0 || nextMilestone != nil {
        ViewThatFits(in: .horizontal) {
          HStack(spacing: LorvexDesign.Spacing.s) {
            streakLabel
            milestoneLabel
          }
          .fixedSize()
          VStack(alignment: .leading, spacing: LorvexDesign.Spacing.xxs) {
            streakLabel
            milestoneLabel
          }
        }
      }
    }
    .fixedSize(horizontal: false, vertical: true)
  }

  private var compactCard: some View {
    VStack(alignment: .leading, spacing: LorvexDesign.Spacing.s) {
      header
      if habit.usesCheckInCount {
        accumulativeStepper
      }
      if HabitPeriodProgress.period(for: habit) != .day {
        // Use the full card width so a new check-in does not push the
        // last word under the name or compete with the ring.
        Text(HabitDisplayText.ringProgress(progress, habit: habit))
          .font(LorvexDesign.Typography.secondaryText.monospacedDigit())
          .foregroundStyle(LorvexDesign.Palette.taskMetadata)
          .fixedSize(horizontal: false, vertical: true)
      }
      Spacer(minLength: 0)
      if streak > 0 || nextMilestone != nil {
        ViewThatFits(in: .horizontal) {
          HStack(spacing: 0) {
            streakLabel.fixedSize()
            Spacer(minLength: LorvexDesign.Spacing.s)
            milestoneLabel.fixedSize()
          }
          VStack(alignment: .leading, spacing: LorvexDesign.Spacing.xs) {
            streakLabel
            milestoneLabel
          }
          .fixedSize(horizontal: false, vertical: true)
        }
      }
      rhythmRow
    }
    .padding(LorvexDesign.Spacing.m)
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    .background(LorvexDesign.Palette.card)
    .overlay(cardBorder)
    .clipShape(RoundedRectangle(cornerRadius: LorvexDesign.Radius.m, style: .continuous))
  }

  private var header: some View {
    HStack(alignment: .top, spacing: LorvexDesign.Spacing.s) {
      name
      Spacer(minLength: 0)
      ring()
    }
  }

  private var name: some View {
    VStack(alignment: .leading, spacing: LorvexDesign.Spacing.xxs) {
      Text(userContent: habit.name)
        .font(LorvexDesign.Typography.sectionHeader)
        .foregroundStyle(.primary)
        .lineLimit(2)
        .help(habit.name)
      if let cue = habit.cue, !cue.isEmpty {
        Text(userContent: cue)
          .font(LorvexDesign.Typography.secondaryText)
          .foregroundStyle(.secondary)
          .lineLimit(1)
          .help(cue)
      }
      if HabitPeriodProgress.isSetAside(habit) {
        Text(HabitSkipText.skippedToday)
          .font(LorvexDesign.Typography.tertiaryText)
          .foregroundStyle(.secondary)
          .lineLimit(1)
      }
    }
    // Keep both lines available even when the count controls are present.
    .fixedSize(horizontal: false, vertical: true)
  }

  private func ring(diameter: CGFloat = 38) -> some View {
    HabitProgressRing(
      completed: progress.completed,
      target: progress.required,
      tint: tint,
      icon: LorvexSymbol.name(for: habit.icon, fallback: "repeat.circle"),
      diameter: diameter,
      isSkipped: habit.isSkipped,
      segments: habit.ringSegments,
      checkIn: ringAction,
      action: ringTapped
    )
    .help(ringAction.label(for: habit))
    .accessibilityLabel("\(habit.name), \(ringAction.label(for: habit))")
    .accessibilityValue(HabitDisplayText.ringProgress(progress, habit: habit))
    .accessibilityIdentifier(ringAction.cardIdentifier)
  }

  private var ringAction: HabitRingAction { HabitRingAction.action(habit: habit) }

  /// Ring tap, by the shared rule (``HabitRingAction``): `adjust(1)` adds a
  /// check-in and `adjust(0)` toggles the day.
  private func ringTapped() {
    switch ringAction {
    case .addOne: adjust(1)
    case .checkIn, .undoToday: adjust(0)
    case .none: break
    }
  }

  /// Each mark has a shape as well as a color. The day letters and the
  /// readings below them never depend on a user-picked hue for contrast.
  private var rhythmRow: some View {
    let today = historyStore?.logicalTodayDateString
    let anchor = today.flatMap { LorvexDateFormatters.utcMidnight(ofDayKey: $0) }
    let now = board?.today ?? anchor ?? Date()
    let timeZone = anchor == nil && board == nil ? productTimeZone : .gmt
    let cells = rhythmCells(at: now, timeZone: timeZone)
    let daily = HabitRhythmStrip.granularity(forFrequencyType: habit.frequencyType) == .day
    let labels = board == nil ? HabitRhythmStrip.dayLabels(habit: habit, today: now, timeZone: timeZone) : []
    let spokenLabels = board?.spoken ?? HabitRhythmStrip.periodLabels(habit: habit, today: now, timeZone: timeZone)
    let identity = LorvexHabitPalette.baseColor(for: habit)
    return HStack(alignment: .center, spacing: board == nil ? LorvexDesign.Spacing.xs : 0) {
      ForEach(Array(cells.enumerated()), id: \.offset) { index, historical in
        // History refreshes after the habit. Both check-in targets should
        // change together even while the rest of the strip is still loading.
        let isToday = daily && historical.isCurrent
        let cell =
          isToday
          ? HabitRhythmStrip.Cell(progress: progress, isCurrent: true, isSkipped: habit.isSkipped)
          : historical
        let reading = index < spokenLabels.count ? historyLabel(spokenLabels[index], cell: cell) : ""
        let mark = Group {
          if board != nil {
            HabitBoardMark(cell: cell, identity: identity, loaded: isToday || stats != nil)
          } else {
            HabitRhythmMark(cell: cell, label: index < labels.count ? labels[index] : nil, identity: identity)
          }
        }
        .frame(maxWidth: .infinity)
        if daily, let historyStore, let today, isToday || stats != nil,
          let key = LorvexDateFormatters.ymdUTCAddingDays(today, days: index + 1 - cells.count),
          let day = HabitCheckInDay(
            habit: habit, key: key, today: today, count: cell.progress.completed, skipped: cell.isSkipped)
        {
          dayControl(mark, day: day, reading: reading, store: historyStore)
        } else {
          mark
            .accessibilityElement(children: .ignore)
            .help(stats == nil ? "" : reading)
            .accessibilityLabel("\(habit.name), \(reading)")
            .accessibilityHidden(stats == nil || index >= spokenLabels.count)
        }
      }
    }
    .popover(item: $editing) { selection in
      if let historyStore {
        HabitHistoryEditor(store: historyStore, habit: habit, selection: selection)
      }
    }
  }

  private func dayControl(
    _ mark: some View, day: HabitCheckInDay, reading: String, store: AppStore
  ) -> some View {
    let editTitle = String(
      localized: "common.edit", defaultValue: "Edit", table: "Localizable", bundle: LorvexL10n.bundle)
    let editDay = editTitle + " · " + LorvexDateFormatters.string(day.date, dateStyle: .medium, timeZone: .gmt)
    let edit = { editing = HabitHistorySelection(id: day.id) }
    let undo = day.target == 1 && day.count == 1
    let canCheckIn = day.isToday ? ringAction != .none : day.canAdd || undo
    let tile = mark.contentShape(Rectangle())
    return Group {
      if canCheckIn {
        let action = checkInLabel(day)
        Button {
          if day.isToday {
            ringTapped()
          } else {
            record(day, change: undo ? .remove : .add, store: store)
          }
        } label: {
          tile.background {
            if hoveredDay == day.id || editing?.id == day.id {
              RoundedRectangle(cornerRadius: LorvexDesign.Radius.s).fill(LorvexDesign.Palette.hoverFill)
            }
          }
        }
        .buttonStyle(.plain)
        .onHover { hoveredDay = $0 ? day.id : nil }
        .help("\(reading) · \(action)")
        .accessibilityLabel("\(habit.name), \(action)")
        .accessibilityValue(reading)
      } else {
        // Absorb a final click at the goal without opening the row's inspector.
        tile.gesture(TapGesture())
          .accessibilityElement(children: .ignore)
          .accessibilityLabel("\(habit.name), \(reading)")
          .help(reading)
      }
    }
    .accessibilityIdentifier("habit.history.day.\(day.id)")
    .accessibilityAction(named: Text(editDay), edit)
    .contextMenu {
      Button(editDay, systemImage: "calendar.badge.clock", action: edit)
    }
  }

  private func checkInLabel(_ day: HabitCheckInDay) -> String {
    if day.isToday { return ringAction.label(for: habit) }
    if day.target > 1 { return HabitRingAction.addOne.label(for: habit) }
    if day.isMet {
      return String(
        localized: "habit_detail.history.undo", defaultValue: "Undo", table: "Localizable", bundle: LorvexL10n.bundle)
    }
    return String(
      localized: "common.complete", defaultValue: "Complete", table: "Localizable", bundle: LorvexL10n.bundle)
  }

  /// The store permits one history write per habit. Keep quick clicks on
  /// adjacent days in order, and advance repeated increments from the last
  /// confirmed count. A repeated single-day click never reverses a stale mark.
  private func record(_ day: HabitCheckInDay, change: HabitCheckInDay.Change, store: AppStore) {
    let previous = lastEdit
    lastEdit = Task {
      await previous?.value
      var expected = day
      if day.target > 1, let count = store.habitStats(for: day.habitID)?.recentDailyCounts[day.id],
        count > day.count,
        let updated = HabitCheckInDay(
          habit: habit, key: day.id, today: store.logicalTodayDateString, count: count, skipped: false)
      {
        expected = updated
      }
      _ = await store.changeHabitDay(expected, by: change)
    }
  }

  private func historyLabel(_ day: String, cell: HabitRhythmStrip.Cell) -> String {
    if cell.isSkipped {
      return String(
        format: String(
          localized: "habit_detail.history.cell.skipped", defaultValue: "%@ · Skipped",
          table: "Localizable", bundle: LorvexL10n.bundle), day)
    }
    if cell.progress.required > 1 || cell.progress.completed > 1 {
      return String(
        localized: "habit_detail.history.cell.count",
        defaultValue: "\(day) · \(cell.progress.completed) of \(cell.progress.required)",
        table: "Localizable", bundle: LorvexL10n.bundle)
    }
    let status =
      cell.filled
      ? String(
        localized: "task_detail.checklist.completed_a11y", defaultValue: "Completed",
        table: "Localizable", bundle: LorvexL10n.bundle)
      : String(
        localized: "task_detail.checklist.open_a11y", defaultValue: "Not completed",
        table: "Localizable", bundle: LorvexL10n.bundle)
    return "\(day), \(status)"
  }

  private var nextMilestone: HabitMilestoneInfo? {
    guard let milestone = habit.milestone, milestone.value > 0 else { return nil }
    return milestone
  }

  @ViewBuilder private var streakLabel: some View {
    if streak > 0 {
      HStack(spacing: LorvexDesign.Spacing.xs) {
        Image(systemName: "flame.fill")
          .foregroundStyle(.secondary)
          .accessibilityHidden(true)
        Text(HabitDisplayText.milestoneValueLabel(metric: "streak", value: streak, frequencyType: habit.frequencyType))
          .monospacedDigit()
      }
      .font(LorvexDesign.Typography.secondaryText.weight(.medium))
      .foregroundStyle(.primary)
    }
  }

  @ViewBuilder private var milestoneLabel: some View {
    if let milestone = nextMilestone {
      HabitMilestoneProgressView(
        milestone: milestone, frequencyType: habit.frequencyType, tint: tint, style: .compact)
    }
  }

  /// `[−] N/target [+]` micro-stepper for accumulative habits: a discoverable
  /// way to correct the count down (the ring only adds), with the decrement
  /// disabled at zero and the increment disabled once the target is met.
  private var accumulativeStepper: some View {
    HStack(spacing: LorvexDesign.Spacing.sm) {
      Button {
        adjust(-1)
      } label: {
        Image(systemName: "minus")
          .font(.system(size: 10, weight: .bold))  // lorvex-design-token: allow
          .frame(width: 24, height: 24)
          .background(LorvexDesign.Palette.insetFill, in: Circle())
          .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .disabled(habit.completionsToday <= 0)
      .help(
        String(
          localized: "habits.row.decrement", defaultValue: "Remove one", table: "Localizable", bundle: LorvexL10n.bundle
        )
      )
      .accessibilityLabel(
        String(
          localized: "habits.row.decrement", defaultValue: "Remove one", table: "Localizable", bundle: LorvexL10n.bundle
        ))

      Text("\(habit.completionsToday)/\(habit.targetCount)")
        .font(LorvexDesign.Typography.tertiaryText.monospacedDigit())
        .foregroundStyle(.primary)
        .accessibilityLabel(
          String(
            localized: "habits.row.today_progress_a11y",
            defaultValue: "\(habit.completionsToday) of \(habit.targetCount) done today",
            table: "Localizable", bundle: LorvexL10n.bundle))

      Button {
        adjust(1)
      } label: {
        Image(systemName: "plus")
          .font(.system(size: 10, weight: .bold))  // lorvex-design-token: allow
          .frame(width: 24, height: 24)
          .background(LorvexDesign.Palette.insetFill, in: Circle())
          .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .disabled(habit.completionsToday >= habit.targetCount)
      .help(
        String(
          localized: "habits.row.add_one", defaultValue: "Add one", table: "Localizable", bundle: LorvexL10n.bundle)
      )
      .accessibilityLabel(
        String(
          localized: "habits.row.add_one", defaultValue: "Add one", table: "Localizable", bundle: LorvexL10n.bundle))
    }
    .foregroundStyle(.secondary)
  }

  @ViewBuilder
  private var contextMenu: some View {
    Button(
      String(
        localized: "habits.row.reset_today.title_case", defaultValue: "Reset Today", table: "Localizable",
        bundle: LorvexL10n.bundle),
      systemImage: "arrow.counterclockwise"
    ) {
      // One stray check-in clears like unchecking a box; more than one is real
      // accumulated progress, so confirm before wiping it.
      if habit.completionsToday > 1 {
        isShowingResetConfirmation = true
      } else {
        reset()
      }
    }
    .disabled(habit.completionsToday == 0)
    if let action = LorvexHabitSkip.action(for: habit) {
      Button(
        HabitSkipText.title(for: action), systemImage: HabitSkipText.systemImage(for: action),
        action: toggleSkip)
    }
    Divider()
    Button(
      String(localized: "habits.row.move_up", defaultValue: "Move Up", table: "Localizable", bundle: LorvexL10n.bundle),
      systemImage: "chevron.up", action: moveUp
    )
    .disabled(!canMoveUp)
    Button(
      String(
        localized: "habits.row.move_down", defaultValue: "Move Down", table: "Localizable", bundle: LorvexL10n.bundle),
      systemImage: "chevron.down", action: moveDown
    )
    .disabled(!canMoveDown)
    Divider()
    Button(
      String(localized: "common.edit", defaultValue: "Edit", table: "Localizable", bundle: LorvexL10n.bundle),
      systemImage: "pencil", action: edit)
    Button(
      String(localized: "habits.row.archive", defaultValue: "Archive", table: "Localizable", bundle: LorvexL10n.bundle),
      systemImage: "archivebox", action: archive)
    Button(
      String(localized: "common.delete", defaultValue: "Delete", table: "Localizable", bundle: LorvexL10n.bundle),
      systemImage: "trash", role: .destructive
    ) {
      isShowingDeleteConfirmation = true
    }
  }

  private var cardBorder: some View {
    let outline = hovering ? Color.secondary : LorvexDesign.Palette.separator
    return RoundedRectangle(cornerRadius: LorvexDesign.Radius.m, style: .continuous)
      .strokeBorder(
        isSelected ? LorvexDesign.Palette.accent : outline,
        lineWidth: isSelected ? 1.5 : 0.5)
  }
}

/// A compact day tile. The line
/// signifies completion even with a white habit on a white card.
struct HabitRhythmMark: View {
  let cell: HabitRhythmStrip.Cell
  let label: String?
  let identity: Color

  var body: some View {
    let tile = RoundedRectangle(cornerRadius: LorvexDesign.Radius.s, style: .continuous)
    return
      tile
      .fill(cell.filled ? identity.opacity(0.16) : LorvexDesign.Palette.insetFill)
      .frame(height: label == nil ? 16 : 28)
      .overlay {
        if let label {
          Text(label)
            .font(LorvexDesign.Typography.tertiaryText)
            .fontWeight(cell.isCurrent ? .bold : .regular)
            .foregroundStyle(cell.isCurrent || cell.filled ? AnyShapeStyle(.primary) : AnyShapeStyle(.secondary))
            .lineLimit(1)
            .padding(.bottom, LorvexDesign.Spacing.xxs)
        } else if cell.isPartial {
          HabitPeriodCount(cell: cell)
        }
        if cell.isSkipped {
          tile.strokeBorder(.secondary, style: StrokeStyle(lineWidth: 1, dash: [3, 2]))
        } else if cell.isCurrent {
          tile.strokeBorder(.secondary, lineWidth: 1)
        }
      }
      .overlay(alignment: .bottom) {
        if cell.filled || (label != nil && cell.isPartial) {
          let fraction = CGFloat(cell.progress.completed) / CGFloat(max(1, cell.progress.required))
          GeometryReader { geometry in
            let width = geometry.size.width
            let partial = min(width - 3, max(3, width * fraction))
            Capsule()
              .fill(identity.mix(with: .primary, by: 0.45))
              .frame(width: cell.filled ? width : max(0, partial))
          }
          .frame(height: 3)
          .padding(.horizontal, LorvexDesign.Spacing.xs)
          .padding(.bottom, LorvexDesign.Spacing.xxs)
        }
      }
  }
}

private struct HabitPeriodCount: View {
  let cell: HabitRhythmStrip.Cell

  var body: some View {
    ViewThatFits(in: .horizontal) {
      Text(verbatim: "\(cell.progress.completed.formatted())/\(cell.progress.required.formatted())")
        .fixedSize()
      Text(verbatim: cell.progress.completed.formatted())
        .minimumScaleFactor(0.8)
    }
    .font(LorvexDesign.Typography.tertiaryText.monospacedDigit().weight(.medium))
    .lineLimit(1)
  }
}

/// One mark under a shared period heading. Keep a check, a skip dash,
/// and a quiet dot distinguishable even with monochrome custom colors.
struct HabitBoardMark: View {
  let cell: HabitRhythmStrip.Cell
  let identity: Color
  let loaded: Bool

  @Environment(\.colorScheme) private var scheme

  var body: some View {
    let ink = LorvexHabitPalette.ringInk(identity, scheme: scheme)
    let tile = RoundedRectangle(cornerRadius: LorvexDesign.Radius.s, style: .continuous)
    ZStack {
      if loaded && cell.filled {
        tile.fill(ink.opacity(0.16))
        Image(systemName: "checkmark")
          .font(LorvexDesign.Typography.primaryEmphasis.bold())
          .foregroundStyle(ink.mix(with: .primary, by: 0.28))
      } else if loaded && cell.isPartial {
        tile.fill(ink.opacity(0.08))
        HabitPeriodCount(cell: cell)
      } else if loaded && cell.isSkipped {
        Image(systemName: "minus")
          .font(LorvexDesign.Typography.primaryEmphasis)
          .foregroundStyle(.secondary)
      } else if loaded {
        Circle().fill(.tertiary).frame(width: 5, height: 5)
      } else {
        tile.fill(LorvexDesign.Palette.insetFill)
      }
      if cell.isCurrent {
        tile.strokeBorder(ink.opacity(0.6), lineWidth: 1)
      }
    }
    .frame(maxWidth: 30, minHeight: 28, maxHeight: 28)
    .padding(.horizontal, LorvexDesign.Spacing.xxs)
    .frame(height: 36)
  }
}
