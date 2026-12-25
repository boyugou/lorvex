import LorvexCore
import SwiftUI

struct TaskSuggestionEditor: View {
  @Binding var proposal: TaskProposal
  let original: TaskProposal
  let card: TaskSuggestion
  let lists: [LorvexList]
  let zone: TimeZone
  let reminders: SuggestionReminderReview
  private typealias Copy = TaskDetailSentenceCopy

  @FocusState private var writingNote: Bool
  @State private var editingEstimate = false

  var body: some View {
    VStack(alignment: .leading, spacing: LorvexDesign.Spacing.s) {
      destinations
      Grid(alignment: .leading, horizontalSpacing: LorvexDesign.Spacing.m, verticalSpacing: LorvexDesign.Spacing.xs) {
        GridRow {
          Text(Copy.addWhen).foregroundStyle(.secondary)
          dateField(Copy.addWhen, $proposal.draft.plannedDate, isPlan: true)
        }
        if let day = proposal.draft.plannedDate {
          GridRow {
            Text(
              String(
                localized: "date_chip.time", defaultValue: "Time", table: "Localizable",
                bundle: LorvexL10n.bundle)
            ).foregroundStyle(.secondary)
            TaskPlanTimeRow(
              time: proposal.draft.plannedTime,
              newTime: LorvexTaskFieldChoices.newTime(
                length: proposal.draft.estimatedMinutes, plannedDay: day, timeZone: zone)
            ) { time in
              if proposal.draft.plannedDate != nil { proposal.draft.plannedTime = time }
            }
            .fixedSize()
          }
        }
        GridRow {
          Text(Copy.addLength).foregroundStyle(.secondary)
          estimate
        }
        GridRow {
          Text(Copy.addDue).foregroundStyle(.secondary)
          if proposal.draft.recurrence != nil, let start = proposal.draft.dueDate {
            Text(LorvexDateFormatters.string(start, template: "yMMMEd", timeZone: .gmt))
              .padding(.horizontal, LorvexDesign.Spacing.s)
              .frame(minHeight: 26)
          } else {
            dateField(Copy.addDue, $proposal.draft.dueDate)
          }
        }
        ForEach(Array(proposal.reminders.enumerated()), id: \.offset) { index, time in
          GridRow(alignment: .firstTextBaseline) {
            Text(Copy.addReminder).foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: LorvexDesign.Spacing.xs) {
              HStack(spacing: LorvexDesign.Spacing.xs) {
                LorvexDateChip(
                  date: time, placeholder: Copy.addReminder, includesTime: true,
                  accessibilityName: Copy.addReminder
                ) { selected in
                  guard proposal.reminders.indices.contains(index) else { return }
                  proposal.reminders[index] = selected
                }
                .environment(\.timeZone, zone)
                .lorvexClockLocale()
                LorvexIconButton(
                  systemImage: "minus.circle",
                  label: String(
                    localized: "task_detail.reminders.remove", defaultValue: "Remove Reminder",
                    table: "Localizable", bundle: LorvexL10n.bundle)
                ) { proposal.reminders.remove(at: index) }
                .accessibilityValue(LorvexDateFormatters.dayAndClockTime(time, timeZone: zone))
              }
              if let problem = reminders.problems[index] {
                Label {
                  Text(problem.message)
                } icon: {
                  Image(systemName: "exclamationmark.circle").foregroundStyle(LorvexDesign.Palette.overdue)
                }
                .fixedSize(horizontal: false, vertical: true)
              }
            }
          }
        }
        if proposal.draft.availableFrom != nil {
          GridRow {
            Text(Copy.addHideUntil).foregroundStyle(.secondary)
            dateField(Copy.addHideUntil, $proposal.draft.availableFrom)
          }
        }
      }
      if let rule = original.draft.recurrence {
        Toggle(
          isOn: Binding(
            get: { proposal.draft.recurrence != nil },
            set: { enabled in
              proposal.draft.recurrence = enabled ? rule : nil
              if enabled { proposal.draft.dueDate = original.draft.dueDate }
            })
        ) {
          Label(rule.localizedDisplaySummary(anchorDay: original.draft.dueDate), systemImage: "repeat")
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .toggleStyle(.switch)
        .controlSize(.small)
      }
      extras
      TextField(
        String(
          localized: "task_detail.notes.title", defaultValue: "Notes", table: "Localizable",
          bundle: LorvexL10n.bundle), text: $proposal.draft.notes, axis: .vertical
      )
      .textFieldStyle(.plain)
      .focused($writingNote)
      .padding(LorvexDesign.Spacing.s)
      .workspaceWritingSurface(focused: writingNote)
      if !original.checklist.isEmpty {
        VStack(alignment: .leading, spacing: LorvexDesign.Spacing.xxs) {
          Text(
            String(
              localized: "task_detail.checklist.title", defaultValue: "Checklist", table: "Localizable",
              bundle: LorvexL10n.bundle)
          ).fontWeight(.semibold)
          SuggestionChecklistRows(
            original: original.checklist, retained: $proposal.checklist,
            remove: String(
              localized: "task_detail.checklist.remove_item", defaultValue: "Remove Checklist Item",
              table: "Localizable", bundle: LorvexL10n.bundle),
            restore: String(
              localized: "habits.row.restore", defaultValue: "Restore",
              table: "Localizable", bundle: LorvexL10n.bundle)
          )
          .id(card.id)
        }
        .padding(.top, LorvexDesign.Spacing.xs)
      }
    }
  }

