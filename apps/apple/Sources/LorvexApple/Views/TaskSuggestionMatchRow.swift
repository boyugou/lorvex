import LorvexCore
import SwiftUI

enum SuggestionMatchCopy {
  static var keep: String {
    String(
      localized: "suggestion.match.keep", defaultValue: "Keep existing",
      table: "Localizable", bundle: LorvexL10n.bundle)
  }

  static var separate: String {
    String(
      localized: "suggestion.match.separate", defaultValue: "Add separately",
      table: "Localizable", bundle: LorvexL10n.bundle)
  }
}

/// A same-title task can be a different commitment. Show the saved context
/// next to the proposal without offering to overwrite or merge anything.
struct TaskSuggestionMatchRow: View {
  let match: TaskSuggestionMatch
  let list: String?
  let showFrequency: Bool

  var body: some View {
    HStack(alignment: .firstTextBaseline, spacing: LorvexDesign.Spacing.s) {
      Image(systemName: "rectangle.on.rectangle")
        .foregroundStyle(.secondary).accessibilityHidden(true)
      VStack(alignment: .leading, spacing: LorvexDesign.Spacing.xs) {
        Text(
          String(
            localized: "suggestion.match.title", defaultValue: "A task with this title already exists",
            table: "Localizable", bundle: LorvexL10n.bundle)
        ).fontWeight(.medium)
        Text(userContent: context).foregroundStyle(.secondary)
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .fixedSize(horizontal: false, vertical: true)
    .padding(LorvexDesign.Spacing.m)
    .background(LorvexDesign.Palette.insetFill, in: RoundedRectangle(cornerRadius: LorvexDesign.Radius.card))
    .accessibilityElement(children: .combine)
    .accessibilityIdentifier("today.suggestions.existing")
  }

  private var context: String {
    var parts = [
      list
        ?? String(
          localized: "task_detail.dependencies.unavailable", defaultValue: "Unavailable",
          table: "Localizable", bundle: LorvexL10n.bundle)
    ]
    if match.completed {
      parts.append(
        String(
          localized: "task_detail.checklist.completed_a11y", defaultValue: "Completed",
          table: "Localizable", bundle: LorvexL10n.bundle))
    }
    if let planned = match.planned.flatMap(LorvexDateFormatters.utcMidnight), match.planned != match.due {
      parts.append(LorvexDateFormatters.string(planned, template: "yMMMd", timeZone: .gmt))
    }
    let due = match.due.flatMap(LorvexDateFormatters.utcMidnight)
    if let due {
      parts.append(
        TaskDetailSentenceCopy.addDue + " " + LorvexDateFormatters.string(due, template: "yMMMd", timeZone: .gmt))
    } else if match.planned == nil {
      parts.append(
        String(
          localized: "task_detail.picker.no_date", defaultValue: "No Date",
          table: "Localizable", bundle: LorvexL10n.bundle))
    }
    if let time = match.time {
      parts.append(TodayCalmCopy.timeRange(start: Int(time.lowerBound), end: Int(time.upperBound)))
    }
    if let rule = TaskRecurrenceRule.bridgeRule(from: match.recurrence) {
      parts.append(rule.localizedDisplaySummary(anchorDay: due))
    } else if showFrequency && match.recurrence == nil {
      parts.append(
        String(
          localized: "suggestion.match.once", defaultValue: "One-time task",
          table: "Localizable", bundle: LorvexL10n.bundle))
    }
    return parts.joined(separator: "  ·  ")
  }
}
