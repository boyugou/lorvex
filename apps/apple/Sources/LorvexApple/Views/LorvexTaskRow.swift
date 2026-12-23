import LorvexCore
import SwiftUI

/// The unified task row used across every task list (Today, Tasks, Lists, Saved
/// Search). Calm and scannable:
///
/// - a leading completion circle, tinted by priority, that you tap to check the
///   task off **without** opening its detail inspector;
/// - the title, struck through and dimmed once the task is done or cancelled;
/// - time, plan and deadline together under the title, wrapping as units;
/// - list identity on a separate axis, away from the work and its urgency.
/// - a Started marker on a task the user has begun, and a blocked marker when
///   the host says the task's dependencies are still open.
/// - on Today, the task's time leading the metadata line, and status chips the
///   host supplies ("Until 3:00 PM", "Pushed 4 times").
/// - ahead of everything on the metadata line, the hand-off marker while the
///   assistant holds the task ("With assistant") or has handed it back
///   ("Assistant replied", in the accent) (``LorvexTaskDelegationMarker``).
///
/// Priority is carried by the circle's tint (and, with Differentiate Without
/// Color on, by a mark inside the ring) and status by its glyph, so the row
/// needs no redundant "Open" / "P2" status or priority text.
struct LorvexTaskRow: View {
  let task: LorvexTask
  @Environment(\.lorvexFeaturedTask) private var isFeatured
  var isSelected: Bool = false
  var showsSelectionBackground = true
  /// Mark the task as waiting on a dependency. Supplied by the host rather than
  /// derived here: whether a task is blocked depends on the *other* rows' statuses,
  /// which a single row cannot see. The row stays fully interactive — the answer to
  /// a blocked task is usually to open it or push it out, not to be unable to touch
  /// it.
  var isBlocked: Bool = false
  /// The task's owning list, shown in a separate column on cross-list
  /// surfaces (Tasks, Today) where which list a task belongs to is
  /// important context. `nil` on single-list surfaces, where it is redundant.
  var owningList: TaskRowListLabel? = nil
  /// The task's time today ("2:00 – 3:00 PM"), leading the metadata line.
  /// Only Today supplies a live label. Other lists read the saved time
  /// from the task together with its planned day.
  var timeLabel: String? = nil
  /// The time is running now, so `timeLabel` reads "Until 12:30 PM" and is
  /// drawn in the accent color.
  var timeIsRunning: Bool = false
  /// Host-supplied status chips shown under the title beside the in-progress
  /// and blocked badges.
  var chips: [LorvexTaskRowChip] = []
  var searchQuery = ""
  /// Why the task is in a search result when its title does not show the match
  /// (``LorvexTask/rowSearchMatch(for:tagLimit:)``), quoted under the
  /// title. `nil` outside a search and for a task whose title explains it.
  var searchMatch: LorvexTaskSearchMatch? = nil
  /// What a drag of this row carries, read when the drag starts. `nil` drags the
  /// task alone; a surface with a multi-task selection supplies the selection
  /// when the row belongs to it.
  var dragPayload: (() -> LorvexTaskRef)? = nil
  /// How many tasks a drag of this row carries; the drag image shows a count
  /// badge above one.
  var dragCount: Int = 1
  /// See ``TaskReadingLayout/actionsWidth``.
  var actionsWidth: CGFloat = 0
  /// See ``TaskReadingLayout/contextInset``.
  var contextInset: CGFloat = 0
  /// Tap-to-complete from the leading circle. When `nil` the circle is read-only
  /// (e.g. previews, or surfaces that don't own a completion action).
  var onToggleComplete: (() -> Void)?

  /// The zone the due facts count days in, so they agree with the lists the
  /// product's logical day builds.
  @Environment(\.lorvexProductTimeZone) private var productTimeZone

  /// Maximum number of tags in optional metadata. Narrow rows may show none.
  static let tagLimit = 3

  nonisolated static let completionTarget: CGFloat = 24
  /// From the row's highlight to its title.
  nonisolated static let titleInset: CGFloat =
    LorvexDesign.Spacing.s + completionTarget + LorvexDesign.Spacing.m