  private var destinations: some View {
    let destination = lists.first { $0.id == proposal.draft.listID }
    let unavailable = String(
      localized: "task_detail.dependencies.unavailable", defaultValue: "Unavailable",
      table: "Localizable", bundle: LorvexL10n.bundle)
    return HStack(spacing: LorvexDesign.Spacing.s) {
      Menu {
        Picker(Copy.addList, selection: $proposal.draft.listID) {
          if destination == nil { Text(unavailable).tag(proposal.draft.listID) }
          ForEach(lists) { list in LorvexListMenuLabel(list: list).tag(Optional(list.id)) }
        }.pickerStyle(.inline)
      } label: {
        menuLabel(destination?.displayName ?? unavailable, symbol: "list.bullet")
      }
      .accessibilityLabel(Copy.addList)
      .accessibilityValue(Text(userContent: destination?.displayName ?? unavailable))
      Menu {
        Picker(Copy.addPriority, selection: $proposal.draft.priority) {
          ForEach(LorvexTask.Priority.allCases, id: \.self) { priority in
            Text(priority.localizedName).tag(priority)
          }
        }.pickerStyle(.inline)
      } label: {
        menuLabel(proposal.draft.priority.localizedPhrase, symbol: "exclamationmark.circle")
      }
      .fixedSize()
    }
    .menuStyle(.button)
    .buttonStyle(.plain)
    .menuIndicator(.hidden)
  }

  private func menuLabel(_ text: String, symbol: String) -> some View {
    HStack(spacing: LorvexDesign.Spacing.sm) {
      Image(systemName: symbol).accessibilityHidden(true)
      Text(userContent: text).lineLimit(1)
      Image(systemName: "chevron.down").imageScale(.small).foregroundStyle(.secondary).accessibilityHidden(true)
    }
    .padding(.horizontal, LorvexDesign.Spacing.s)
    .frame(minHeight: 28)
    .background(LorvexDesign.Palette.insetFill, in: Capsule())
    .contentShape(Capsule())
    .help(text)
  }

  private var estimate: some View {
    let minutes = proposal.draft.estimatedMinutes
    let empty = String(
      localized: "task_detail.picker.no_length", defaultValue: "No Estimate", table: "Localizable",
      bundle: LorvexL10n.bundle)
    return Button {
      editingEstimate = true
    } label: {
      HStack(spacing: LorvexDesign.Spacing.sm) {
        Text(minutes.map { LorvexDurationFormat.minutes($0) } ?? empty)
          .foregroundStyle(minutes == nil ? .secondary : .primary)
        Image(systemName: "chevron.down").imageScale(.small).foregroundStyle(.secondary)
      }
      .padding(.horizontal, LorvexDesign.Spacing.s)
      .frame(minHeight: 28)
      .background(LorvexDesign.Palette.insetFill, in: Capsule())
      .contentShape(Capsule())
    }
    .buttonStyle(.plain)
    .accessibilityLabel(Copy.addLength)
    .accessibilityValue(minutes.map { LorvexDurationFormat.minutes($0, style: .spoken) } ?? empty)
    .accessibilityIdentifier("suggestions.estimate")
    .popover(isPresented: $editingEstimate) {
      TaskDetailLengthPicker(
        minutesText: Binding(
          get: { LorvexTaskFieldChoices.text(forMinutes: proposal.draft.estimatedMinutes ?? 0) },
          set: { proposal.draft.estimatedMinutes = LorvexTaskFieldChoices.estimate(from: $0) }),
        scheduledMinutes: proposal.draft.plannedTime?.count
      )
      .padding(LorvexDesign.Spacing.m)
    }
  }

  @ViewBuilder private var extras: some View {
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
  }

  private func removable(_ title: String, action: @escaping () -> Void) -> some View {
    HStack(spacing: LorvexDesign.Spacing.xxs) {
      Text(userContent: title)
      LorvexIconButton(
        systemImage: "minus.circle",
        label: String(
          localized: "common.clear", defaultValue: "Clear", table: "Localizable",
          bundle: LorvexL10n.bundle), action: action
      )
      .accessibilityValue(Text(userContent: title))
    }
  }

  private func dateField(_ title: String, _ date: Binding<Date?>, isPlan: Bool = false) -> some View {
    LorvexDateChip(
      date: date.wrappedValue.map { PlannedDayBridge.displayDate(forStorageDate: $0, timeZone: zone) },
      placeholder: String(
        localized: "task_detail.picker.no_date", defaultValue: "No Date", table: "Localizable",
        bundle: LorvexL10n.bundle),
      accessibilityName: title,
      onClear: date.wrappedValue == nil
        ? nil
        : {
          date.wrappedValue = nil
          if isPlan { proposal.draft.plannedTime = nil }
        }
    ) { local in
      date.wrappedValue = PlannedDayBridge.storageDate(forLocalInstant: local, timeZone: zone)
    }
    .environment(\.timeZone, zone)
  }
}
