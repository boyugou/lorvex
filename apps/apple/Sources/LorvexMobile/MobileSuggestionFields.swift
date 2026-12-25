import LorvexCore
import SwiftUI

private typealias Copy = MobileSuggestionCopy
private typealias Property = MobileTaskPropertyCopy

private func dateLabel(_ day: String?) -> String {
  guard let date = day.flatMap(LorvexDateFormatters.utcMidnight) else { return Copy.noDate }
  return LorvexDateFormatters.string(date, template: "yMMMEd", timeZone: .gmt)
}

private func listName(_ id: String?, in lists: [LorvexList]) -> String {
  lists.first { $0.id == id }?.displayName ?? Copy.unavailable
}

private func timeLabel(_ time: Range<Int64>) -> String {
  MobileTodayCalmCopy.timeRange(start: Int(time.lowerBound), end: Int(time.upperBound))
}

struct MobileSuggestionFields: View {
  @Binding var proposal: TaskProposal
  let card: TaskSuggestion
  let lists: [LorvexList]
  let timeZone: TimeZone
  let logicalDay: String
  var readOnly = false
  let reminders: SuggestionReminderReview
  @State private var editingTime = false
  @State private var editingEstimate = false

  var body: some View {
    Section {
      VStack(alignment: .leading, spacing: LorvexDesign.Spacing.s) {
        if readOnly {
          Text(verbatim: proposal.draft.title).font(.title2.bold()).textSelection(.enabled)
        } else {
          TextField(Copy.task, text: $proposal.draft.title, axis: .vertical)
            .textFieldStyle(.plain).font(.title2.bold()).lineLimit(1...)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityIdentifier("suggestions.title")
        }
        if !card.reason.isEmpty {
          Text(verbatim: card.reason).font(.body).foregroundStyle(.secondary)
            .lineLimit(nil).fixedSize(horizontal: false, vertical: true)
        }
      }
      .padding(.vertical, LorvexDesign.Spacing.s)
      .listRowBackground(Color.clear)
      .listRowInsets(EdgeInsets())
    }

    Section {
      if readOnly {
        LabeledContent {
          Text(verbatim: listName(proposal.draft.listID, in: lists))
        } label: {
          field(.list)
        }
        if let rule = proposal.draft.recurrence {
          Label(rule.localizedDisplaySummary(anchorDay: proposal.draft.dueDate), systemImage: "repeat")
        }
      } else {
        Picker(selection: $proposal.draft.listID) {
          if !lists.contains(where: { $0.id == proposal.draft.listID && !$0.isArchived }) {
            Text(Copy.unavailable).tag(proposal.draft.listID)
          }
          ForEach(lists.filter { !$0.isArchived }) { list in
            Text(verbatim: list.displayName).tag(Optional(list.id))
          }
        } label: {
          field(.list)
        }
        if let rule = card.proposal?.draft.recurrence {
          Toggle(
            isOn: Binding(
              get: { proposal.draft.recurrence != nil },
              set: { enabled in
                proposal.draft.recurrence = enabled ? rule : nil
                if enabled { proposal.draft.dueDate = card.proposal?.draft.dueDate }
              })
          ) {
            Label(rule.localizedDisplaySummary(anchorDay: card.proposal?.draft.dueDate), systemImage: "repeat")
          }
        }
      }
      if let due = proposal.draft.dueDate, proposal.draft.recurrence != nil {
        LabeledContent {
          Text(LorvexDateFormatters.string(due, template: "yMMMEd", timeZone: .gmt))
        } label: {
          field(.due)
        }
      } else {
        date(.due, $proposal.draft.dueDate)
      }
      plan
      estimate
      reminderRows
      date(.hideUntil, $proposal.draft.availableFrom)
      if readOnly {
        LabeledContent {
          Text(proposal.draft.priority.localizedName)
        } label: {
          field(.priority)
        }
      } else {
        Picker(selection: $proposal.draft.priority) {
          ForEach(LorvexTask.Priority.allCases, id: \.self) { item in Text(item.localizedName).tag(item) }
        } label: {
          field(.priority)
        }
      }
    }
    if readOnly, !proposal.checklist.isEmpty {
      Section(Property.checklist) {
        ForEach(Array(proposal.checklist.enumerated()), id: \.offset) { _, text in
          Text(verbatim: text).textSelection(.enabled)
        }
      }
    } else if !readOnly, let steps = card.proposal?.checklist, !steps.isEmpty {
      Section(Property.checklist) {
        SuggestionChecklistRows(
          original: steps, retained: $proposal.checklist,
          remove: Copy.remove, restore: MobileUndoCopy.undo
        )
        .id(card.id)
      }
    }
    if let tags = proposal.draft.tags, !tags.isEmpty {
      Section(Property.label(.tags)) {
        ForEach(tags, id: \.self) { tag in
          removable(tag) { proposal.draft.tags?.removeAll { $0 == tag } }
        }
      }
    }
    if let ids = proposal.draft.dependsOn, !ids.isEmpty {
      Section(Property.label(.waitsOn)) {
        ForEach(ids, id: \.self) { id in
          let pairs = zip(card.proposal?.draft.dependsOn ?? [], card.dependencyTitles)
          removable(pairs.first { $0.0 == id }?.1 ?? Copy.unavailable) {
            proposal.draft.dependsOn?.removeAll { $0 == id }
          }
        }
      }
    }
    if card.proposal?.draft.notes.isEmpty == false {
      Section(Copy.notes) {
        if readOnly {
          Text(verbatim: proposal.draft.notes).textSelection(.enabled)
        } else {
          TextField(Copy.notes, text: $proposal.draft.notes, axis: .vertical)
        }
      }
    }
  }

