import LorvexCore
import SwiftUI

/// A circular progress ring with the habit's icon (or a check when met) at its
/// center. Clicking it checks the habit in (``HabitRingAction``) — the primary
/// check-in target on a habit's card and in its inspector's header. The track
/// is the neutral tertiary style, not a wash of `tint`: until something is
/// logged the track outlines the whole control, and a hue at low alpha all but
/// vanishes on the card for deep hues in dark mode and for every hue in light
/// mode. The stroke and the center glyphs scale with `diameter`, so the ring
/// reads the same at the card's 46 pt and the header's smaller size.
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
  let action: () -> Void

  @State private var hovering = false

  private var isComplete: Bool { completed >= max(target, 1) }
  private var showsSkipped: Bool { isSkipped && !isComplete }
  /// 4 pt on the card's 46 pt ring.
  private var lineWidth: CGFloat { (diameter * 0.087).rounded(.toNearestOrEven) }
  private var fraction: Double {
    guard target > 0 else { return isComplete ? 1 : 0 }
    return min(1, Double(completed) / Double(target))
  }

  var body: some View {
    Button(action: action) {
      ZStack {
        if showsSkipped {
          LorvexDottedRing(dotDiameter: lineWidth)
            .fill(.tertiary)
          LorvexProgressArc(fraction: fraction, style: tint.gradient, lineWidth: lineWidth)
        } else if LorvexRingSegments.isSegmented(segments) {
          LorvexRingSegments(
            segments: segments, fraction: fraction, tint: AnyShapeStyle(tint), lineWidth: lineWidth,
            diameter: diameter)
        } else {
          Circle()
            .stroke(.tertiary, lineWidth: lineWidth)
          LorvexProgressArc(fraction: fraction, style: tint.gradient, lineWidth: lineWidth)
        }
        if isComplete {
          Image(systemName: "checkmark")
            .font(.system(size: diameter * 0.35, weight: .bold))  // lorvex-design-token: allow
            .foregroundStyle(tint)
        } else if showsSkipped {
          Image(systemName: LorvexHabitSkip.glyph)
            .font(.system(size: diameter * 0.33, weight: .medium))  // lorvex-design-token: allow
            .foregroundStyle(hovering ? AnyShapeStyle(tint) : AnyShapeStyle(.secondary))
        } else {
          Image(systemName: icon)
            .font(.system(size: diameter * 0.33, weight: .medium))  // lorvex-design-token: allow
            .foregroundStyle(hovering ? AnyShapeStyle(tint) : AnyShapeStyle(.secondary))
        }
      }
      .frame(width: diameter, height: diameter)
      .contentShape(Circle())
      .scaleEffect(hovering ? 1.06 : 1)
    }
    .buttonStyle(.plain)
    .onHover { h in lorvexAnimated(LorvexDesign.Motion.quick) { hovering = h } }
    .reduceMotionAnimation(LorvexDesign.Motion.progress, value: fraction)
  }
}

/// One habit tile in the momentum board: the name, the completion ring as the
/// focal action, and a 7-day rhythm strip, on a neutral surface. The habit's
/// own color marks what it has done: the ring's arc, the filled days, and,
/// once it has a streak, the streak and the way to its next milestone. A
/// habit with nothing to show yet stays quiet instead of listing zeros; its
/// numbers are in the inspector. Clicking the body opens the habit inspector;
/// the ring checks it in.
/// A habit set aside for today says so under its name, draws its ring as
/// skipped (``HabitProgressRing``), and offers Undo Skip in its context menu
/// where it otherwise offers Skip Today.
struct HabitMomentumCard: View {
  let habit: LorvexHabit
  /// Real per-habit stats (streak + recent completions). Nil only briefly before
  /// the first stats load; the card degrades to 0 streak / empty strip, never to
  /// estimated values.
  let stats: HabitStats?
  let isSelected: Bool
  /// Adjust today's count by a delta (+1 / −1); `0` toggles the day. The core
  /// clamps to `[0, target_count]`, so `adjust(1)` at the target is a safe no-op.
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
  /// A habit whose per-day target is more than one check-in (e.g. "8 glasses of
  /// water"); these accumulate per ring tap and clear only via the menu.
  private var isMultiTarget: Bool { habit.targetCount > 1 }
  private var tint: Color { isComplete ? LorvexDesign.Palette.done : LorvexHabitPalette.baseColor(for: habit) }
  /// Real current streak from the core; 0 until stats load.
  private var streak: Int { stats?.currentStreak ?? 0 }

