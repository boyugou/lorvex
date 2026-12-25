import SwiftUI

/// Keep the choice alongside the resulting time slots, only when it
/// changes the plan. Switching previews never writes the schedule.
public struct ScheduleTimeProtection: View {
  private let proposal: DayTimesProposal
  private let change: @MainActor @Sendable (Bool) -> Void

  public init(_ proposal: DayTimesProposal, change: @escaping @MainActor @Sendable (Bool) -> Void) {
    self.proposal = proposal
    self.change = change
  }

  public var body: some View {
    if proposal.canCompareKeepingTimes {
      Toggle(isOn: Binding(get: { proposal.keepsScheduledTimes }, set: change)) {
        Text(
          String(
            localized: "schedule.keep_times", defaultValue: "Keep upcoming times",
            table: "Localizable", bundle: CoreL10n.bundle)
        )
        .font(LorvexDesign.Typography.primaryEmphasis)
        .fixedSize(horizontal: false, vertical: true)
      }
      .toggleStyle(.switch)
      #if os(macOS)
        .controlSize(.small)
        .frame(minHeight: 30)
      #else
        .frame(minHeight: 48)
      #endif
      .padding(.horizontal, LorvexTimelineMetrics.horizontalPadding)
      .accessibilityIdentifier("today.suggestion.keepTimes")
    }
  }
}

/// Suggested times drawn in the day timeline's columns, so a suggestion lines
/// up with the day beneath it: each row is a start time, a marker, a title, and
/// a length (``LorvexTimelineRow``). The placed tasks and the calendar events
/// the suggestion worked around interleave by start. A task leads with a
/// dashed circle in the accent color: its time is suggested, not saved, so
/// there is nothing to complete yet. An event leads with a thin bar in its
/// calendar's color, found among `dayRows`, the day's timeline. Expand the remainder to see
/// tasks without a slot, with the estimate in place of the start time.
///
/// The caller supplies every word, so each app keeps its own string table:
/// `busyLabel` names an event the suggestion may only describe as busy time,
/// and `durationLabel` renders a length in minutes. The body is a flat
/// sequence of rows, so a `List` gives each one its own row.
public struct LorvexProposedScheduleRows: View {
  public var proposal: DayTimesProposal
  public var dayRows: [LorvexTodayTimelineItem]
  public var showsRemainder: Bool
  public var busyLabel: String
  private let currentLabel: String
  private let suggestionLabel: String
  private let handoffLabel: (LorvexTaskDelegationMarker) -> String
  private let expandedPreview: Bool
  private let openTask: ((LorvexTask) -> Void)?
  public var durationLabel: (Int) -> String

  public init(
    proposal: DayTimesProposal,
    dayRows: [LorvexTodayTimelineItem],
    showsRemainder: Bool,
    currentLabel: String, suggestionLabel: String,
    busyLabel: String,
    handoffLabel: @escaping (LorvexTaskDelegationMarker) -> String,
    expandedPreview: Bool = false,
    openTask: ((LorvexTask) -> Void)? = nil,
    durationLabel: @escaping (Int) -> String
  ) {
    self.proposal = proposal
    self.dayRows = dayRows
    self.showsRemainder = showsRemainder
    self.busyLabel = busyLabel
    self.currentLabel = currentLabel
    self.suggestionLabel = suggestionLabel
    self.handoffLabel = handoffLabel
    self.expandedPreview = expandedPreview
    self.openTask = openTask
    self.durationLabel = durationLabel
  }

  /// One drawn row of a suggestion, in start order.
  public enum Row: Identifiable, Equatable, Sendable {
    case task(DayTimesProposal.Placement)
    case event(DayTimesProposal.Event, index: Int)

    public var id: String {
      switch self {
      case .task(let placement): "task:\(placement.id)"
      case .event(_, let index): "event:\(index)"
      }
    }

    public var time: Range<Int> {
      switch self {
      case .task(let placement): placement.time
      case .event(let event, _): event.time
      }
    }
  }