  private var isDone: Bool { task.status == .completed }
  private var isCancelled: Bool { task.status == .cancelled }
  /// Started work carries a restrained "Started" marker; the leading circle is
  /// unchanged (tap still completes) and the badge disappears with the status.
  private var isInProgress: Bool { task.status == .inProgress }
  /// Someday tasks are parked, not finished — the title stays upright (no
  /// strikethrough) but reads muted, and the row carries its own dormant glyph.
  private var isSomeday: Bool { task.status == .someday }
  private var isInactive: Bool { isDone || isCancelled }
  /// Tasks that should read as set-aside rather than active open work: finished,
  /// cancelled, or parked in Someday/Maybe.
  private var isDormant: Bool { isInactive || isSomeday }

  var body: some View {
    let plan = LorvexTaskRowPlan(
      task, timeZone: productTimeZone, dayInHeading: rowDay,
      timeAlreadyShown: timeLabel != nil)
    TaskReadingLayout(actionsWidth: actionsWidth, contextInset: contextInset) {
      VStack(alignment: .leading, spacing: LorvexDesign.Spacing.xs) {
        Text(taskTitle: task.title, matching: searchQuery)
          .font(isFeatured ? LorvexDesign.Typography.leadTitle : LorvexDesign.Typography.primaryEmphasis)
          .foregroundStyle(isDormant ? AnyShapeStyle(.secondary) : AnyShapeStyle(.primary))
          .strikethrough(isInactive, color: .secondary)
          .lineLimit(2)
          .fixedSize(horizontal: false, vertical: true)

        if let searchMatch { LorvexSearchExcerptLine(match: searchMatch) }

        if isInProgress || isBlocked || !chips.isEmpty {
          LorvexFlowLayout(spacing: LorvexDesign.Spacing.xs, lineSpacing: LorvexDesign.Spacing.xxs) {
            ForEach(chips) { chip in
              chipView(chip)
            }
            if isInProgress { inProgressBadge }
            if isBlocked { blockedBadge }
          }
        }

        metadataLine(plan: plan)
      }
      if let owningList {
        HStack(spacing: LorvexDesign.Spacing.sm) {
          // In a 12 pt box the fitted Inbox emoji is 8.5 pt. Use that
          // size directly instead of fitting it for every new row.
          LorvexListIconView(
            icon: owningList.icon, tint: owningList.tint, size: 12,
            font: LorvexDesign.Typography.secondaryText, fixedEmojiSize: 8.5)
          Text(verbatim: owningList.name)
            .lineLimit(1)
        }
        .font(LorvexDesign.Typography.secondaryText)
        .foregroundStyle(LorvexDesign.Palette.taskMetadata)
        .help(owningList.name)
      }
    }
    // Reserve the fixed target up front so the text column only has to
    // lay out at its real width as a new row enters the viewport.
    .padding(.leading, Self.completionTarget + LorvexDesign.Spacing.m)
    .padding(.top, (Self.completionTarget - LorvexDesign.Spacing.l) / 2)
    .frame(minHeight: Self.completionTarget, alignment: .topLeading)
    .overlay(alignment: .topLeading) { completionCircle }
    .padding(.vertical, LorvexDesign.Spacing.s)
    .padding(.horizontal, LorvexDesign.Spacing.s)
    .background(rowBackground)
    .contentShape(Rectangle())
    .draggable(dragPayload?() ?? LorvexTaskRef(id: task.id, title: task.title)) {
      TaskDragPreview(title: task.title, count: dragCount)
    }
    .accessibilityElement(children: .combine)
    .accessibilityLabel(
      taskAccessibilityLabel(
        task, timeLabel: timeLabel, details: accessibilityDetails,
        timeZone: productTimeZone, visiblePlan: plan)
    )
    .accessibilityAddTraits(.isButton)
    .accessibilityAddTraits(isSelected ? .isSelected : [])
    // The leading completion circle is `accessibilityHidden`, so expose its
    // action on the combined row — otherwise VoiceOver users can't check a task
    // off (the row's default activation only selects/opens it).
    .accessibilityAction(named: Text(TaskDisplayText.completionToggle(isDone: isDone))) {
      if !isCancelled, !isSomeday { onToggleComplete?() }
    }
    .accessibilityIdentifier("task.row.\(task.id)")
    .reduceMotionAnimation(LorvexDesign.Motion.quick, value: isSelected)
  }

