import LorvexCore
import SwiftUI

/// Compare the recorded change before acting. Once committed, show the
/// actual saved values so the historic arrow cannot imply another edit.
struct AssistantEditComparison: View {
  let edit: AssistantTaskEdit
  let result: UndoAIChangeResult?
  let undo: (Set<String>) -> Void
  @State private var omitted: Set<String> = []

  private var selection: Set<String> { edit.restorable.subtracting(omitted) }

  private var undoTitle: String {
    String(
      localized: "habit_detail.history.undo", defaultValue: "Undo", table: "Localizable",
      bundle: LorvexL10n.bundle)
  }

  var body: some View {
    VStack(alignment: .leading, spacing: LorvexDesign.Spacing.m) {
      if edit.allowsSelection && result == nil {
        Text(
          String(
            localized: "assistant.task_edits.choose", defaultValue: "Choose what to undo",
            table: "Localizable", bundle: LorvexL10n.bundle)
        )
        .font(LorvexDesign.Typography.primaryEmphasis)
      }
      if result == nil {
        HStack(spacing: LorvexDesign.Spacing.s) {
          Text(AssistantEditCopy.before).frame(maxWidth: .infinity, alignment: .leading)
          Image(systemName: "arrow.forward").hidden()
          Text(
            String(
              localized: "settings.tab.mcp_host", defaultValue: "Assistant", table: "Localizable",
              bundle: LorvexL10n.bundle)
          )
          .frame(maxWidth: .infinity, alignment: .leading)
        }
        .font(LorvexDesign.Typography.secondaryText)
        .foregroundStyle(.secondary)
      }
      ForEach(edit.fields, id: \.self) { field in
        if let result, let saved = result.task {
          outcome(field, saved: saved, restored: result.reverted.contains(field))
        } else {
          comparison(field)
        }
      }
      if result == nil && edit.canUndo {
        HStack {
          Spacer()
          Button {
            undo(selection)
          } label: {
            Label {
              if edit.allowsSelection {
                Text(verbatim: "\(undoTitle) (\(selection.count.formatted()))")
                  .monospacedDigit()
              } else {
                Text(undoTitle)
              }
            } icon: {
              Image(systemName: "arrow.uturn.backward")
            }
          }
          .disabled(selection.isEmpty)
          .accessibilityIdentifier("assistant.edit.undo")
        }
      }
    }
    .fixedSize(horizontal: false, vertical: true)
    .padding(LorvexDesign.Spacing.m)
    .background(LorvexDesign.Palette.insetFill, in: RoundedRectangle(cornerRadius: LorvexDesign.Radius.card))
  }

  private func outcome(_ field: String, saved: LorvexTask, restored: Bool) -> some View {
    let locked = edit.protected.contains(field) || edit.isDeferral
    return VStack(alignment: .leading, spacing: LorvexDesign.Spacing.xs) {
      HStack(alignment: .firstTextBaseline) {
        Text(label(field)).fontWeight(.medium)
        Spacer()
        if restored {
          Label(AssistantEditCopy.undone, systemImage: "checkmark.circle")
            .foregroundStyle(LorvexDesign.Palette.accent)
        } else {
          Label(AssistantEditCopy.keep, systemImage: locked ? "lock.fill" : "equal")
        }
      }
      .font(LorvexDesign.Typography.secondaryText)
      .foregroundStyle(.secondary)
      value(field, saved).font(LorvexDesign.Typography.primaryText)
    }
    .accessibilityElement(children: .combine)
  }

