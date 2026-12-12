import LorvexCore
import SwiftUI

struct TaskSuggestionsReview: View {
  let cards: [TaskSuggestion]
  let lists: [LorvexList]
  let day: String?
  let timezone: String?
  let resolve: (String, TaskSuggestionDecision) async -> Void
  @Environment(\.dismiss) private var dismiss
  @State private var busy = false

  var body: some View {
    VStack(spacing: 0) {
      HStack {
        Image(systemName: "sparkles").foregroundStyle(LorvexDesign.Palette.accent).accessibilityHidden(true)
        Text(TodayCalmCopy.suggestions).font(LorvexDesign.Typography.sectionHeader)
        Text(cards.count, format: .number).monospacedDigit().foregroundStyle(.secondary)
        Spacer()
        Button(String(localized: "common.done", defaultValue: "Done", table: "Localizable", bundle: LorvexL10n.bundle)) {
          dismiss()
        }
        .keyboardShortcut(.cancelAction)
      }
      .padding(LorvexDesign.Spacing.l)
      Divider()
      ScrollView {
        VStack(alignment: .leading, spacing: 0) {
          ForEach(cards) { card in
            if card.id != cards.first?.id { Divider() }
            TaskSuggestionRow(
              card: card, lists: lists, day: day,
              zone: timezone.flatMap(TimeZone.init(identifier:)) ?? .autoupdatingCurrent
            ) { decision in
              guard !busy else { return }
              busy = true
              Task { @MainActor in
                defer { busy = false }
                await resolve(card.id, decision)
              }
            }
            .disabled(busy)
            .padding(.vertical, LorvexDesign.Spacing.l)
          }
        }
        .padding(.horizontal, LorvexDesign.Spacing.l)
      }
    }
    .interactiveDismissDisabled(busy)
  }
}

/// A person can take the idea without taking the assistant's guesses.
/// Edits stay local to this row until Add. A sibling decision leaves them intact.
struct TaskSuggestionRow: View {
  let card: TaskSuggestion
  let lists: [LorvexList]
  let day: String?
  let zone: TimeZone
  let decide: (TaskSuggestionDecision) -> Void
  @State private var edit: TaskProposal?
  private var value: TaskProposal { edit ?? card.proposal }
  private var editedProposal: Binding<TaskProposal> {
    Binding(get: { value }, set: { edit = $0 })
  }
  private var task: TaskCreateDraft { value.draft }

  private var listName: String? {
    lists.first { $0.id == task.listID }?.displayName
  }

  private var needsReview: Bool {
    !task.notes.isEmpty || !value.checklist.isEmpty || !(task.dependsOn ?? []).isEmpty
      || task.recurrence != nil || !value.reminders.isEmpty || task.availableFrom != nil
      || !(task.tags ?? []).isEmpty || listName == nil || isPast
  }

  private var isPast: Bool {
    guard let day else { return false }
    return [task.plannedDate, task.dueDate].compactMap { $0 }
      .contains { LorvexDateFormatters.ymdUTC.string(from: $0) < day }
  }

