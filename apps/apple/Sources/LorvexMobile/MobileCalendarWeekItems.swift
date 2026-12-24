import LorvexCore
import SwiftUI

/// Resolve the same occurrences in the current store. Spanning bars and
/// lone appointments have their own targets, so they never join this sheet.
struct MobileCalendarWeekItems: Identifiable {
  let id: String
  let date: Date
  var eventIDs: Set<String> = []

  func items(events: [CalendarTimelineEvent], tasks: [LorvexTask], calendar: Calendar)
    -> (events: [CalendarTimelineEvent], tasks: [LorvexTask])
  {
    let day = CalendarGridModel.buildDays(
      rangeStart: date, dayCount: 1, calendar: calendar,
      events: eventIDs.isEmpty ? [] : events.filter { eventIDs.contains($0.id) }, tasks: tasks, dayKeyFor: { _ in id }
    ).first
    return (day?.allDayEvents ?? [], day?.scheduledTasks ?? [])
  }
}

/// A single target keeps a stack of events from hiding the task count.
struct MobileCalendarWeekItemButton: View {
  let day: CalendarGridDay
  let events: [CalendarTimelineEvent]
  let calendar: Calendar
  let open: (MobileCalendarWeekItems) -> Void

  var body: some View {
    let tasks = day.scheduledTasks
    let done = !tasks.isEmpty && tasks.allSatisfy { $0.status == .completed }
    let taskTint = done ? LorvexDesign.Palette.done : LorvexDesign.Palette.accent
    let tint = events.isEmpty ? taskTint : Color.secondary
    Button {
      open(MobileCalendarWeekItems(id: day.dayKey, date: day.date, eventIDs: Set(events.map(\.id))))
    } label: {
      VStack(spacing: LorvexDesign.Spacing.xs) {
        if !events.isEmpty {
          countLabel(events.count, symbol: "calendar", tint: .primary)
        }
        if !tasks.isEmpty {
          countLabel(
            tasks.count, symbol: done ? "checkmark.circle.fill" : "checklist",
            tint: taskTint.mix(with: .primary, by: 0.38))
        }
      }
      .padding(.vertical, LorvexDesign.Spacing.xs)
      .frame(maxWidth: .infinity, minHeight: 32)
      .background(tint.opacity(0.11), in: RoundedRectangle(cornerRadius: LorvexDesign.Radius.s))
      .frame(minHeight: 44)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityLabel(
      MobileCalendarBlockLabel.appendingDay(
        MobileCalendarCounts.label(events: events.count, tasks: tasks.count), of: day.date, calendar: calendar)
    )
    .accessibilityValue(
      done && events.isEmpty
        ? String(
          localized: "task.row.completed.a11y", defaultValue: "Completed",
          table: "Localizable", bundle: MobileL10n.bundle) : ""
    )
    .accessibilityIdentifier(
      events.isEmpty ? "mobileCalendar.week.tasks.\(day.dayKey)" : "mobileCalendar.week.items.\(day.dayKey)")
  }

  private func countLabel(_ count: Int, symbol: String, tint: Color) -> some View {
    let number = Text(count, format: .number).monospacedDigit()
    return ViewThatFits(in: .horizontal) {
      HStack(spacing: LorvexDesign.Spacing.xs) {
        Image(systemName: symbol)
        number
      }.fixedSize()
      HStack(spacing: LorvexDesign.Spacing.hairline) {
        Image(systemName: symbol).imageScale(.small)
        number
      }.fixedSize().font(LorvexDesign.CalendarMetrics.compactBlockText)
      VStack(spacing: 0) {
        Image(systemName: symbol).imageScale(.small)
        number
      }
      .font(LorvexDesign.CalendarMetrics.compactBlockText)
    }
    .font(LorvexDesign.Typography.tertiaryText.weight(.semibold))
    .lineLimit(1)
    .minimumScaleFactor(0.75)
    .foregroundStyle(tint)
  }
}

struct MobileCalendarWeekItemSheet: View {
  let store: MobileStore
  let day: MobileCalendarWeekItems
  let calendar: Calendar
  let select: (MobileCalendarWeekSelection) -> Void
  @Environment(\.dismiss) private var dismiss
  @State private var pending: MobileCalendarEventDeletion.Request?

  var body: some View {
    let items = day.items(
      events: store.calendarTimeline?.events ?? [], tasks: store.calendarScheduledTasks, calendar: calendar)
    NavigationStack {
      List {
        if !items.events.isEmpty {
          Section {
            ForEach(items.events) { event in
              eventRow(event)
            }
          } header: {
            Text(MobileCalendarCounts.label(events: items.events.count, tasks: 0)).textCase(nil)
          }
        }
        if !items.tasks.isEmpty {
          Section {
            ForEach(items.tasks) { task in
              MobileCalendarWeekTaskRow(store: store, task: task, dayKey: day.id) { select(.task($0)) }
            }
          } header: {
            Text(MobileCalendarCounts.label(events: 0, tasks: items.tasks.count)).textCase(nil)
          }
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
      .onChange(of: items.tasks.isEmpty && items.events.isEmpty, initial: true) { _, empty in
        if empty { dismiss() }
      }
    }
    .mobileCalendarWeekSheet(rowCount: items.events.count + items.tasks.count)
  }

  private func eventRow(_ event: CalendarTimelineEvent) -> some View {
    let deletion = MobileCalendarEventDeletion(
      pending: $pending, deleteEvent: { await store.deleteCalendarEvent($0) },
      deleteScoped: { await store.deleteScopedCalendarEvent($0, scope: $1) })
    return Button {
      select(.event(event))
    } label: {
      MobileCalendarAgendaRow(event: event, dayKey: day.id, showsFullTitle: true)
    }
    .buttonStyle(.plain)
    .contextMenu {
      if event.editable {
        Button(role: .destructive) {
          deletion.request(event, on: day.id)
        } label: {
          Label(
            String(localized: "common.delete", defaultValue: "Delete", table: "Localizable", bundle: MobileL10n.bundle),
            systemImage: "trash")
        }
      }
    }
    .mobileCalendarEventDeletion(of: event, on: day.id, deletion)
    .accessibilityIdentifier("mobileCalendar.week.event.\(event.id)")
  }
}

/// Both lists give a task the same completion target and route to its detail.
struct MobileCalendarWeekTaskRow: View {
  let store: MobileStore
  let task: LorvexTask
  let dayKey: String
  let open: (LorvexTask) -> Void
  @State private var isBlocked = false

  var body: some View {
    let toggle: () async -> Void = { await store.toggleTaskCompletion(task) }
    HStack(alignment: .top, spacing: LorvexDesign.Spacing.m) {
      MobileTaskCompletionCircle(
        task: task, isMutating: store.taskIsMutating(task.id), complete: toggle, reopen: toggle
      )
      .accessibilityIdentifier("mobileCalendar.week.toggle.\(task.id)")

      MobileCalendarTaskButton(
        task: task, isBlocked: isBlocked, dayKey: dayKey, open: { open(task) }
      )
      .accessibilityIdentifier("mobileCalendar.week.open.\(task.id)")
    }
    .task(id: store.taskWorkspaceRevision) {
      isBlocked = await !store.blockedTaskIDs(in: [task]).isEmpty
    }
  }
}