  @ViewBuilder
  private var rowBackground: some View {
    if isSelected && showsSelectionBackground {
      RoundedRectangle(cornerRadius: LorvexDesign.Radius.s)
        .fill(LorvexDesign.Palette.selectionFill)
    }
  }

  private var completionCircle: some View {
    Button {
      onToggleComplete?()
    } label: {
      LorvexTaskStatusCircle(task: task)
        .font(LorvexDesign.Typography.primaryText)
        .imageScale(.large)
        // Native symbol cross-fade when the glyph flips on complete / reopen,
        // so checking a task off animates in place rather than snapping — plus a
        // small bounce on the state change so completion feels rewarding.
        .contentTransition(.symbolEffect(.replace))
        .reduceMotionBounce(value: isDone)
        .frame(width: Self.completionTarget, height: Self.completionTarget)
        .contentShape(Circle())
    }
    .buttonStyle(.plain)
    .environment(\.isFocusEffectEnabled, true)
    // Cancelled and someday tasks have no "check it off" affordance — a parked
    // task is activated from its menu, not by tapping a completion circle.
    .disabled(onToggleComplete == nil || isCancelled || isSomeday)
    .help(TaskDisplayText.completionToggle(isDone: isDone))
    .accessibilityHidden(true)
  }

  private func chipView(_ chip: LorvexTaskRowChip) -> some View {
    LorvexChip(chip.title, systemImage: chip.systemImage, tint: chip.tint)
      .accessibilityIdentifier("task.row.chip.\(chip.id)")
  }

  /// A small accent capsule marking a started task: a `play.fill` glyph and
  /// short label in the app accent, the same "Started" the widgets and the
  /// watch show.
  private var inProgressBadge: some View {
    LorvexChip(
      String(localized: "task.row.started", defaultValue: "Started", table: "Localizable", bundle: LorvexL10n.bundle),
      systemImage: "play.fill",
      tint: LorvexDesign.Palette.accent
    )
  }

  /// A muted capsule marking a task whose dependencies are still open. Deliberately
  /// quieter than ``inProgressBadge`` and not tinted like an error: being blocked is
  /// a fact about the day's shape, not something the user did wrong.
  private var blockedBadge: some View {
    LorvexChip(
      TaskDisplayText.blocked,
      systemImage: "lock.fill",
      tint: LorvexDesign.Palette.blocked
    )
  }

  /// What the row shows beyond the task's own fields, for VoiceOver, in the
  /// row's order: the search excerpt, host chips, the blocked badge, the
  /// hand-off marker, the owning list, and the day a hidden task comes back.
  private var accessibilityDetails: [String] {
    var details = [searchMatch?.additionalTaskDetail].compactMap { $0 }
    details.append(contentsOf: chips.map(\.title))
    if isBlocked { details.append(TaskDisplayText.blocked) }
    if let delegation = LorvexTaskDelegationMarker(task: task) {
      details.append(TaskDisplayText.delegation(delegation))
    }
    if let owningList { details.append(owningList.name) }
    if let hiddenLabel = task.hiddenUntilShortLabel(timeZone: productTimeZone) {
      details.append(TaskDisplayText.hiddenUntil(hiddenLabel))
    }
    return details
  }

  @Environment(\.lorvexTaskRowDay) private var rowDay

  /// Drop a redundant estimate when a saved range already gives its
  /// duration. Keep a different estimate. Today owns its live time label.
  private var calmMetadata: [String] {
    var parts: [String] = []
    if timeLabel == nil, let minutes = task.estimatedMinutes, minutes != task.plannedTime?.count {
      parts.append(LorvexDurationFormat.minutes(minutes))
    }
    parts.append(contentsOf: task.metadataTags(limit: Self.tagLimit, excluding: searchMatch))
    return parts
  }