  var body: some View {
    VStack(alignment: .leading, spacing: LorvexDesign.Spacing.s) {
      HStack(alignment: .firstTextBaseline, spacing: LorvexDesign.Spacing.m) {
        HStack(alignment: .firstTextBaseline, spacing: LorvexDesign.Spacing.s) {
          if edit != nil {
            TextField(String(localized: "tasks.column.title", defaultValue: "Title", table: "Localizable",
                             bundle: LorvexL10n.bundle), text: editedProposal.draft.title, axis: .vertical)
              .textFieldStyle(.roundedBorder)
              .font(LorvexDesign.Typography.primaryEmphasis)
          } else {
            Text(userContent: card.title).font(LorvexDesign.Typography.primaryEmphasis)
          }
          if edit == nil && !needsReview {
            let label = String(localized: "common.edit", defaultValue: "Edit", table: "Localizable",
                               bundle: LorvexL10n.bundle)
            Button { edit = card.proposal } label: {
              Image(systemName: "pencil").foregroundStyle(.secondary)
                .padding(LorvexDesign.Spacing.xs).contentShape(Rectangle())
            }
            .buttonStyle(.plain).accessibilityLabel(label).help(label)
          }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        if edit == nil {
          Button(TodayCalmCopy.dismissSuggestion) { decide(.dismiss) }
            .buttonStyle(.plain).foregroundStyle(.secondary)
            .accessibilityIdentifier("today.suggestions.dismiss")
          if needsReview {
            Button(String(localized: "today.task_suggestions.review", defaultValue: "Review", table: "Localizable",
                          bundle: LorvexL10n.bundle)) { edit = card.proposal }
              .frame(minWidth: 68, alignment: .trailing)
              .accessibilityIdentifier("today.suggestions.review")
          } else {
            addButton.frame(minWidth: 68, alignment: .trailing)
          }
        }
      }
      Text(userContent: context)
        .font(LorvexDesign.Typography.secondaryText)
        .foregroundStyle(.secondary)
      if edit != nil {
        TaskSuggestionEditor(proposal: editedProposal, card: card, lists: lists, zone: zone)
        HStack {
          Spacer()
          Button(String(localized: "common.cancel", defaultValue: "Cancel", table: "Localizable",
                        bundle: LorvexL10n.bundle)) { edit = nil }
          addButton
            .disabled(task.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || listName == nil
              || value.reminders.contains { $0 <= Date() })
        }
      } else {
        HStack(alignment: .firstTextBaseline, spacing: LorvexDesign.Spacing.xs) {
          Image(systemName: "tray").accessibilityHidden(true)
          Text(userContent: metadata)
        }
        .foregroundStyle(isPast ? LorvexDesign.Palette.warning : .secondary)
        if let rule = task.recurrence {
          Label(rule.localizedDisplaySummary(anchorDay: task.dueDate), systemImage: "repeat")
            .foregroundStyle(LorvexDesign.Palette.accent)
        }
        ForEach(value.reminders.indices, id: \.self) { i in
          let date = value.reminders[i]
          Label(LorvexDateFormatters.dayAndClockTime(date, timeZone: zone), systemImage: "bell")
            .foregroundStyle(date <= Date() ? LorvexDesign.Palette.warning : .secondary)
        }
      }
    }
    .font(LorvexDesign.Typography.secondaryText)
    .fixedSize(horizontal: false, vertical: true)
    .accessibilityElement(children: .contain)
  }

  private var addButton: some View {
    Button(TodayCalmCopy.addTask) { decide(edit.map(TaskSuggestionDecision.edited) ?? .accept) }
      .accessibilityIdentifier("today.suggestions.add")
  }

  private var context: String {
    guard let key = card.offeredOn, key != day, let date = LorvexDateFormatters.utcMidnight(ofDayKey: key)
    else { return card.reason }
    return LorvexDateFormatters.string(date, template: "MMMd", timeZone: .gmt) + " · " + card.reason
  }

  private var metadata: String {
    var parts = [listName ?? String(localized: "task_detail.dependencies.unavailable", defaultValue: "Unavailable",
                                    table: "Localizable", bundle: LorvexL10n.bundle)]
    if let planned = task.plannedDate {
      parts.append(LorvexDateFormatters.string(planned, template: "yMMMd", timeZone: .gmt))
      if let time = task.plannedTime {
        parts.append(TodayCalmCopy.timeRange(start: time.lowerBound, end: time.upperBound))
      }
    }
    if let due = task.dueDate, task.recurrence == nil || task.plannedDate != due {
      parts.append(TaskDetailSentenceCopy.addDue + " " + LorvexDateFormatters.string(due, template: "yMMMd", timeZone: .gmt))
    } else if task.plannedDate == nil {
      parts.append(String(localized: "task_detail.picker.no_date", defaultValue: "No Date", table: "Localizable",
                          bundle: LorvexL10n.bundle))
    }
    if let minutes = task.estimatedMinutes { parts.append(LorvexDurationFormat.minutes(minutes)) }
    if task.priority != .p2 { parts.append(task.priority.rawValue) }
    return parts.joined(separator: "  ·  ")
  }
}
