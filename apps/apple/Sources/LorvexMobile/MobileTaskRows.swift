import LorvexCore
import SwiftUI

/// The unified mobile task row — calm and scannable, and aligned with the
/// macOS `LorvexTaskRow`:
///
/// - a leading completion circle tinted by priority (P1 red, P2 orange, P3 quiet),
///   its glyph carrying status (open / done / cancelled / someday);
/// - the title at body size, struck through and dimmed once resolved, on up
///   to three lines at larger sizes and unlimited at accessibility sizes;
/// - chips for state that explains the row: Started, Blocked, and whatever the
///   host adds ("Until 3:00 PM", "Pushed 4 times");
/// - the metadata (``MobileTaskMetadataLine``) — the hand-off marker while the
///   assistant holds the task or has replied (``LorvexTaskDelegationMarker``),
///   the task's time today when the host supplies it, the due date (red when
///   overdue), a repeat glyph,
///   then estimate and tags. Essential facts wrap as units. Tags drop whole
///   in tight spaces except at accessibility text sizes. Rendered
///   only when there's something to say.
///
/// Priority is carried by the circle's tint (and, with Differentiate Without
/// Color on, by a mark inside the ring) and status by its glyph, so the row
/// needs no redundant "p1" / "Open" text. The row opens the task without a
/// trailing disclosure chevron: a task row is plainly tappable, and the
/// chevron would only crowd the title.
struct MobileTaskRow: View, Equatable {
  let task: LorvexTask
  /// See ``MobileTaskRowContent/isBlocked``.
  var isBlocked: Bool = false
  /// Hidden when the parent renders its own tappable completion circle alongside.
  var showsLeadingCircle: Bool = true
  /// See ``MobileTaskRowContent/timeLabel``.
  var timeLabel: String? = nil
  /// See ``MobileTaskRowContent/timeIsRunning``.
  var timeIsRunning: Bool = false
  /// See ``MobileTaskRowContent/chips``.
  var chips: [LorvexTaskRowChip] = []
  /// See ``MobileTaskRowContent/searchMatch``.
  var searchMatch: LorvexTaskSearchMatch? = nil
  var searchQuery = ""
  var searchList: String? = nil
  /// See ``MobileTaskRowContent/timeZone``.
  var timeZone: TimeZone = .autoupdatingCurrent
  var rowDay: String? = nil
  var isFeatured = false

  var body: some View {
    NavigationLink(value: MobileRoute.task(task.id)) {
      MobileTaskRowContent(
        task: task, isBlocked: isBlocked, showsLeadingCircle: showsLeadingCircle,
        timeLabel: timeLabel, timeIsRunning: timeIsRunning, chips: chips,
        searchMatch: searchMatch, searchQuery: searchQuery, searchList: searchList,
        timeZone: timeZone, rowDay: rowDay, isFeatured: isFeatured
      )
      .equatable()
    }
    .navigationLinkIndicatorVisibility(.hidden)
    .draggable(LorvexTaskRef(id: task.id, title: task.title))
    .lorvexRowHoverEffect()
    .accessibilityElement(children: .combine)
    .accessibilityLabel(
      taskAccessibilityLabel(
        task, timeLabel: timeLabel,
        details: [searchList, searchMatch?.additionalTaskDetail].compactMap { $0 } + chips.map(\.title)
          + (isBlocked ? [MobileTaskDisplayText.blocked] : [])
          + MobileTaskRowContent.delegationDetails(for: task),
        timeZone: timeZone)
    )
    .accessibilityIdentifier("mobile.task.row.\(task.id)")
  }
}

private struct MobileTaskTitleLimit: ViewModifier {
  @Environment(\.dynamicTypeSize) private var size

  func body(content: Content) -> some View {
    content.lineLimit(size.isAccessibilitySize ? nil : (size >= .xxLarge ? 3 : 2))
  }
}

