import LorvexCore
import SwiftUI

/// Suggested times the user is deciding on, in a panel in Today's column:
/// above the task list while the schedule stands in the day rail, and above
/// the in-column schedule otherwise, where it is drawn in that schedule's
/// columns (``LorvexProposedScheduleRows``) so the two read against each
/// other. The two answers stand beside the panel's
/// title, where a long proposal cannot push them out of view: use the times,
/// which saves them and can be undone with ⌘Z, or dismiss them. Tasks that
/// did not fit can be moved to tomorrow from a button under the panel.
struct TodaySuggestedTimesSection: View {
  let store: AppStore
  let proposal: DayTimesProposal
  /// The day's timeline, where an event finds its calendar's color.
  let dayRows: [LorvexTodayTimelineItem]
  let undoManager: UndoManager?
  @State private var planning = false
  @State private var showsRemainder = false

  var body: some View {
    VStack(alignment: .leading, spacing: LorvexDesign.Spacing.xs) {
      ViewThatFits(in: .horizontal) {
        HStack(spacing: LorvexDesign.Spacing.m) {
          title
          answers
        }
        VStack(alignment: .leading, spacing: LorvexDesign.Spacing.s) {
          title
          answers
        }
      }
      // Inset like the column's section labels; the panel and its buttons
      // share the briefing card's edges.
      .padding(.horizontal, LorvexDesign.Spacing.s)
      .padding(.top, LorvexDesign.Spacing.s)
      .padding(.bottom, LorvexDesign.Spacing.xs)

      if !proposal.unscheduled.isEmpty {
        Text(
          proposal.placesNothing
            ? TodayCalmCopy.noTimeLeft(workingHours: proposal.workingHours)
            : TodayCalmCopy.suggestTimesHelp(workingHours: proposal.workingHours)
        )
        .font(LorvexDesign.Typography.secondaryText)
        .foregroundStyle(.secondary)
        .fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal, LorvexDesign.Spacing.l)
        .accessibilityIdentifier(proposal.placesNothing ? "today.suggestion.noTimeLeft" : "today.suggestion.dayHours")
      }

      // No inner inset: the rows carry the timeline's own padding, so their
      // time column lines up with the timeline's below the panel.
      VStack(alignment: .leading, spacing: LorvexDesign.Spacing.xxs) {
        ScheduleTimeProtection(proposal) { keep in
          guard store.proposedDayTimes == proposal else { return }
          store.proposedDayTimes?.keepScheduledTimes(keep)
        }
        ScheduleTimeRemovals(proposal, label: TodayCalmCopy.clearTimes)
        if !proposal.unscheduled.isEmpty, let tomorrow = proposal.tomorrowKey {
          remainderHeader(tomorrow)
          if !proposal.placements.isEmpty || showsRemainder { Divider() }
        }
        LorvexProposedScheduleRows(
          proposal: proposal, dayRows: dayRows, showsRemainder: showsRemainder,
          currentLabel: TodayCalmCopy.currentScheduleTitle, suggestionLabel: TodayCalmCopy.suggestionTitle,
          busyLabel: TodayCalmCopy.busy, handoffLabel: TaskDisplayText.delegation,
          durationLabel: { LorvexDurationFormat.minutes($0) })
      }
      .padding(.vertical, LorvexDesign.Spacing.xs)
      .lorvexInsetPanel(padding: 0)
    }
    .onChange(of: proposal) { planning = false }
    .accessibilityElement(children: .contain)
    .accessibilityIdentifier("today.suggestion")
  }

  private func remainderHeader(_ tomorrow: String) -> some View {
    HStack(spacing: LorvexDesign.Spacing.s) {
      Button {
        showsRemainder.toggle()
      } label: {
        HStack(spacing: LorvexDesign.Spacing.s) {
          Image(systemName: showsRemainder ? "chevron.down" : "chevron.forward")
            .imageScale(.small).foregroundStyle(.secondary).frame(width: 12)
          Text(TodayCalmCopy.wontFit).font(LorvexDesign.Typography.primaryEmphasis)
          Text(proposal.unscheduled.count, format: .number).foregroundStyle(.secondary)
          Spacer(minLength: 0)
        }
        .frame(minHeight: 30)
        .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .lorvexFoldState(isExpanded: showsRemainder)
      .accessibilityIdentifier("today.suggestion.remainder")
      Button {
        planning = true
      } label: {
        Label(ReviewTomorrowPlanSheet.title, systemImage: "calendar.badge.plus")
          .font(LorvexDesign.Typography.primaryEmphasis)
          .foregroundStyle(.tint)
          .frame(minHeight: 30)
          .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .accessibilityIdentifier("today.suggestion.moveToTomorrow")
      .sheet(isPresented: $planning) {
        TodayTomorrowPlanSheet(
          store: store, dayKey: tomorrow, tasks: proposal.remainderRows,
          suggestedIDs: proposal.suggestedMoveIDs
        ) { chosen, committed in
          await store.moveUnscheduledSuggestionToTomorrow(
            from: proposal, selectedIDs: Set(chosen.map(\.id)),
            undoManager: undoManager, onCommitted: committed)
        }
      }
    }
    .padding(.horizontal, LorvexDesign.Spacing.l)
  }

  private var title: some View {
    WorkspaceTaskSectionHeader(
      title: TodayCalmCopy.suggestionTitle, systemImage: "calendar.badge.clock",
      tint: .accentColor, topSpacing: 0, bottomSpacing: 0)
  }

  /// Dismiss, then Use These Times: the prominent button is the answer the
  /// suggestion asks for, and the one Return takes.
  private var answers: some View {
    HStack(spacing: LorvexDesign.Spacing.m) {
      Button(TodayCalmCopy.dismissSuggestion, action: store.dismissSuggestedDayTimes)
        .buttonStyle(.plain)
        .frame(minHeight: 30)
        .accessibilityIdentifier("today.suggestion.dismiss")
      if proposal.hasSuggestedTimes {
        Button(TodayCalmCopy.useSuggestion) {
          Task { await store.acceptSuggestedDayTimes(undoManager: undoManager) }
        }
        .buttonStyle(LorvexWorkButtonStyle())
        .keyboardShortcut(.defaultAction)
        .accessibilityIdentifier("today.suggestion.use")
      }
    }
    .fixedSize(horizontal: false, vertical: true)
  }
}
