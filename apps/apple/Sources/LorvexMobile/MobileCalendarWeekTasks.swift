import LorvexCore
import SwiftUI

/// Keep the day, not a copy of its rows. A check-in, a new time or a sync
/// can change membership while the sheet is open.
struct MobileCalendarWeekTasks: Identifiable {
  let id: String
  let date: Date

  func tasks(in window: [LorvexTask], calendar: Calendar) -> [LorvexTask] {
    CalendarGridModel.buildDays(
      rangeStart: date, dayCount: 1, calendar: calendar, events: [], tasks: window,
      dayKeyFor: { _ in id }
    ).first?.scheduledTasks ?? []
  }

  static func countLabel(_ count: Int) -> String {
    String(
      localized: "calendar.month.tasks.a11y", defaultValue: "\(count) tasks",
      table: "Localizable", bundle: MobileL10n.bundle)
  }
}

/// The week has room for a task count where several single-line labels
/// would all read alike. Keep the button within the column, even at XXXL.
struct MobileCalendarWeekTaskButton: View {
  let day: CalendarGridDay
  let calendar: Calendar
  let open: (MobileCalendarWeekTasks) -> Void

  var body: some View {
    let tasks = day.scheduledTasks
    let done = tasks.allSatisfy { $0.status == .completed }
    let tint = done ? LorvexDesign.Palette.done : LorvexDesign.Palette.accent
    let count = Text(tasks.count, format: .number).monospacedDigit()
    Button {
      open(MobileCalendarWeekTasks(id: day.dayKey, date: day.date))
    } label: {
      ViewThatFits(in: .horizontal) {
        HStack(spacing: LorvexDesign.Spacing.xs) {
          Image(systemName: done ? "checkmark.circle.fill" : "checklist")
          count
        }
        .fixedSize()
        count
      }
      .font(LorvexDesign.Typography.tertiaryText.weight(.semibold))
      .lineLimit(1)
      .minimumScaleFactor(0.75)
      .foregroundStyle(tint.mix(with: .primary, by: 0.38))
      .frame(maxWidth: .infinity, minHeight: 32)
      .background(tint.opacity(0.11), in: RoundedRectangle(cornerRadius: LorvexDesign.Radius.s))
      .frame(minHeight: 44)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityLabel(
      MobileCalendarBlockLabel.appendingDay(
        MobileCalendarWeekTasks.countLabel(tasks.count), of: day.date, calendar: calendar)
    )
    .accessibilityValue(
      done
        ? String(
          localized: "task.row.completed.a11y", defaultValue: "Completed",
          table: "Localizable", bundle: MobileL10n.bundle) : ""
    )
    .accessibilityIdentifier("mobileCalendar.week.tasks.\(day.dayKey)")
  }
}

/// A focused list above the same week. The time grid stays at its scroll
/// position, and looking at a busy day never changes the saved layout.
struct MobileCalendarWeekTaskSheet: View {
  let store: MobileStore
  let day: MobileCalendarWeekTasks
  let calendar: Calendar
  let open: (LorvexTask) -> Void
  @Environment(\.dismiss) private var dismiss

  var body: some View {
    let tasks = day.tasks(in: store.calendarScheduledTasks, calendar: calendar)
    NavigationStack {
      List {
        Section {
          ForEach(tasks) { task in
            MobileCalendarWeekTaskRow(store: store, task: task, dayKey: day.id, open: open)
          }
        } header: {
          Text(MobileCalendarWeekTasks.countLabel(tasks.count))
            .textCase(nil)
        }
      }
      .listStyle(.plain)
      .contentMargins(.top, LorvexDesign.Spacing.xs, for: .scrollContent)
      .mobileSheetTitle(
        LorvexDateFormatters.string(
          day.date, template: "EEEEMMMd", timeZone: calendar.timeZone)
      )
      .toolbar {
        ToolbarItem(placement: .confirmationAction) {
          Button(
            String(
              localized: "common.done", defaultValue: "Done", table: "Localizable",
              bundle: MobileL10n.bundle)
          ) { dismiss() }
          .accessibilityIdentifier("mobileCalendar.week.tasks.done")
        }
      }
      .onChange(of: tasks.isEmpty) { _, empty in
        if empty { dismiss() }
      }
    }
    .mobileCompactEditorSheetPresentation()
  }
}

/// Both lists give a task the same completion target and route to its detail.
struct MobileCalendarWeekTaskRow: View {
  let store: MobileStore
  let task: LorvexTask
  let dayKey: String
  var time: String? = nil
  let open: (LorvexTask) -> Void

  var body: some View {
    let done = task.status == .completed
    let overdue = LorvexTaskSections.isOverdue(task, logicalDay: store.logicalTodayString)
    let action = MobileTaskActionCopy.completionToggle(isDone: done)
    return HStack(alignment: .top, spacing: LorvexDesign.Spacing.s) {
      Button {
        Task { await store.toggleTaskCompletion(task) }
      } label: {
        LorvexTaskStatusCircle(task: task, isCompleting: false)
          .font(.title3)
          .frame(minWidth: 44, minHeight: 44)
          .contentShape(Rectangle())
      }
      .buttonStyle(.borderless)
      .disabled(store.taskIsMutating(task.id))
      .accessibilityLabel("\(action), \(task.title)")
      .accessibilityIdentifier("mobileCalendar.week.toggle.\(task.id)")

      Button {
        open(task)
      } label: {
        VStack(alignment: .leading, spacing: LorvexDesign.Spacing.xs) {
          Text(userContent: task.title)
            .font(LorvexDesign.Typography.primaryEmphasis)
            .strikethrough(done)
            .foregroundStyle(done ? AnyShapeStyle(.secondary) : AnyShapeStyle(.primary))
            .fixedSize(horizontal: false, vertical: true)
          if let time {
            Text(time)
              .font(LorvexDesign.Typography.secondaryText)
              .foregroundStyle(.secondary)
          }
          if overdue, let due = task.dueDate {
            let phrase = LorvexDayPhrase.phrase(
              for: due, logicalDay: store.logicalTodayString, position: .inline)
            Label(LorvexTaskRowPlan.dueLabel(phrase), systemImage: "clock.badge.exclamationmark")
              .font(LorvexDesign.Typography.secondaryText)
              .foregroundStyle(LorvexDesign.Palette.overdue.mix(with: .primary, by: 0.32))
          } else if time == nil, let subtitle = MobileCalendarAgendaTaskRow.subtitle(for: task, dayKey: dayKey) {
            Text(subtitle)
              .font(LorvexDesign.Typography.secondaryText)
              .foregroundStyle(.secondary)
          }
        }
        .multilineTextAlignment(.leading)
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .accessibilityIdentifier("mobileCalendar.week.open.\(task.id)")
    }
  }
}