struct MobileTaskRowContent: View, Equatable {
  let task: LorvexTask
  /// Mark the task as waiting on a dependency. Supplied by the host rather than
  /// derived here: whether a task is blocked depends on the *other* rows'
  /// statuses, which a single row cannot see. The row stays fully interactive —
  /// the answer to a blocked task is usually to open it or push it out.
  var isBlocked: Bool = false
  /// Hidden when a leading batch-selection checkbox takes the slot instead.
  var showsLeadingCircle: Bool = true
  /// The task's time today ("10:55 AM – 11:55 AM"), leading the metadata line.
  /// Only Today supplies a live label. Other lists read the saved time
  /// from the task together with its planned day.
  var timeLabel: String? = nil
  /// The time is running now, so `timeLabel` reads "Until 12:30 PM" and is
  /// drawn in the accent color.
  var timeIsRunning: Bool = false
  /// Status chips the host supplies ("Until 3:00 PM", "Pushed 4 times"), drawn
  /// beside the Started and Blocked badges. Display only.
  var chips: [LorvexTaskRowChip] = []
  /// Why the task is in a search result when its title does not show the match
  /// (``LorvexTask/rowSearchMatch(for:tagLimit:)``), quoted under the
  /// title. `nil` outside a search and for a task whose title explains it.
  var searchMatch: LorvexTaskSearchMatch? = nil
  var searchQuery = ""
  var searchList: String? = nil
  /// The zone the due facts count days in: the product time zone the host
  /// reads from the environment (`lorvexProductTimeZone`), so they agree with
  /// the lists the product's logical day builds. A stored
  /// value rather than an environment read, so the synthesized equality that
  /// lets the row skip redraws also notices a change of zone.
  var timeZone: TimeZone = .autoupdatingCurrent
  var rowDay: String? = nil
  var isFeatured = false

  /// Maximum number of tags in optional metadata. Narrow rows may show none.
  nonisolated static let tagLimit = 2

  private var isDone: Bool { task.status == .completed }
  private var isCancelled: Bool { task.status == .cancelled }
  private var isSomeday: Bool { task.status == .someday }
  private var isInProgress: Bool { task.status == .inProgress }
  private var isInactive: Bool { isDone || isCancelled }
  private var isDormant: Bool { isInactive || isSomeday }