  /// Real recent-activity cells at the habit's cadence granularity: days for a
  /// daily habit, rolling weeks for weekly/custom, months for monthly — so a
  /// weekly or monthly habit isn't shown a near-empty last-7-days strip.
  private func rhythmCells(at now: Date) -> [HabitRhythmStrip.Cell] {
    HabitRhythmStrip.cells(
      completions: Set(stats?.recentCompletions ?? []),
      skips: Set(stats?.recentSkips ?? []),
      habit: habit,
      today: now,
      timeZone: productTimeZone)
  }

  var body: some View {
    VStack(alignment: .leading, spacing: LorvexDesign.Spacing.m) {
      header
      if let cue = habit.cue, !cue.isEmpty {
        Text(userContent: cue)
          .font(LorvexDesign.Typography.tertiaryText)
          .foregroundStyle(.secondary)
          .lineLimit(3)
          .fixedSize(horizontal: false, vertical: true)
      }
      rhythmRow
      if showsFooter { footer }
      if let milestone = habit.milestone, milestone.value > 0 {
        HabitMilestoneProgressView(
          milestone: milestone,
          frequencyType: habit.frequencyType,
          tint: tint,
          style: .compact)
      }
    }
    .padding(LorvexDesign.Spacing.m)
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    .background(cardBackground)
    .overlay(cardBorder)
    .clipShape(RoundedRectangle(cornerRadius: LorvexDesign.Radius.m, style: .continuous))
    .shadow(color: .black.opacity(hovering ? 0.10 : 0), radius: 8, y: 3)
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
        format: String(localized: "habits.row.delete_confirm.title", defaultValue: "Delete habit “%@”?", table: "Localizable", bundle: LorvexL10n.bundle),
        habit.name),
      isPresented: $isShowingDeleteConfirmation,
      titleVisibility: .visible
    ) {
      Button(String(localized: "habits.row.delete_confirm.delete", defaultValue: "Delete Habit", table: "Localizable", bundle: LorvexL10n.bundle), role: .destructive, action: delete)
      Button(String(localized: "common.keep", defaultValue: "Keep", table: "Localizable", bundle: LorvexL10n.bundle), role: .cancel) {}
    } message: {
      Text(LocalizedStringResource("habits.row.delete_confirm.message", defaultValue: "This removes its completion history.", table: "Localizable", bundle: LorvexL10n.bundle))
    }
    .confirmationDialog(
      String(localized: "habits.row.reset_confirm.title", defaultValue: "Reset today’s progress?", table: "Localizable", bundle: LorvexL10n.bundle),
      isPresented: $isShowingResetConfirmation,
      titleVisibility: .visible
    ) {
      Button(String(localized: "habits.row.reset_today", defaultValue: "Reset today", table: "Localizable", bundle: LorvexL10n.bundle), role: .destructive, action: reset)
      Button(String(localized: "common.keep", defaultValue: "Keep", table: "Localizable", bundle: LorvexL10n.bundle), role: .cancel) {}
    } message: {
      Text(LocalizedStringResource("habits.row.reset_confirm.message", defaultValue: "This clears today’s check-ins for this habit.", table: "Localizable", bundle: LorvexL10n.bundle))
    }
  }

  private var header: some View {
    HStack(alignment: .top, spacing: LorvexDesign.Spacing.s) {
      VStack(alignment: .leading, spacing: LorvexDesign.Spacing.xxs) {
        Text(userContent: habit.name)
          .font(LorvexDesign.Typography.primaryEmphasis)
          .foregroundStyle(.primary)
          .lineLimit(2)
        if habit.isSkipped {
          Label(HabitSkipText.skippedToday, systemImage: LorvexHabitSkip.glyph)
            .font(LorvexDesign.Typography.tertiaryText)
            .foregroundStyle(.secondary)
            .lineLimit(1)
        }
      }
      // The title takes the height its lines need, whatever height the card's
      // stack offers the header, so a title that wraps never truncates mid-word.
      .fixedSize(horizontal: false, vertical: true)
      Spacer(minLength: LorvexDesign.Spacing.s)
      HabitProgressRing(
        completed: progress.completed,
        target: progress.required,
        tint: tint,
        icon: LorvexSymbol.name(for: habit.icon, fallback: "repeat.circle"),
        isSkipped: habit.isSkipped,
        segments: habit.ringSegments,
        action: ringTapped
      )
      .help(ringAction.label(for: habit))
      .accessibilityLabel("\(habit.name), \(ringAction.label(for: habit))")
      .accessibilityValue(HabitDisplayText.ringProgress(progress, habit: habit))
      .accessibilityIdentifier(ringAction.cardIdentifier)
    }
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

  /// The recent periods as capsules, the current one ringed. A daily habit's
  /// seven days carry their narrow weekday underneath, today's in the
  /// habit's color and the others in the secondary style (they name the
  /// days, so they stay legible), so the strip reads as "this week" rather
  /// than seven anonymous marks; a weekly or monthly strip stays unlabeled.
  private var rhythmRow: some View {
    let now = Date()
    let cells = rhythmCells(at: now)
    let labels = HabitRhythmStrip.dayLabels(habit: habit, today: now, timeZone: productTimeZone)
    let spokenLabels = HabitRhythmStrip.dayLabels(habit: habit, today: now, timeZone: productTimeZone, spoken: true)
    return HStack(alignment: .top, spacing: LorvexDesign.Spacing.xs) {
      ForEach(Array(cells.enumerated()), id: \.offset) { index, cell in
        VStack(spacing: LorvexDesign.Spacing.xs) {
          Capsule()
            // A skipped day's track is not filled: its dashed outline stands in.
            .fill(cell.filled ? AnyShapeStyle(tint) : AnyShapeStyle(Color.secondary.opacity(cell.isSkipped ? 0 : 0.18)))
            .frame(height: 6)
            .overlay {
              if cell.isSkipped {
                // The day was set aside, neither done nor missed.
                Capsule().strokeBorder(
                  cell.isCurrent ? tint.opacity(0.6) : Color.secondary.opacity(0.55),
                  style: StrokeStyle(lineWidth: 1, dash: [3, 2]))
              } else if cell.isCurrent {  // the current period gets a ring
                Capsule().strokeBorder(tint.opacity(cell.filled ? 0 : 0.6), lineWidth: 1)
              }
            }
          if index < labels.count {
            Text(labels[index])
              .font(LorvexDesign.Typography.tertiaryText)
              .foregroundStyle(cell.isCurrent ? AnyShapeStyle(tint) : AnyShapeStyle(.secondary))
              .fixedSize()
          }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(index < spokenLabels.count ? historyLabel(spokenLabels[index], cell: cell) : "")
        .accessibilityHidden(stats == nil || index >= spokenLabels.count)
      }
    }
  }

  private func historyLabel(_ day: String, cell: HabitRhythmStrip.Cell) -> String {
    if cell.isSkipped {
      return String(
        format: String(localized: "habit_detail.history.cell.skipped", defaultValue: "%@ · Skipped",
          table: "Localizable", bundle: LorvexL10n.bundle), day)
    }
    let status = cell.filled
      ? String(localized: "task_detail.checklist.completed_a11y", defaultValue: "Completed",
        table: "Localizable", bundle: LorvexL10n.bundle)
      : String(localized: "task_detail.checklist.open_a11y", defaultValue: "Not completed",
        table: "Localizable", bundle: LorvexL10n.bundle)
    return "\(day), \(status)"
  }

  /// Whether the card has a footer: a streak to state, or the stepper of a
  /// multi-check-in habit.
  private var showsFooter: Bool { streak > 0 || isMultiTarget }

  /// The streak as a reading ("12-day streak"), once there is one, and the
  /// stepper for a multi-check-in habit.
  private var footer: some View {
    HStack(spacing: LorvexDesign.Spacing.s) {
      if streak > 0 {
        Label {
          Text(HabitDisplayText.milestoneValueLabel(metric: "streak", value: streak, frequencyType: habit.frequencyType))
            .monospacedDigit()
        } icon: {
          Image(systemName: "flame.fill")
        }
        .font(LorvexDesign.Typography.tertiaryText.weight(.medium))
        .foregroundStyle(tint)
        .fixedSize()
      }

      if isMultiTarget {
        accumulativeStepper
          .fixedSize()
      }

      Spacer(minLength: 0)
    }
  }

  /// `[−] N/target [+]` micro-stepper for accumulative habits: a discoverable
  /// way to correct the count down (the ring only adds), with the decrement
  /// disabled at zero and the increment disabled once the target is met.
  private var accumulativeStepper: some View {
    HStack(spacing: LorvexDesign.Spacing.sm) {
      Button { adjust(-1) } label: {
        Image(systemName: "minus")
          .font(.system(size: 10, weight: .bold))  // lorvex-design-token: allow
          .frame(width: 18, height: 18)
          .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .disabled(habit.completionsToday <= 0)
      .help(String(localized: "habits.row.decrement", defaultValue: "Remove one", table: "Localizable", bundle: LorvexL10n.bundle))
      .accessibilityLabel(String(localized: "habits.row.decrement", defaultValue: "Remove one", table: "Localizable", bundle: LorvexL10n.bundle))

      Text("\(habit.completionsToday)/\(habit.targetCount)")
        .font(LorvexDesign.Typography.tertiaryText.monospacedDigit())
        .foregroundStyle(isComplete ? AnyShapeStyle(tint) : AnyShapeStyle(.secondary))
        .accessibilityLabel(String(
          localized: "habits.row.today_progress_a11y",
          defaultValue: "\(habit.completionsToday) of \(habit.targetCount) done today",
          table: "Localizable", bundle: LorvexL10n.bundle))

      Button { adjust(1) } label: {
        Image(systemName: "plus")
          .font(.system(size: 10, weight: .bold))  // lorvex-design-token: allow
          .frame(width: 18, height: 18)
          .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .disabled(isComplete)
      .help(String(localized: "habits.row.add_one", defaultValue: "Add one", table: "Localizable", bundle: LorvexL10n.bundle))
      .accessibilityLabel(String(localized: "habits.row.add_one", defaultValue: "Add one", table: "Localizable", bundle: LorvexL10n.bundle))
    }
    .foregroundStyle(.secondary)
  }

  @ViewBuilder
  private var contextMenu: some View {
    Button(
      String(localized: "habits.row.reset_today.title_case", defaultValue: "Reset Today", table: "Localizable", bundle: LorvexL10n.bundle),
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
    Button(String(localized: "habits.row.move_up", defaultValue: "Move Up", table: "Localizable", bundle: LorvexL10n.bundle), systemImage: "chevron.up", action: moveUp)
      .disabled(!canMoveUp)
    Button(String(localized: "habits.row.move_down", defaultValue: "Move Down", table: "Localizable", bundle: LorvexL10n.bundle), systemImage: "chevron.down", action: moveDown)
      .disabled(!canMoveDown)
    Divider()
    Button(String(localized: "common.edit", defaultValue: "Edit", table: "Localizable", bundle: LorvexL10n.bundle), systemImage: "pencil", action: edit)
    Button(
      String(localized: "habits.row.archive", defaultValue: "Archive", table: "Localizable", bundle: LorvexL10n.bundle),
      systemImage: "archivebox", action: archive)
    Button(String(localized: "common.delete", defaultValue: "Delete", table: "Localizable", bundle: LorvexL10n.bundle), systemImage: "trash", role: .destructive) {
      isShowingDeleteConfirmation = true
    }
  }

  /// A neutral surface: a wash of the habit's own color turns muddy for warm
  /// hues in dark mode, and nine washes side by side compete with each other.
  private var cardBackground: some ShapeStyle {
    hovering ? LorvexDesign.Palette.hoverFill : LorvexDesign.Palette.insetFill
  }

  @ViewBuilder
  private var cardBorder: some View {
    RoundedRectangle(cornerRadius: LorvexDesign.Radius.m, style: .continuous)
      .strokeBorder(
        isSelected ? AnyShapeStyle(tint) : AnyShapeStyle(LorvexDesign.Palette.separator),
        lineWidth: isSelected ? 1.5 : 0.5)
  }
}
