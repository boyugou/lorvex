import LorvexCore
import SwiftUI

/// The unified mobile task row — calm and scannable, and aligned with the
/// macOS `LorvexTaskRow`:
///
/// - a leading completion circle tinted by priority (P1 red, P2 orange, P3 quiet),
///   its glyph carrying status (open / done / cancelled / someday);
/// - the title at body size, struck through outside dedicated completion history, on up
///   to three lines at larger sizes and unlimited at accessibility sizes;
/// - the facts line every surface shares (``LorvexTaskFactsLine``), only when
///   there is something to say.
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
  /// See ``MobileTaskRowContent/pushedLabel``.
  var pushedLabel: String? = nil
  /// See ``MobileTaskRowContent/searchMatch``.
  var searchMatch: LorvexTaskSearchMatch? = nil
  var searchQuery = ""
  var listName: String? = nil
  /// See ``MobileTaskRowContent/timeZone``.
  var timeZone: TimeZone = .autoupdatingCurrent
  var rowDay: String? = nil
  var clock: MobileAgendaClock? = nil
  var isFeatured = false

  var body: some View {
    let content = MobileTaskRowContent(
      task: task, isBlocked: isBlocked, showsLeadingCircle: showsLeadingCircle,
      timeLabel: timeLabel, timeIsRunning: timeIsRunning, pushedLabel: pushedLabel,
      searchMatch: searchMatch, searchQuery: searchQuery, listName: listName,
      timeZone: timeZone, rowDay: rowDay, clock: clock, isFeatured: isFeatured)
    MobileRowLink(value: .task(task.id)) { content.equatable() }
      .draggable(LorvexTaskRef(id: task.id, title: task.title))
      .lorvexRowHoverEffect()
      .accessibilityElement(children: .combine)
      .accessibilityLabel(content.spokenLabel)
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
  /// from the task together with its planned day. Completed shows the time it was checked off.
  var timeLabel: String? = nil
  /// The time is running now, so `timeLabel` reads "Until 12:30 PM" and is
  /// drawn in the accent color.
  var timeIsRunning: Bool = false
  /// "Pushed 3 times", for a task Today says has been put off often.
  var pushedLabel: String? = nil
  /// Why the task is in a search result when its title does not show the match
  /// (``LorvexTask/rowSearchMatch(for:tagLimit:)``), quoted under the
  /// title. `nil` outside a search and for a task whose title explains it.
  var searchMatch: LorvexTaskSearchMatch? = nil
  var searchQuery = ""
  var listName: String? = nil
  /// The zone the due facts count days in: the product time zone the host
  /// reads from the environment (`lorvexProductTimeZone`), so they agree with
  /// the lists the product's logical day builds. A stored
  /// value rather than an environment read, so the synthesized equality that
  /// lets the row skip redraws also notices a change of zone.
  var timeZone: TimeZone = .autoupdatingCurrent
  var rowDay: String? = nil
  var clock: MobileAgendaClock? = nil
  var isFeatured = false

  /// Maximum number of tags in optional metadata. Narrow rows may show none.
  nonisolated static let tagLimit = 2

  private var isDone: Bool { task.status == .completed }
  private var isCancelled: Bool { task.status == .cancelled }
  private var isSomeday: Bool { task.status == .someday }
  // In completion history the title is what people came to read.
  private var isInactive: Bool { (isDone && timeLabel == nil) || isCancelled }
  private var isDormant: Bool { isInactive || isSomeday }

  var body: some View {
    HStack(alignment: .top, spacing: LorvexDesign.Spacing.m) {
      if showsLeadingCircle {
        LorvexTaskStatusCircle(task: task)
          .font(.title3)
          .mobileTaskCircleFrame()
          .accessibilityHidden(true)
      }

      reading
        .frame(maxWidth: .infinity, alignment: .leading)
      if let clock { clock }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(.vertical, LorvexDesign.Spacing.xs)
  }

  /// Use the open end of a short title for the list. A time already
  /// occupies that edge in Agenda. Search excerpts and long titles keep
  /// their full measure and the folder stays with the other facts.
  @ViewBuilder private var reading: some View {
    let facts = self.facts
    let labels = self.labels
    let title = Text(userContent: task.title, matching: searchQuery)
      .font(isFeatured ? LorvexDesign.Typography.leadTitle : .body)
      .foregroundStyle(isDormant ? AnyShapeStyle(LorvexDesign.Palette.taskMetadata) : AnyShapeStyle(.primary))
      .strikethrough(isInactive, color: .secondary)
      .modifier(MobileTaskTitleLimit())

    let stacked = VStack(alignment: .leading, spacing: LorvexDesign.Spacing.xs) {
      title
      if let searchMatch { LorvexSearchExcerptLine(match: searchMatch) }
      LorvexTaskFactsLine(facts, labels: labels)
    }
    if clock == nil, searchMatch == nil, let list = facts.first(where: { $0.kind == .list }) {
      ViewThatFits(in: .horizontal) {
        VStack(alignment: .leading, spacing: LorvexDesign.Spacing.xs) {
          HStack(alignment: .firstTextBaseline, spacing: LorvexDesign.Spacing.s) {
            title.fixedSize()
            Spacer(minLength: 0)
            LorvexTaskFactsLine([list]).fixedSize()
          }
          LorvexTaskFactsLine(facts.filter { $0.kind != .list }, labels: labels)
        }
        stacked
      }
    } else {
      stacked
    }
  }

  /// Drop a redundant estimate when a saved range already gives its
  /// duration. Keep a different estimate. Today owns its live time label.
  private var labels: [String] {
    var parts: [String] = []
    if timeLabel == nil, let estimate = LorvexTaskFieldChoices.estimateLabel(task) {
      parts.append(estimate)
    }
    for tag in task.metadataTags(limit: Self.tagLimit, excluding: searchMatch) {
      // The folder already names a matching tag in a mixed collection.
      // Keep a search hit identifiable even when it matches the list.
      if searchQuery.isEmpty, let listName, tag.localizedCaseInsensitiveCompare(listName) == .orderedSame { continue }
      parts.append((searchQuery.isEmpty && listName == nil) || tag.hasPrefix("#") ? tag : "#" + tag)
    }
    return parts
  }

  private var facts: [LorvexTaskFact] {
    let plan =
      clock != nil
      ? nil
      : LorvexTaskRowPlan(
        task, timeZone: timeZone, dayInHeading: rowDay, timeAlreadyShown: timeLabel != nil)
    return LorvexTaskFact.row(
      task, plan: plan, words: MobileTaskDisplayText.facts, isBlocked: isBlocked,
      timeLabel: timeLabel, timeIsRunning: timeIsRunning, pushedLabel: pushedLabel, list: listName,
      dayInHeading: rowDay, isFeatured: isFeatured, timeZone: timeZone)
  }

  /// The row as VoiceOver reads it, with the priority and a passed deadline
  /// that sighted readers get from a color.
  var spokenLabel: String {
    taskAccessibilityLabel(
      task, timeLabel: timeLabel,
      details: [listName, searchMatch?.additionalTaskDetail, pushedLabel].compactMap { $0 }
        + (isBlocked ? [MobileTaskDisplayText.blocked] : [])
        + Self.delegationDetails(for: task)
        + [task.hiddenUntilShortLabel(timeZone: timeZone).map(MobileTaskDisplayText.hiddenUntil)].compactMap { $0 },
      timeZone: timeZone, isFeatured: isFeatured)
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
  /// See ``MobileTaskRowContent/pushedLabel``.
  var pushedLabel: String? = nil
  /// The search the list is filtered by; empty outside a search. See
  /// ``LorvexTask/mobileSearchMatch(for:)``.
  var searchQuery = ""
  var listName: String? = nil
  var clock: MobileAgendaClock? = nil
  @Environment(\.lorvexFeaturedTask) private var isFeatured
  @Environment(\.lorvexTaskRowDay) private var rowDay
  @Environment(\.lorvexProductTimeZone) private var productTimeZone

  var body: some View {
    HStack(alignment: .top, spacing: LorvexDesign.Spacing.m) {
      MobileTaskCompletionCircle(
        task: task, isMutating: isMutating, complete: actions.complete,
        reopen: task.status == .completed ? actions.reopen : nil, listName: listName)
      // `MobileTaskRow` is itself a `NavigationLink(value: .task(id))`; it pushes
      // the detail onto the active stack (`routePath` / `tasksRoutePath`). It
      // must NOT carry a competing tap gesture — a `simultaneousGesture`
      // `TapGesture` races the link's own recognizer and intermittently
      // swallows the activation, so taps only sometimes open the detail. The
      // iPad split view uses a separate button to select its detail.
      MobileTaskRow(
        task: task, isBlocked: isBlocked, showsLeadingCircle: false, timeLabel: timeLabel,
        timeIsRunning: timeIsRunning, pushedLabel: pushedLabel,
        searchMatch: task.mobileSearchMatch(for: searchQuery), searchQuery: searchQuery, listName: listName,
        timeZone: productTimeZone, rowDay: rowDay, clock: clock, isFeatured: isFeatured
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
/// area — the rest of the row still navigates or selects. A resolved task's
/// circle reopens it where the host passes `reopen`, and is inert elsewhere.
/// Shared by the compact row, the iPad workspace row and the task's own page,
/// so all give the same completion moment.
struct MobileTaskCompletionCircle: View {
  let task: LorvexTask
  let isMutating: Bool
  let complete: () async -> Void
  var reopen: (() async -> Void)? = nil
  var listName: String? = nil
  var font: Font = .title3
  /// Drives the tap-to-complete animation: the circle springs to a filled check
  /// and pops before the row actually resolves and leaves the list.
  @State private var isCompleting = false

  var body: some View {
    Button(action: act) {
      LorvexTaskStatusCircle(task: task, isCompleting: isCompleting)
        .font(font)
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
    .disabled(isMutating || (task.status.isResolved && reopen == nil))
    .lorvexSensoryFeedback(.success, trigger: isCompleting) { _, now in now }
    .accessibilityLabel(actionLabel)
    .accessibilityIdentifier("mobile.task.complete.\(task.id)")
  }

  private var actionLabel: String {
    let canReopen = reopen != nil && task.status.isResolved
    let action = canReopen ? MobileTodayDoneRow.reopenLabel(for: task) : Self.spokenLabel(for: task)
    guard let listName, canReopen || !task.status.isResolved else { return action }
    return [action, listName].joined(separator: ", ")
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

  private func act() {
    guard !isMutating, !isCompleting else { return }
    if task.status.isResolved {
      if let reopen { Task { await reopen() } }
      return
    }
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
