import LorvexCore
import SwiftUI

/// Today's calendar events and timed tasks in one reading order, for the
/// schedule pane beside Today on iPad and the schedule sheet on iPhone — the
/// same timeline the macOS pane draws. Each row is a time and a title, nothing
/// more: a task leads with its completion circle, and a finished task keeps its
/// place with its circle filled, so the day reads as it ran; a calendar event
/// leads with a thin bar in its calendar's color and carries no circle,
/// because it is not the user's to finish. The finished rows that open the day
/// collapse behind "N earlier" (``LorvexTodayTimeline/earlierFold(_:)``); a
/// row the clock has cleared fades its marker and quiets its title, so its
/// words stay legible. Running work and the meeting identified as current
/// in Today's summary share the same emphasis.
/// These are list rows: the caller's `List` owns the scrolling, insets, and
/// separators.
struct MobileTodayScheduleTimelineSection: View {
  @Bindable var store: MobileStore
  let items: [LorvexTodayTimelineItem]
  var openTask: (LorvexTask) -> Void = { _ in }
  var openEvent: (CalendarTimelineEvent) -> Void = { _ in }
  @State private var showsPast = false

  /// How far a task's completion circle reaches past its glyph on every side,
  /// so the tap target is thumb-sized while the marker column keeps its width.
  private static let completionTapOutset: CGFloat = 12

  /// The rows on screen, in order: the folded rows only once unfolded.
  nonisolated static func visibleItems(
    of items: [LorvexTodayTimelineItem], showsPast: Bool
  ) -> [LorvexTodayTimelineItem] {
    guard !showsPast else { return items }
    let fold = LorvexTodayTimeline.earlierFold(items)
    return Array(items[..<fold.lowerBound] + items[fold.upperBound...])
  }

  // Match the summary through overnight meetings, overlapping events and
  // repeated clock hours. Compute the lead once for the entire timeline.
  nonisolated static func currentEventID(in items: [LorvexTodayTimelineItem]) -> String? {
    guard let appointment = MobileTodayAppointment.firstGlance(in: items), appointment.phase == .now else {
      return nil
    }
    return appointment.event.id
  }

  var body: some View {
    let currentID = Self.currentEventID(in: items)
    let fold = LorvexTodayTimeline.earlierFold(items)
    rows(items[..<fold.lowerBound], currentID: currentID)
    if !fold.isEmpty {
      pastToggle(count: fold.count)
      if showsPast {
        rows(items[fold], currentID: currentID)
      }
    }
    rows(items[fold.upperBound...], currentID: currentID)
  }

  private func rows(_ slice: ArraySlice<LorvexTodayTimelineItem>, currentID: String?) -> some View {
    ForEach(slice) { item in
      row(for: item, currentID: currentID)
    }
  }