  /// Keep the schedule and deadline near the verb. Only estimates and tags
  /// may drop whole. A narrow inspector must never elide a date or a hand-off.
  @ViewBuilder
  private func metadataLine(plan: LorvexTaskRowPlan?) -> some View {
    let delegation = LorvexTaskDelegationMarker(task: task)
    let dueLabel =
      plan == nil
      ? task.cachedDueRelativeLabel(timeZone: productTimeZone).map(LorvexTaskRowPlan.dueLabel) : nil
    let hiddenLabel = task.hiddenUntilShortLabel(timeZone: productTimeZone)
    let calm = calmMetadata
    let repeats = task.recurrence != nil
    let hasSchedule =
      delegation != nil || timeLabel != nil || plan != nil
      || hiddenLabel != nil || dueLabel != nil || repeats
    if hasSchedule || !calm.isEmpty {
      TaskMetadataLayout(spacing: LorvexDesign.Spacing.m) {
        if hasSchedule {
          LorvexFlowLayout(spacing: LorvexDesign.Spacing.m, lineSpacing: LorvexDesign.Spacing.xs) {
            if let delegation { delegationMarker(delegation) }
            if let plan { LorvexTaskRowPlanLine(plan).labels }
            if let timeLabel {
              HStack(spacing: LorvexDesign.Spacing.xs) {
                Image(systemName: "clock").accessibilityHidden(true)
                Text(timeLabel).monospacedDigit()
              }
              .foregroundStyle(timeIsRunning ? LorvexDesign.Palette.accent : LorvexDesign.Palette.taskMetadata)
            }
            if let hiddenLabel {
              HStack(spacing: LorvexDesign.Spacing.xs) {
                Image(systemName: "eye.slash").accessibilityHidden(true)
                Text(TaskDisplayText.hiddenUntil(hiddenLabel)).monospacedDigit()
              }
            }
            if let due = dueLabel {
              let isDueOverdue = task.isOverdue(timeZone: productTimeZone)
              let isDueSoon = !isDueOverdue && task.isDueSoon(timeZone: productTimeZone)
              HStack(spacing: LorvexDesign.Spacing.xs) {
                Image(systemName: isDueOverdue ? "clock.badge.exclamationmark" : "calendar")
                  .accessibilityHidden(true)
                Text(due).monospacedDigit()
              }
              .foregroundStyle(
                isDueOverdue
                  ? AnyShapeStyle(LorvexDesign.Palette.textTint(LorvexDesign.Palette.overdue))
                  : isDueSoon
                    ? AnyShapeStyle(LorvexDesign.Palette.textTint(LorvexDesign.Palette.dueSoon))
                    : AnyShapeStyle(LorvexDesign.Palette.taskMetadata))
            }
            if repeats {
              Image(systemName: "repeat").foregroundStyle(.secondary).accessibilityHidden(true)
            }
          }
        }
        if !calm.isEmpty {
          LorvexWholeLabelsLine(calm, leadingSeparator: false, spacing: LorvexDesign.Spacing.sm)
        }
      }
      .font(LorvexDesign.Typography.secondaryText)
      .foregroundStyle(LorvexDesign.Palette.taskMetadata)
    }
  }

  /// The hand-off marker: the sparkles glyph and its words, neutral while the
  /// assistant holds the task and in the accent once it replied. It keeps its
  /// own place even when the schedule wraps.
  private func delegationMarker(_ marker: LorvexTaskDelegationMarker) -> some View {
    HStack(spacing: LorvexDesign.Spacing.xs) {
      Image(systemName: LorvexTaskDelegationMarker.systemImage).accessibilityHidden(true)
      Text(TaskDisplayText.delegation(marker))
    }
    .foregroundStyle(marker.tint)
    .fixedSize(horizontal: false, vertical: true)
    .accessibilityIdentifier("task.row.delegation")
  }
}

/// A task's owning-list label for ``LorvexTaskRow``: the list
/// name plus its icon (SF Symbol or emoji, rendered by ``LorvexListIconView``)
/// and accent tint.
struct TaskRowListLabel: Equatable {
  let name: String
  let icon: String?
  let tint: Color
}