  @ViewBuilder private var estimate: some View {
    let minutes = proposal.draft.estimatedMinutes
    if readOnly {
      if let minutes {
        LabeledContent {
          Text(LorvexDurationFormat.minutes(minutes))
        } label: {
          field(.estimate)
        }
      }
    } else {
      Button {
        editingEstimate = true
      } label: {
        LabeledContent {
          HStack(spacing: LorvexDesign.Spacing.s) {
            if let minutes {
              Text(LorvexDurationFormat.minutes(minutes)).monospacedDigit()
            }
            Image(systemName: minutes == nil ? "plus" : "chevron.down")
              .imageScale(.small).accessibilityHidden(true)
          }
        } label: {
          field(.estimate)
        }
        .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .accessibilityLabel(Property.label(.estimate))
      .accessibilityValue(
        minutes.map { LorvexDurationFormat.minutes($0, style: .spoken) } ?? MobileTaskFieldCopy.noLength
      )
      .accessibilityIdentifier("suggestions.estimate")
      .sheet(isPresented: $editingEstimate) {
        SuggestionEstimateSheet(
          minutes: minutes, scheduled: proposal.draft.plannedTime?.count
        ) { proposal.draft.estimatedMinutes = $0 }
      }
    }
  }

  @ViewBuilder private var reminderRows: some View {
    ForEach(Array(proposal.reminders.enumerated()), id: \.offset) { index, time in
      let label = LorvexDateFormatters.dayAndClockTime(time, timeZone: timeZone)
      if readOnly {
        Label(label, systemImage: "bell")
      } else {
        VStack(alignment: .leading, spacing: LorvexDesign.Spacing.xs) {
          Label {
            HStack(spacing: LorvexDesign.Spacing.xs) {
              MobileDateTimeField(
                Property.reminder,
                selection: Binding(
                  get: { time },
                  set: { selected in
                    guard proposal.reminders.indices.contains(index) else { return }
                    proposal.reminders[index] = selected
                  }), displayedComponents: [.date, .hourAndMinute], showsTitle: false
              )
              .environment(\.timeZone, timeZone)
              .accessibilityIdentifier("suggestions.reminder")
              remove(label) { proposal.reminders.remove(at: index) }
            }
          } icon: {
            Image(systemName: "bell")
          }
          if let problem = reminders.problems[index] {
            Label {
              Text(problem.message)
            } icon: {
              Image(systemName: "exclamationmark.circle").foregroundStyle(LorvexDesign.Palette.overdue)
            }
            .font(.subheadline)
            .fixedSize(horizontal: false, vertical: true)
          }
        }
      }
    }
  }

  private func field(_ kind: MobileTaskField) -> some View {
    Label(Property.label(kind), systemImage: Property.systemImage(kind))
  }

  @ViewBuilder private var plan: some View {
    if readOnly {
      date(.doOn, $proposal.draft.plannedDate)
      if let time = proposal.draft.plannedTime {
        Label(MobileTodayCalmCopy.timeRange(start: time.lowerBound, end: time.upperBound), systemImage: "clock")
      }
    } else {
      MobileCaptureDayButton(
        selection: Binding(
          get: { proposal.draft.plannedDate },
          set: { day in
            proposal.draft.plannedDate = day
            if day == nil {
              proposal.draft.plannedTime = nil
              editingTime = false
            }
          }), logicalDay: logicalDay, hasTime: false, replacesDay: true, formRow: true)
      if let day = proposal.draft.plannedDate {
        let rows = MobileTaskTimeRows(
          time: Binding(
            get: { proposal.draft.plannedTime },
            set: { time in
              guard proposal.draft.plannedDate != nil else { return }
              proposal.draft.plannedTime = time
              editingTime = time != nil
            }),
          day: PlannedDayBridge.displayDate(forStorageDate: day), length: proposal.draft.estimatedMinutes
        )
        .environment(\.lorvexProductTimeZone, timeZone)
        if let time = proposal.draft.plannedTime {
          DisclosureGroup(isExpanded: $editingTime) {
            rows
          } label: {
            Label(MobileTodayCalmCopy.timeRange(start: time.lowerBound, end: time.upperBound), systemImage: "clock")
              .accessibilityIdentifier("suggestions.time")
          }
        } else {
          rows
        }
      }
    }
  }

  @ViewBuilder
  private func date(_ kind: MobileTaskField, _ value: Binding<Date?>) -> some View {
    if readOnly, let displayed = value.wrappedValue {
      LabeledContent {
        Text(LorvexDateFormatters.string(displayed, template: "yMMMEd", timeZone: .gmt))
      } label: {
        field(kind)
      }
    } else if let displayed = value.wrappedValue {
      let day = Binding(
        get: { value.wrappedValue ?? displayed },
        set: { if value.wrappedValue != nil { value.wrappedValue = $0 } })
      HStack {
        MobileDateTimeField(Property.label(kind), selection: day, displayedComponents: .date)
          .environment(\.timeZone, .gmt)
        remove(Property.label(kind)) {
          value.wrappedValue = nil
        }
      }
    }
  }

  private func removable(_ text: String, action: @escaping () -> Void) -> some View {
    HStack {
      Text(verbatim: text).textSelection(.enabled)
      Spacer()
      if !readOnly { remove(text, action: action) }
    }
  }

  private func remove(_ text: String, action: @escaping () -> Void) -> some View {
    Button(action: action) {
      Image(systemName: "minus.circle").frame(width: 44, height: 44).contentShape(Rectangle())
    }
    .buttonStyle(.borderless)
    .foregroundStyle(.secondary)
    .accessibilityLabel(Copy.remove + " " + text)
  }
}

/// A partial number must never be accepted as an edit to a suggestion.
private struct SuggestionEstimateSheet: View {
  private typealias Choices = LorvexTaskFieldChoices
  @Environment(\.dismiss) private var dismiss
  @State private var text: String
  private let original: String
  private let scheduled: Int?
  private let apply: (Int?) -> Void