  private func comparison(_ field: String) -> some View {
    let locked = edit.protected.contains(field)
    return VStack(alignment: .leading, spacing: LorvexDesign.Spacing.xs) {
      if edit.allowsSelection && !locked {
        Toggle(
          isOn: Binding(
            get: { !omitted.contains(field) },
            set: { included in
              if included { omitted.remove(field) } else { omitted.insert(field) }
            }
          )
        ) {
          Text(label(field)).font(LorvexDesign.Typography.primaryEmphasis)
        }
        .toggleStyle(.checkbox)
        .accessibilityLabel(Text("\(undoTitle) \(label(field))"))
        .accessibilityIdentifier("assistant.edit.field." + field)
      } else {
        Text(label(field)).font(LorvexDesign.Typography.secondaryText)
          .fontWeight(.medium).foregroundStyle(.secondary)
      }
      VStack(alignment: .leading, spacing: LorvexDesign.Spacing.xs) {
        HStack(alignment: .firstTextBaseline, spacing: LorvexDesign.Spacing.s) {
          value(field, edit.before)
          Image(systemName: "arrow.forward").foregroundStyle(.tertiary).accessibilityHidden(true)
          value(field, edit.after)
        }
        .font(LorvexDesign.Typography.primaryText)
        .foregroundStyle(locked || omitted.contains(field) ? .secondary : .primary)
        if locked {
          HStack(alignment: .firstTextBaseline) {
            Label(AssistantEditCopy.keep, systemImage: "lock.fill")
              .foregroundStyle(.secondary)
            value(field, edit.current)
          }
          .font(LorvexDesign.Typography.secondaryText)
          .fontWeight(.medium)
        }
      }
      .accessibilityElement(children: .combine)
    }
  }

  private var unavailable: String {
    String(
      localized: "task_detail.dependencies.unavailable", defaultValue: "Unavailable",
      table: "Localizable", bundle: LorvexL10n.bundle)
  }

  private func label(_ field: String) -> String {
    switch field {
    case "title":
      String(
        localized: "tasks.column.title", defaultValue: "Title",
        table: "Localizable", bundle: LorvexL10n.bundle)
    case "notes":
      String(
        localized: "task_detail.notes.title", defaultValue: "Notes",
        table: "Localizable", bundle: LorvexL10n.bundle)
    case "status":
      String(
        localized: "tasks.column.status", defaultValue: "Status",
        table: "Localizable", bundle: LorvexL10n.bundle)
    case "list": TaskDetailSentenceCopy.addList
    case "priority": TaskDetailSentenceCopy.addPriority
    case "estimated_minutes": TaskDetailSentenceCopy.addLength
    case "due_date": TaskDetailSentenceCopy.addDue
    case "planned_date": TaskDetailSentenceCopy.addWhen
    case "available_from": TaskDetailSentenceCopy.addHideUntil
    case "tags": TaskDetailSentenceCopy.addTag
    case "depends_on": TaskDetailSentenceCopy.addWaitsOn
    default: TaskDetailSentenceCopy.addReminder
    }
  }

  private func value(_ field: String, _ task: LorvexTask) -> some View {
    let text = display(field, task)
    return Text(userContent: text.isEmpty ? "—" : text)
      .frame(maxWidth: .infinity, alignment: .leading)
      .textSelection(.enabled)
  }

  private func display(_ field: String, _ task: LorvexTask) -> String {
    func day(_ value: Date?) -> String {
      value.map { LorvexDateFormatters.string($0, template: "yMMMd", timeZone: .gmt) } ?? ""
    }
    switch field {
    case "title": return task.title
    case "notes": return task.notes
    case "status": return task.status.localizedName
    case "list": return task.listID.flatMap { edit.listNames[$0] } ?? unavailable
    case "priority": return task.priority.localizedName
    case "estimated_minutes": return task.estimatedMinutes.map { LorvexDurationFormat.minutes($0) } ?? ""
    case "due_date": return day(task.dueDate)
    case "planned_date":
      let date = day(task.plannedDate)
      guard let time = task.plannedTime else { return date }
      return date + " · " + TodayCalmCopy.timeRange(start: time.lowerBound, end: time.upperBound)
    case "available_from": return day(task.availableFrom)
    case "tags": return task.tags.joined(separator: " · ")
    case "depends_on": return task.dependsOn.map { edit.dependencyTitles[$0] ?? unavailable }.joined(separator: " · ")
    default:
      guard let reminder = task.reminders.first(where: { "reminders." + $0.id == field }) else { return "" }
      return TaskReminderDateTime.displayString(reminderAt: reminder.reminderAt, timeZone: .autoupdatingCurrent)
    }
  }
}
