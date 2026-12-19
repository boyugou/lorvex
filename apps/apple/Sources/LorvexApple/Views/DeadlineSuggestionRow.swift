import LorvexCore
import SwiftUI

enum DeadlineCopy {
  static var apply: String {
    String(
      localized: "suggestion.deadline.apply", defaultValue: "Update due date",
      table: "Localizable", bundle: LorvexL10n.bundle)
  }

  static var stale: String {
    String(
      localized: "suggestion.deadline.stale", defaultValue: "This suggestion is out of date. Nothing changed.",
      table: "Localizable", bundle: LorvexL10n.bundle)
  }

  static var plan: String {
    String(
      localized: "suggestion.deadline.plan", defaultValue: "Plan unchanged",
      table: "Localizable", bundle: LorvexL10n.bundle)
  }

  static var conflict: String {
    String(
      localized: "suggestion.deadline.conflict", defaultValue: "Your plan falls after the new due date.",
      table: "Localizable", bundle: LorvexL10n.bundle)
  }
}

/// Keep the external commitment and the person's own work block visually
/// separate. The only action offered here patches the deadline.
struct DeadlineSuggestionRow: View {
  let card: TaskSuggestion
  let change: TaskDeadlineChange
  let list: String?
  let day: String?
  let decide: (TaskSuggestionDecision) -> Void

  private func date(_ key: String?) -> String {
    guard let key, let date = LorvexDateFormatters.utcMidnight(ofDayKey: key) else {
      return String(
        localized: "task_detail.picker.no_date", defaultValue: "No Date",
        table: "Localizable", bundle: LorvexL10n.bundle)
    }
    let template = key.prefix(4) == day?.prefix(4) ? "MMMEd" : "yMMMEd"
    return LorvexDateFormatters.string(date, template: template, timeZone: .gmt)
  }

  private var plan: String {
    var result = DeadlineCopy.plan + " · " + date(change.planned?.asString)
    if let time = change.time {
      result += " · " + TodayCalmCopy.timeRange(start: Int(time.lowerBound), end: Int(time.upperBound))
    }
    return result
  }

  private var conflict: Bool {
    guard let due = change.after else { return false }
    return [change.planned, change.available].compactMap { $0 }.contains { $0 > due }
  }

  var body: some View {
    VStack(alignment: .leading, spacing: LorvexDesign.Spacing.s) {
      HStack(alignment: .firstTextBaseline) {
        Text(userContent: card.title).font(LorvexDesign.Typography.primaryEmphasis)
        Spacer()
        if let list { Text(userContent: list).foregroundStyle(.secondary) }
      }
      HStack(alignment: .firstTextBaseline) {
        if card.revisedOn != nil {
          Label(SuggestionRevisionCopy.updated, systemImage: "arrow.triangle.2.circlepath")
            .foregroundStyle(LorvexDesign.Palette.accent).fixedSize()
        }
        Text(userContent: card.context(day: day)).foregroundStyle(.secondary)
      }
      VStack(alignment: .leading, spacing: LorvexDesign.Spacing.s) {
        Text(TaskDetailSentenceCopy.addDue).foregroundStyle(.secondary)
        HStack(alignment: .firstTextBaseline, spacing: LorvexDesign.Spacing.s) {
          Text(date(change.before?.asString)).foregroundStyle(.secondary)
          Image(systemName: "arrow.forward").foregroundStyle(.secondary).accessibilityHidden(true)
          Text(date(change.after?.asString)).fontWeight(.semibold)
        }
        .font(LorvexDesign.Typography.primaryText)
        .accessibilityElement(children: .combine)
        if change.planned != nil {
          Label(plan, systemImage: "calendar").foregroundStyle(.secondary)
        }
        if let available = change.available {
          Label(TaskDetailSentenceCopy.addHideUntil + " · " + date(available.asString), systemImage: "eye.slash")
            .foregroundStyle(.secondary)
        }
        if conflict {
          Label {
            Text(DeadlineCopy.conflict).fontWeight(.medium)
          } icon: {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(LorvexDesign.Palette.warning)
          }
        }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      .padding(LorvexDesign.Spacing.m)
      .background(LorvexDesign.Palette.insetFill, in: RoundedRectangle(cornerRadius: LorvexDesign.Radius.card))
      HStack(spacing: LorvexDesign.Spacing.l) {
        Spacer()
        Button(TodayCalmCopy.dismissSuggestion) { decide(.dismiss) }
          .buttonStyle(WorkspaceToolbarButtonStyle())
          .accessibilityIdentifier("today.suggestions.dismiss")
        Button {
          decide(.applyDeadline)
        } label: {
          InspectorActionChip(systemImage: "calendar", title: DeadlineCopy.apply).fixedSize()
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("today.suggestions.deadline")
      }
    }
    .font(LorvexDesign.Typography.secondaryText)
    .fixedSize(horizontal: false, vertical: true)
    .accessibilityElement(children: .contain)
  }
}