  var body: some View {
    HStack(alignment: .top, spacing: LorvexDesign.Spacing.m) {
      if showsLeadingCircle {
        LorvexTaskStatusCircle(task: task)
          .font(.title3)
          .mobileTaskCircleFrame()
          .accessibilityHidden(true)
      }

      VStack(alignment: .leading, spacing: LorvexDesign.Spacing.xs) {
        Text(userContent: task.title, matching: searchQuery)
          .font(isFeatured ? LorvexDesign.Typography.leadTitle : .body)
          .foregroundStyle(isDormant ? AnyShapeStyle(LorvexDesign.Palette.taskMetadata) : AnyShapeStyle(.primary))
          .strikethrough(isInactive, color: .secondary)
          .modifier(MobileTaskTitleLimit())
        if let searchMatch { LorvexSearchExcerptLine(match: searchMatch) }
        if isInProgress || isBlocked || !chips.isEmpty {
          LorvexFlowLayout(spacing: LorvexDesign.Spacing.xs, lineSpacing: LorvexDesign.Spacing.xs) {
            ForEach(chips) { chip in
              chipBadge(chip)
            }
            if isInProgress { inProgressBadge }
            if isBlocked { blockedBadge }
          }
        }
        metadataLine
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(.vertical, LorvexDesign.Spacing.xs)
  }

  /// A host's status chip, in the same capsule as the status badges.
  private func chipBadge(_ chip: LorvexTaskRowChip) -> some View {
    HStack(spacing: LorvexDesign.Spacing.xxs) {
      if let systemImage = chip.systemImage {
        Image(systemName: systemImage).imageScale(.small).accessibilityHidden(true)
      }
      Text(chip.title)
    }
    .font(.caption2.weight(.medium))
    .foregroundStyle(chip.tint)
    .padding(.horizontal, LorvexDesign.Spacing.sm)
    .padding(.vertical, LorvexDesign.Spacing.xxs)
    .background(chip.tint.opacity(0.14), in: Capsule())
    .accessibilityElement(children: .combine)
    .accessibilityIdentifier("mobile.task.row.chip.\(chip.id)")
  }

  /// A small accent capsule marking a started task, the "Started" the macOS
  /// row, the widgets, and the watch show.
  private var inProgressBadge: some View {
    HStack(spacing: LorvexDesign.Spacing.xxs) {
      Image(systemName: "play.fill").imageScale(.small).accessibilityHidden(true)
      Text(
        String(
          localized: "task.row.started", defaultValue: "Started", table: "Localizable",
          bundle: MobileL10n.bundle))
    }
    .font(.caption2)
    .foregroundStyle(.tint)
    .padding(.horizontal, LorvexDesign.Spacing.sm)
    .padding(.vertical, LorvexDesign.Spacing.xxs)
    .background(Color.accentColor.opacity(0.14), in: Capsule())
    .accessibilityElement(children: .combine)
  }

  /// A muted capsule marking a task whose dependencies are still open. Quieter
  /// than ``inProgressBadge`` and not tinted like an error: being blocked is a
  /// fact about the day's shape, not something the user did wrong.
  private var blockedBadge: some View {
    HStack(spacing: LorvexDesign.Spacing.xxs) {
      Image(systemName: "lock.fill").imageScale(.small).accessibilityHidden(true)
      Text(MobileTaskDisplayText.blocked)
    }
    .font(.caption2)
    .foregroundStyle(LorvexDesign.Palette.taskMetadata)
    .padding(.horizontal, LorvexDesign.Spacing.sm)
    .padding(.vertical, LorvexDesign.Spacing.xxs)
    .background(Color.secondary.opacity(0.12), in: Capsule())
    .accessibilityElement(children: .combine)
  }

  /// Drop a redundant estimate when a saved range already gives its
  /// duration. Keep a different estimate. Today owns its live time label.
  private var calmMetadata: [String] {
    var parts: [String] = []
    if timeLabel == nil, let minutes = task.estimatedMinutes, minutes != task.plannedTime?.count {
      parts.append(LorvexDurationFormat.minutes(minutes))
    }
    for tag in task.metadataTags(limit: Self.tagLimit, excluding: searchMatch) {
      // In a mixed search result a bare tag can look like a list name.
      parts.append(searchQuery.isEmpty || tag.hasPrefix("#") ? tag : "#" + tag)
    }
    return parts
  }

  @ViewBuilder
  private var metadataLine: some View {
    let plan = LorvexTaskRowPlan(
      task, timeZone: timeZone, dayInHeading: rowDay,
      timeAlreadyShown: timeLabel != nil)
    if let plan { LorvexTaskRowPlanLine(plan) }
    let delegation = LorvexTaskDelegationMarker(task: task)
    let dueLabel =
      plan == nil
      ? task.cachedDueRelativeLabel(timeZone: timeZone).map(LorvexTaskRowPlan.dueLabel) : nil
    let calm = calmMetadata
    if delegation != nil || timeLabel != nil || dueLabel != nil || task.recurrence != nil
      || searchList != nil || !calm.isEmpty
    {
      MobileTaskMetadataLine(
        delegation: delegation, timeLabel: timeLabel, timeIsRunning: timeIsRunning,
        dueLabel: dueLabel, isOverdue: task.isOverdue(timeZone: timeZone),
        isDueSoon: task.isDueSoon(timeZone: timeZone), repeats: task.recurrence != nil,
        calmLabels: calm, searchList: searchList)
    }
  }

  /// The hand-off marker's words for VoiceOver, when the row shows one.
  nonisolated static func delegationDetails(for task: LorvexTask) -> [String] {
    LorvexTaskDelegationMarker(task: task).map { [MobileTaskDisplayText.delegation($0)] } ?? []
  }
}

extension LorvexTask {
  /// The excerpt a mobile row quotes under the title for `query`, or `nil`
  /// outside a search or when the title already explains the match.
  func mobileSearchMatch(for query: String) -> LorvexTaskSearchMatch? {
    rowSearchMatch(for: query, tagLimit: MobileTaskRowContent.tagLimit)
  }
}

/// A task row with its actions: the completion circle, the row that opens
/// the task, and the shared swipe actions and context menu
/// (``MobileTaskRowActions``).
struct MobileActionTaskRow: View {
  let task: LorvexTask
  /// See ``MobileTaskRowContent/isBlocked``.
  var isBlocked: Bool = false
  let isMutating: Bool
  let actions: MobileTaskRowActions
  /// See ``MobileTaskRowContent/timeLabel``.
  var timeLabel: String? = nil
  /// See ``MobileTaskRowContent/timeIsRunning``.
  var timeIsRunning: Bool = false
  /// See ``MobileTaskRowContent/chips``.
  var chips: [LorvexTaskRowChip] = []
  /// The search the list is filtered by; empty outside a search. See
  /// ``LorvexTask/mobileSearchMatch(for:)``.
  var searchQuery = ""
  var searchList: String? = nil
  @Environment(\.lorvexFeaturedTask) private var isFeatured
  @Environment(\.lorvexTaskRowDay) private var rowDay
  @Environment(\.lorvexProductTimeZone) private var productTimeZone

  var body: some View {
    HStack(alignment: .top, spacing: LorvexDesign.Spacing.m) {
      MobileTaskCompletionCircle(task: task, isMutating: isMutating, complete: actions.complete)
      // `MobileTaskRow` is itself a `NavigationLink(value: .task(id))`; it pushes
      // the detail onto the active stack (`routePath` / `tasksRoutePath`). It
      // must NOT carry a competing tap gesture — a `simultaneousGesture`
      // `TapGesture` races the link's own recognizer and intermittently
      // swallows the activation, so taps only sometimes open the detail. The
      // regular/iPad split view syncs `selectedTaskID` through its own
      // `List(selection:)` row instead.
      MobileTaskRow(
        task: task, isBlocked: isBlocked, showsLeadingCircle: false, timeLabel: timeLabel,
        timeIsRunning: timeIsRunning, chips: chips,
        searchMatch: task.mobileSearchMatch(for: searchQuery), searchQuery: searchQuery, searchList: searchList,
        timeZone: productTimeZone, rowDay: rowDay, isFeatured: isFeatured
      )
      .equatable()
    }
    // Long-press (iPhone) / right-click (iPad pointer) context menu mirrors the
    // swipe actions — the standard iOS/iPadOS row idiom, which swipe alone
    // doesn't satisfy for pointer users.
    .taskRowActions(
      task: task, actions: actions, isMutating: isMutating, isBatchSelecting: false,
      isHeldUp: isBlocked)
  }
}

/// The leading priority/status circle rendered as a real checkbox: tapping it
/// completes an open task with a symbol cross-fade to a filled check, a spring
/// pop, and a success haptic, letting that land (300 ms) before the task
/// resolves and the row leaves the list. Borderless so it owns only its own hit
/// area — the rest of the row still navigates or selects. Disabled once the task
/// is resolved. Shared by the compact action row and the regular/iPad workspace
/// row so both give the same completion moment.
struct MobileTaskCompletionCircle: View {
  let task: LorvexTask
  let isMutating: Bool
  let complete: () async -> Void
  /// Drives the tap-to-complete animation: the circle springs to a filled check
  /// and pops before the row actually resolves and leaves the list.
  @State private var isCompleting = false

  var body: some View {
    Button(action: triggerComplete) {
      LorvexTaskStatusCircle(task: task, isCompleting: isCompleting)
        .font(.title3)
        .contentTransition(.symbolEffect(.replace))
        .reduceMotionBounce(value: isCompleting)
        .reduceMotionPop(isActive: isCompleting)
        .mobileTaskCircleFrame()
        .padding(MobileTaskCircleFrame.tapOutset)
        .contentShape(Rectangle())
        .padding(.top, LorvexDesign.Spacing.xs)
    }
    .buttonStyle(.borderless)
    .padding(-MobileTaskCircleFrame.tapOutset)
    .disabled(isMutating || task.status.isResolved)
    .lorvexSensoryFeedback(.success, trigger: isCompleting) { _, now in now }
    .accessibilityLabel(Self.spokenLabel(for: task))
    .accessibilityIdentifier("mobile.task.complete.\(task.id)")
  }

  /// The circle to VoiceOver: the Complete action, naming the task, while the
  /// task can still be completed, else the state its glyph shows. A list of
  /// circles read one after another says which task each completes.
  static func spokenLabel(for task: LorvexTask) -> String {
    switch task.status {
    case .completed:
      String(
        localized: "task.row.completed.a11y", defaultValue: "Completed", table: "Localizable",
        bundle: MobileL10n.bundle)
    case .cancelled:
      LorvexTask.Status.cancelled.localizedName
    case .open, .inProgress, .someday:
      String(
        format: String(
          localized: "task.row.complete.named.a11y", defaultValue: "Complete %@",
          table: "Localizable", bundle: MobileL10n.bundle), task.title)
    }
  }

  private func triggerComplete() {
    guard !task.status.isResolved, !isMutating, !isCompleting else { return }
    lorvexAnimated(LorvexDesign.Motion.pop) {
      isCompleting = true
    }
    Task {
      // Let the fill + pop land before the task resolves and the row leaves.
      try? await Task.sleep(for: .milliseconds(300))
      await complete()
      isCompleting = false
    }
  }
}