  @ViewBuilder
  private func row(for item: LorvexTodayTimelineItem, currentID: String?) -> some View {
    switch item.kind {
    case .task(let task):
      let isDone = task.status == .completed
      let handoff = ScheduleHandoff(task: task, label: MobileTaskDisplayText.delegation)
      let isCurrent = !isDone && handoff?.marker != .withAssistant && isRunning(item)
      let isBlocked = store.snapshot.blockedTaskIDs.contains(task.id)
      LorvexTimelineRow(
        time: item.timeLabel, title: task.title,
        duration: duration(item, task: task),
        isCurrent: isCurrent,
        isQuiet: isDone || isBlocked,
        isPast: item.isPast, handoff: handoff
      ) {
        Button {
          Task { await store.toggleTaskCompletion(task) }
        } label: {
          Image(systemName: isDone ? "checkmark.circle.fill" : "circle")
            .foregroundStyle(
              isDone ? AnyShapeStyle(LorvexDesign.Palette.done) : AnyShapeStyle(.secondary)
            )
            .padding(Self.completionTapOutset)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(-Self.completionTapOutset)
        .disabled(store.taskIsMutating(task.id))
        .accessibilityHidden(true)
      }
      .contentShape(Rectangle())
      .onTapGesture { openTask(task) }
      // One VoiceOver element per row, as on a task row: the value says what
      // the circle, the tint, and a quiet title show; the default action
      // opens the task; the circle's completion is a named action.
      .accessibilityValue(
        Self.accessibilityState(isDone: isDone, isCurrent: isCurrent, isBlocked: isBlocked)
      )
      .accessibilityAddTraits(.isButton)
      .accessibilityAction { openTask(task) }
      .accessibilityAction(named: Text(MobileTaskActionCopy.completionToggle(isDone: isDone))) {
        Task { await store.toggleTaskCompletion(task) }
      }
      .accessibilityIdentifier("today.schedule.task.\(task.id)")
    case .event(let event):
      let isCurrent = event.id == currentID
      // One day of an event that runs past midnight shows that day's time (its
      // start, or "Until 1:30 AM") and no duration, which would be only the
      // day's share of the event. VoiceOver reads a timed event's whole time
      // and place instead of the row's parts.
      LorvexTimelineRow(
        time: item.timeLabel.isEmpty ? allDayLabel : item.timeLabel, title: event.title,
        duration: item.eventPart == .whole ? duration(item, task: nil) : nil,
        isCurrent: isCurrent, isQuiet: !event.takesTime && !event.allDay, isPast: item.isPast,
        isCombinedEvent: !event.combinedEventCopies.isEmpty
      ) {
        Capsule()
          .fill(LorvexDesign.Palette.eventTint(event.color))
          .frame(width: 3, height: 16)
      }
      .contentShape(Rectangle())
      .onTapGesture { openEvent(event) }
      .accessibilityLabel(Text(verbatim: calendarEventAccessibilityLabel(event)), isEnabled: !event.allDay)
      .accessibilityAddTraits(.isButton)
      .accessibilityValue(Self.accessibilityState(isDone: false, isCurrent: isCurrent, isBlocked: false))
      .accessibilityAction { openEvent(event) }
      .accessibilityIdentifier("today.schedule.event")
    case .now:
      LorvexTimelineNowMarker(
        minutes: item.startMinutes ?? 0,
        label: String(
          localized: "today.schedule.now.a11y", defaultValue: "Current time",
          table: "Localizable", bundle: MobileL10n.bundle))
    }
  }

  /// A task row's state for VoiceOver, in the words the rest of the app uses:
  /// finished, running now, or waiting on another task. Empty for an open
  /// task outside its time.
  nonisolated static func accessibilityState(
    isDone: Bool, isCurrent: Bool, isBlocked: Bool
  ) -> String {
    guard !isDone else { return LorvexTask.Status.completed.localizedName }
    var states: [String] = []
    if isCurrent {
      states.append(
        String(
          localized: "today.schedule.row_now.a11y", defaultValue: "Now", table: "Localizable",
          bundle: MobileL10n.bundle))
    }
    if isBlocked { states.append(MobileTaskDisplayText.blocked) }
    return states.joined(separator: ", ")
  }

  private func isRunning(_ item: LorvexTodayTimelineItem) -> Bool {
    guard let now = store.nowMinutesInProductDay, let start = item.startMinutes,
      let end = item.endMinutes
    else { return false }
    return (start..<end).contains(now)
  }

  private func duration(_ item: LorvexTodayTimelineItem, task: LorvexTask?) -> String? {
    if case .event(let event) = item.kind, let minutes = event.elapsedMinutes {
      return LorvexDurationFormat.minutes(minutes)
    }
    let minutes: Int?
    if let start = item.startMinutes, let end = item.endMinutes, end > start {
      minutes = end - start
    } else {
      minutes = task?.estimatedMinutes
    }
    guard let minutes, minutes > 0 else { return nil }
    return LorvexDurationFormat.minutes(minutes)
  }

  private var allDayLabel: String {
    String(
      localized: "calendar.all_day_short", defaultValue: "All day", table: "Localizable",
      bundle: MobileL10n.bundle)
  }

  private func pastToggle(count: Int) -> some View {
    Button {
      lorvexAnimated(LorvexDesign.Motion.quick) { showsPast.toggle() }
    } label: {
      HStack(spacing: LorvexDesign.Spacing.xs) {
        LorvexDisclosureChevron(isExpanded: showsPast)
          .imageScale(.small)
        Text(
          String(
            localized: "today.schedule.earlier_count", defaultValue: "\(count) earlier",
            table: "Localizable", bundle: MobileL10n.bundle))
      }
      .font(LorvexDesign.Typography.tertiaryText)
      .foregroundStyle(LorvexDesign.Palette.taskMetadata)
      .padding(.horizontal, LorvexTimelineMetrics.horizontalPadding)
      .padding(.vertical, LorvexDesign.Spacing.xs)
      .frame(minHeight: 44, alignment: .leading)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .lorvexFoldState(isExpanded: showsPast)
    .accessibilityIdentifier("today.schedule.earlier.toggle")
  }
}