  public var body: some View {
    if showsRemainder {
      ForEach(proposal.unscheduled) { task in
        LorvexTimelineRow(
          time: task.estimatedMinutes.map(durationLabel) ?? "", title: task.title, duration: nil,
          isCurrent: false, isQuiet: false, handoff: ScheduleHandoff(task: task, label: handoffLabel)
        ) {
          Image(systemName: "circle.dashed")
            .foregroundStyle(.tertiary)
        }
        .accessibilityIdentifier("today.suggestion.wontFit")
      }
    }
    ForEach(Self.rows(of: proposal)) { row in
      switch row {
      case .task(let placement):
        let handoff = ScheduleHandoff(task: placement.task, label: handoffLabel)
        let change = proposal.change(for: placement)
        let saved = change == .unchanged
        taskRow(placement.task) {
          LorvexTimelineRow(
            time: lorvexClockTimeLabel(minutes: placement.time.lowerBound),
            title: placement.task.title,
            duration: durationLabel(placement.time.count),
            isCurrent: false, isQuiet: saved, expandedPreview: expandedPreview,
            handoff: handoff, previousTime: previousTime(change), isSuggested: !saved
          ) {
            if saved {
              Image(systemName: "clock").foregroundStyle(.secondary)
                .accessibilityLabel(currentLabel)
            } else {
              Image(systemName: "circle.dashed").foregroundStyle(.tint)
                .accessibilityLabel(suggestionLabel)
            }
          }
        }
        .accessibilityIdentifier("today.suggestion.task")
      case .event(let event, _):
        LorvexTimelineRow(
          time: lorvexClockTimeLabel(minutes: event.time.lowerBound),
          title: event.title.flatMap { $0.isEmpty ? nil : $0 } ?? busyLabel,
          duration: durationLabel(event.time.count),
          isCurrent: false, isQuiet: true, expandedPreview: expandedPreview
        ) {
          Capsule()
            .fill(
              LorvexDesign.Palette.eventTint(Self.eventColorHex(for: event, among: dayRows))
            )
            .frame(width: 3, height: 16)
        }
      }
    }

  }

  @ViewBuilder
  private func taskRow(_ task: LorvexTask, @ViewBuilder content: () -> some View) -> some View {
    if let openTask {
      Button {
        openTask(task)
      } label: {
        HStack(spacing: 0) {
          content()
          Image(systemName: "chevron.forward")
            .font(.caption.weight(.semibold))
            .foregroundStyle(.tertiary)
            .padding(.trailing, LorvexTimelineMetrics.horizontalPadding)
            .accessibilityHidden(true)
        }
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
    } else {
      content()
    }
  }

  private func previousTime(_ change: DayTimesProposal.Change) -> String? {
    guard case .moved(let time) = change else { return nil }
    return currentLabel + " · " + lorvexClockRangeLabel(startMinutes: time.lowerBound, endMinutes: time.upperBound)
  }

  // The helpers below are pure, so they carry no main-actor isolation and
  // callers on any executor can use them.

  /// The placed tasks and the events, ascending by start; at the same start an
  /// event comes first, as on the day's timeline.
  public nonisolated static func rows(of proposal: DayTimesProposal) -> [Row] {
    let events = proposal.events.enumerated().map { Row.event($1, index: $0) }
    let tasks = proposal.placements.map(Row.task)
    return (events + tasks).enumerated()
      .sorted { lhs, rhs in
        lhs.element.time.lowerBound != rhs.element.time.lowerBound
          ? lhs.element.time.lowerBound < rhs.element.time.lowerBound : lhs.offset < rhs.offset
      }
      .map(\.element)
  }

  /// The stored color of the calendar event a suggestion row stands for. An
  /// event with an id matches the timeline event with that source address; a
  /// device-calendar event carries none and matches by title and start. `nil`
  /// when the day's timeline does not show the event.
  public nonisolated static func eventColorHex(
    for event: DayTimesProposal.Event, among dayRows: [LorvexTodayTimelineItem]
  ) -> String? {
    for row in dayRows {
      guard case .event(let timelineEvent) = row.kind else { continue }
      let isSameEvent =
        event.eventID.map { $0 == timelineEvent.eventID }
        ?? (timelineEvent.title == event.title && row.startMinutes == event.time.lowerBound)
      if isSameEvent { return timelineEvent.color }
    }
    return nil
  }
}

/// Removing a saved time is part of accepting the proposal, even while
/// the unplaced list is folded. Never hide those edits behind its toggle.
public struct ScheduleTimeRemovals: View {
  private let proposal: DayTimesProposal
  private let label: String

  public init(_ proposal: DayTimesProposal, label: String) {
    self.proposal = proposal
    self.label = label
  }

  public var body: some View {
    let tasks = proposal.losingTimes
    if !tasks.isEmpty {
      VStack(alignment: .leading, spacing: LorvexDesign.Spacing.xs) {
        Label(label, systemImage: "minus.circle")
          .font(LorvexDesign.Typography.pageLabel)
        ForEach(tasks) { task in
          if let time = task.time(on: proposal.date) {
            let range = lorvexClockRangeLabel(startMinutes: time.lowerBound, endMinutes: time.upperBound)
            ViewThatFits(in: .horizontal) {
              HStack(alignment: .firstTextBaseline) {
                Text(range).strikethrough().foregroundStyle(.secondary)
                Text(userContent: task.title)
              }
              VStack(alignment: .leading, spacing: LorvexDesign.Spacing.xxs) {
                Text(range).strikethrough().foregroundStyle(.secondary)
                Text(userContent: task.title)
              }
            }
            .font(LorvexDesign.Typography.secondaryText)
            .fixedSize(horizontal: false, vertical: true)
          }
        }
      }
      .padding(.horizontal, LorvexTimelineMetrics.horizontalPadding)
      .padding(.vertical, LorvexDesign.Spacing.s)
      .accessibilityElement(children: .combine)
      .accessibilityIdentifier("today.suggestion.removals")
    }
  }
}
