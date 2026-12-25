import LorvexCore
import SwiftUI

/// Shown only when the assistant replaces a proposal while the person is
/// editing it. Both paths lead to review. Neither path creates a task.
struct SuggestionRevisionDecision: View {
  let changes: SuggestionDraftEdit
  let lists: [LorvexList]
  let zone: TimeZone
  let choose: (TaskProposal) -> Void

  private typealias Copy = TaskDetailSentenceCopy

  var body: some View {
    let details = lines
    VStack(alignment: .leading, spacing: LorvexDesign.Spacing.m) {
      VStack(alignment: .leading, spacing: LorvexDesign.Spacing.s) {
        Label(
          String(
            localized: "suggestion.revision.edits", defaultValue: "Your edits",
            table: "Localizable", bundle: LorvexL10n.bundle), systemImage: "pencil"
        )
        .fontWeight(.medium)
        ForEach(details.indices, id: \.self) { i in
          Text(userContent: details[i]).textSelection(.enabled)
        }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      .padding(LorvexDesign.Spacing.m)
      .background(LorvexDesign.Palette.insetFill, in: RoundedRectangle(cornerRadius: LorvexDesign.Radius.card))

      ViewThatFits(in: .horizontal) {
        HStack { actions }.fixedSize()
        VStack(alignment: .trailing) { actions }
      }
      .frame(maxWidth: .infinity, alignment: .trailing)
    }
    .accessibilityIdentifier("today.suggestions.revision")
  }

  @ViewBuilder private var actions: some View {
    Button(
      String(
        localized: "suggestion.revision.latest", defaultValue: "Use Update Only",
        table: "Localizable", bundle: LorvexL10n.bundle)
    ) { choose(changes.original) }
    .buttonStyle(WorkspaceToolbarButtonStyle())
    .accessibilityIdentifier("today.suggestions.latest")
    Button {
      choose(changes.value)
    } label: {
      InspectorActionChip(
        systemImage: "pencil",
        title: String(
          localized: "suggestion.revision.carry", defaultValue: "Keep My Edits",
          table: "Localizable", bundle: LorvexL10n.bundle)
      ).fixedSize()
    }
    .buttonStyle(.plain)
    .accessibilityIdentifier("today.suggestions.carry")
  }

  private var lines: [String] {
    let mine = changes.value.draft
    let old = changes.original.draft
    var summary: [String] = []
    func day(_ date: Date?) -> String {
      guard let date else { return "—" }
      return LorvexDateFormatters.string(date, template: "yMMMd", timeZone: .gmt)
    }
    if mine.title != old.title { summary.append(mine.title.isEmpty ? "—" : mine.title) }
    if mine.notes != old.notes {
      let label = String(
        localized: "task_detail.notes.title", defaultValue: "Notes", table: "Localizable",
        bundle: LorvexL10n.bundle)
      summary.append(label + " · " + (mine.notes.isEmpty ? "—" : mine.notes))
    }
    if mine.listID != old.listID {
      summary.append(Copy.addList + " · " + (lists.first { $0.id == mine.listID }?.displayName ?? "—"))
    }
    if mine.priority != old.priority { summary.append(Copy.addPriority + " · " + mine.priority.localizedName) }
    if mine.plannedDate != old.plannedDate || mine.plannedTime != old.plannedTime {
      let time = mine.plannedTime.map { " " + TodayCalmCopy.timeRange(start: $0.lowerBound, end: $0.upperBound) }
      summary.append(Copy.addWhen + " · " + day(mine.plannedDate) + (time ?? ""))
    }
    if mine.dueDate != old.dueDate { summary.append(Copy.addDue + " · " + day(mine.dueDate)) }
    if mine.availableFrom != old.availableFrom { summary.append(Copy.addHideUntil + " · " + day(mine.availableFrom)) }
    if mine.recurrence != old.recurrence {
      summary.append(
        String(
          localized: "suggestion.match.once", defaultValue: "One-time task",
          table: "Localizable", bundle: LorvexL10n.bundle))
    }
    var removals: [String] = []
    if mine.estimatedMinutes != old.estimatedMinutes {
      if let minutes = mine.estimatedMinutes {
        summary.append(Copy.addLength + " · " + LorvexDurationFormat.minutes(minutes))
      } else {
        removals.append(Copy.addLength)
      }
    }
    if mine.tags != old.tags { removals.append(Copy.addTag) }
    if mine.dependsOn != old.dependsOn { removals.append(Copy.addWaitsOn) }
    for change in changes.value.reminders.difference(from: changes.original.reminders) {
      let sign: String
      let date: Date
      switch change {
      case .insert(_, let instant, _): (sign, date) = ("+", instant)
      case .remove(_, let instant, _): (sign, date) = ("−", instant)
      }
      summary.append(sign + " " + Copy.addReminder + " · " + LorvexDateFormatters.dayAndClockTime(date, timeZone: zone))
    }
    if !removals.isEmpty { summary.append("− " + removals.joined(separator: " · ")) }
    for change in changes.value.checklist.difference(from: changes.original.checklist) {
      if case .remove(_, let title, _) = change { summary.append("− " + title) }
    }
    return summary
  }
}