/// Store-bound `LorvexTaskRow`: the single task row used by every list surface.
/// Wires the leading circle to `toggleTaskCompletion` (so checking off never
/// changes the selection) once, so hosts only pass `store` and `task` and layer
/// on their own `.tag` / `.contextMenu` / drop targets.
struct TaskRowItem: View {
  @Bindable var store: AppStore
  let task: LorvexTask
  /// See ``LorvexTaskRow/isBlocked``.
  var isBlocked: Bool = false
  /// Show the task's owning list in the row metadata — set on cross-list surfaces
  /// (Tasks, Today); left off where the surface is a single list.
  var showsOwningList: Bool = false
  /// See ``LorvexTaskRow/timeLabel``.
  var timeLabel: String? = nil
  /// See ``LorvexTaskRow/timeIsRunning``.
  var timeIsRunning: Bool = false
  /// See ``LorvexTaskRow/chips``.
  var chips: [LorvexTaskRowChip] = []
  /// The search the list is filtered by. The row quotes the part of the task
  /// the title does not show when it holds a term of this query; empty outside a
  /// search.
  var searchQuery: String = ""
  /// See ``LorvexTaskRow/dragPayload``.
  var dragPayload: (() -> LorvexTaskRef)? = nil
  /// See ``LorvexTaskRow/dragCount``.
  var dragCount: Int = 1
  /// See ``TaskReadingLayout/actionsWidth``.
  var actionsWidth: CGFloat = 0
  /// See ``TaskReadingLayout/contextInset``.
  var contextInset: CGFloat = 0
  @Environment(\.undoManager) private var undoManager

  var showsSelectionBackground = true

  private var isSelected: Bool { store.selectedTaskID == task.id }

  /// Resolve the task's owning list to a row label, when the surface asks for it.
  private var owningListLabel: TaskRowListLabel? {
    guard let id = task.listID, let list = store.taskRowList(id), showsOwningList || list.isArchived
    else { return nil }
    return TaskRowListLabel(
      name: list.name, icon: list.icon, tint: Color(lorvexHex: list.color) ?? .secondary)
  }

  var body: some View {
    LorvexTaskRow(
      task: task, isSelected: isSelected, showsSelectionBackground: showsSelectionBackground,
      isBlocked: isBlocked,
      owningList: owningListLabel, timeLabel: timeLabel, timeIsRunning: timeIsRunning,
      chips: chips,
      searchQuery: searchQuery,
      searchMatch: task.rowSearchMatch(for: searchQuery, tagLimit: LorvexTaskRow.tagLimit),
      dragPayload: dragPayload, dragCount: dragCount,
      actionsWidth: actionsWidth, contextInset: contextInset
    ) {
      Task { await store.toggleTaskCompletion(task, undoManager: undoManager) }
    }
  }
}

/// One or two children. The schedule wraps first, then estimates and tags
/// can use what remains. With no schedule the labels have the full width.
/// Avoid probing every shorter ViewThatFits candidate at zero width when
/// the full set fits.
struct TaskMetadataLayout: Layout {
  let spacing: CGFloat

  func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout Void) -> CGSize {
    guard let first = subviews.first else { return .zero }
    let lead = first.sizeThatFits(.init(width: proposal.width, height: nil))
    guard subviews.count > 1 else { return lead }
    let tail = subviews[1].sizeThatFits(remainder(of: proposal.width, after: lead.width))
    guard tail.width > 0 else { return lead }
    return CGSize(width: lead.width + spacing + tail.width, height: max(lead.height, tail.height))
  }

  func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout Void) {
    guard let first = subviews.first else { return }
    let offer = ProposedViewSize(width: bounds.width, height: nil)
    first.place(at: bounds.origin, proposal: offer)
    guard subviews.count > 1 else { return }
    let width = first.sizeThatFits(offer).width
    subviews[1].place(
      at: CGPoint(x: bounds.minX + width + spacing, y: bounds.minY),
      proposal: remainder(of: bounds.width, after: width))
  }

  private func remainder(of width: CGFloat?, after lead: CGFloat) -> ProposedViewSize {
    .init(width: width.map { max(0, $0 - lead - spacing) }, height: nil)
  }
}

extension Text {
  /// Titles already use an emphasized face. Mark the original characters
  /// without changing the row's VoiceOver label or normal scrolling path.
  init(taskTitle: String, matching query: String) {
    guard !query.isEmpty else {
      self.init(userContent: taskTitle)
      return
    }
    self.init(userContent: Self.highlightedTaskTitle(taskTitle, matching: query))
  }

  static func highlightedTaskTitle(_ title: String, matching query: String) -> AttributedString {
    var text = title.highlightingSearchTerms(query)
    for run in text.runs where run.inlinePresentationIntent == .stronglyEmphasized {
      text[run.range].backgroundColor = LorvexDesign.Palette.searchHighlight
    }
    return text
  }
}