  init(minutes: Int?, scheduled: Int?, apply: @escaping (Int?) -> Void) {
    original = Choices.text(forMinutes: minutes ?? 0)
    _text = State(initialValue: original)
    self.scheduled = scheduled
    self.apply = apply
  }

  var body: some View {
    let value = Choices.estimate(from: text)
    NavigationStack {
      Form {
        MobileTaskLengthEditor(minutesText: $text, scheduledMinutes: scheduled)
      }
      .mobileSheetTitle(Choices.estimateTitle)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          MobileDraftCancelButton(requiresConfirmation: { text != original }, discard: { dismiss() })
        }
        ToolbarItem(placement: .confirmationAction) {
          Button(MobileTaskFieldCopy.done) {
            apply(value)
            dismiss()
          }
          .disabled(value == nil && !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
          .accessibilityIdentifier("suggestions.estimate.done")
        }
      }
    }
    .interactiveDismissDisabled(text != original)
    .mobileCompactEditorSheetPresentation()
  }
}

struct MobileSuggestionDeadline: View {
  let card: TaskSuggestion
  let change: TaskDeadlineChange
  let lists: [LorvexList]

  var body: some View {
    Section {
      VStack(alignment: .leading, spacing: LorvexDesign.Spacing.s) {
        Text(verbatim: card.title).font(.title2.bold())
        Text(verbatim: card.reason).foregroundStyle(.secondary)
          .lineLimit(nil).fixedSize(horizontal: false, vertical: true)
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      .padding(.vertical, LorvexDesign.Spacing.m)
      .listRowBackground(Color.clear)
      .listRowInsets(EdgeInsets())
    }
    Section {
      LabeledContent(Property.label(.list), value: listName(card.listID, in: lists))
      VStack(alignment: .leading, spacing: LorvexDesign.Spacing.s) {
        Text(Property.label(.due)).font(.subheadline).foregroundStyle(.secondary)
        Text(dateLabel(change.before?.asString))
          .strikethrough(change.before != nil).foregroundStyle(.secondary)
        Label(dateLabel(change.after?.asString), systemImage: "arrow.forward").font(.headline)
      }
      if let day = change.planned {
        LabeledContent(
          Copy.plan,
          value: [dateLabel(day.asString), change.time.map(timeLabel)]
            .compactMap { $0 }.joined(separator: " · "))
      }
      if let day = change.available { LabeledContent(Property.label(.hideUntil), value: dateLabel(day.asString)) }
      if let due = change.after, [change.planned, change.available].compactMap({ $0 }).contains(where: { $0 > due }) {
        Label(Copy.conflict, systemImage: "exclamationmark.triangle").foregroundStyle(
          LorvexDesign.Palette.textTint(LorvexDesign.Palette.overdue))
      }
    }
  }
}

struct MobileSuggestionComparison: View {
  let match: TaskSuggestionMatch
  let lists: [LorvexList]

  var body: some View {
    Section {
      Label(Copy.match, systemImage: "square.on.square").font(.headline)
      VStack(alignment: .leading, spacing: LorvexDesign.Spacing.s) {
        Text(verbatim: match.title).font(.headline)
        Text(verbatim: listName(match.listID, in: lists))
        if match.completed { Label(Copy.completed, systemImage: "checkmark.circle") }
        if let day = match.planned { LabeledContent(Property.label(.doOn), value: dateLabel(day)) }
        if let time = match.time { Text(timeLabel(time)) }
        if let day = match.due { LabeledContent(Property.label(.due), value: dateLabel(day)) }
        if let rule = TaskRecurrenceRule.bridgeRule(from: match.recurrence) {
          Label(
            rule.localizedDisplaySummary(anchorDay: match.due.flatMap(LorvexDateFormatters.utcMidnight)),
            systemImage: "repeat")
        } else if match.recurrence == nil {
          Text(Copy.once)
        }
      }
      .font(.subheadline)
    }
  }
}
