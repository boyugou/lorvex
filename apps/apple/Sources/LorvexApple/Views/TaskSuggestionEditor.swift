import LorvexCore
import SwiftUI

struct TaskSuggestionEditor: View {
  @Binding var proposal: TaskProposal
  let original: TaskProposal
  let card: TaskSuggestion
  let lists: [LorvexList]
  let zone: TimeZone
  private typealias Copy = TaskDetailSentenceCopy

  var body: some View {
    VStack(alignment: .leading, spacing: LorvexDesign.Spacing.m) {
      HStack {
        Picker(Copy.addList, selection: $proposal.draft.listID) {
          if !lists.contains(where: { $0.id == proposal.draft.listID }) {
            Text(String(localized: "task_detail.dependencies.unavailable", defaultValue: "Unavailable",
                        table: "Localizable", bundle: LorvexL10n.bundle)).tag(proposal.draft.listID)
          }
          ForEach(lists) { list in Text(userContent: list.displayName).tag(Optional(list.id)) }
        }
        Picker(Copy.addPriority, selection: $proposal.draft.priority) {
          ForEach(LorvexTask.Priority.allCases, id: \.self) { priority in
            Text(verbatim: priority.rawValue).tag(priority)
          }
        }
        .fixedSize()
      }
      if let rule = original.draft.recurrence {
        Toggle(isOn: Binding(
          get: { proposal.draft.recurrence != nil },
          set: { enabled in
            proposal.draft.recurrence = enabled ? rule : nil
            if enabled { proposal.draft.dueDate = original.draft.dueDate }
          })
        ) {
          Label(rule.localizedDisplaySummary(anchorDay: proposal.draft.dueDate), systemImage: "repeat")
        }
      }
      dateField(Copy.addWhen, $proposal.draft.plannedDate, isPlan: true)
      if let time = proposal.draft.plannedTime {
        removable(TodayCalmCopy.timeRange(start: time.lowerBound, end: time.upperBound)) {
          proposal.draft.plannedTime = nil
        }
      }
      if proposal.draft.recurrence == nil {
        dateField(Copy.addDue, $proposal.draft.dueDate)
      } else if let start = proposal.draft.dueDate {
        LabeledContent(Copy.addDue, value: LorvexDateFormatters.string(start, template: "yMMMEd", timeZone: .gmt))
      }
      if proposal.draft.availableFrom != nil {
        dateField(Copy.addHideUntil, $proposal.draft.availableFrom)
      }
      if let minutes = proposal.draft.estimatedMinutes {
        removable(LorvexDurationFormat.minutes(minutes)) { proposal.draft.estimatedMinutes = nil }
      }
      ForEach(proposal.reminders, id: \.self) { instant in
        removable(Copy.addReminder + " · " + LorvexDateFormatters.dayAndClockTime(instant, timeZone: zone)) {
          proposal.reminders.removeAll { $0 == instant }
        }
        .foregroundStyle(instant <= Date() ? LorvexDesign.Palette.warning : .primary)
      }
      if let tags = proposal.draft.tags, !tags.isEmpty {
        removable(tags.map { "#" + $0 }.joined(separator: "  ")) { proposal.draft.tags = [] }
      }
      if let ids = original.draft.dependsOn {
        ForEach(Array(zip(ids, card.dependencyTitles)), id: \.0) { id, title in
          if proposal.draft.dependsOn?.contains(id) == true {
            removable(Copy.addWaitsOn + " · " + title) { proposal.draft.dependsOn?.removeAll { $0 == id } }
          }
        }
      }
      if !original.draft.notes.isEmpty {
        TextField(String(localized: "task_detail.notes.title", defaultValue: "Notes", table: "Localizable",
                         bundle: LorvexL10n.bundle), text: $proposal.draft.notes, axis: .vertical)
          .textFieldStyle(.roundedBorder)
      }
      if !proposal.checklist.isEmpty {
        Text(String(localized: "task_detail.checklist.title", defaultValue: "Checklist", table: "Localizable",
                    bundle: LorvexL10n.bundle)).fontWeight(.medium)
        ForEach(proposal.checklist.indices, id: \.self) { index in
          removable(proposal.checklist[index]) { proposal.checklist.remove(at: index) }
        }
      }
    }
    .padding(LorvexDesign.Spacing.m)
    .background(LorvexDesign.Palette.insetFill, in: RoundedRectangle(cornerRadius: LorvexDesign.Radius.card))
  }

  private func removable(_ title: String, action: @escaping () -> Void) -> some View {
    HStack {
      Text(userContent: title)
      Spacer()
      Button(action: action) {
        Image(systemName: "xmark.circle.fill")
          .foregroundStyle(.secondary)
      }
      .buttonStyle(.plain)
      .accessibilityLabel(String(localized: "common.clear", defaultValue: "Clear", table: "Localizable",
                                 bundle: LorvexL10n.bundle))
      .accessibilityValue(Text(userContent: title))
    }
  }

  private func dateField(_ title: String, _ date: Binding<Date?>, isPlan: Bool = false) -> some View {
    LabeledContent(title) {
      LorvexDateChip(
        date: date.wrappedValue.map { PlannedDayBridge.displayDate(forStorageDate: $0, timeZone: zone) },
        placeholder: String(localized: "task_detail.picker.no_date", defaultValue: "No Date", table: "Localizable",
                            bundle: LorvexL10n.bundle),
        accessibilityName: title,
        onClear: date.wrappedValue == nil ? nil : {
          date.wrappedValue = nil
          if isPlan { proposal.draft.plannedTime = nil }
        }
      ) { local in
        date.wrappedValue = PlannedDayBridge.storageDate(forLocalInstant: local, timeZone: zone)
      }
      .environment(\.timeZone, zone)
    }
  }
}
