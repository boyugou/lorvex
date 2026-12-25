import LorvexCore
import SwiftUI

/// The agenda list: each listed day's events and tasks under a header naming
/// the day, in the day's reading order (``MobileCalendarAgendaDay/entries``;
/// see ``MobileCalendarAgendaDay/listed(_:todayKey:pinnedDayKey:)`` for which
/// days are listed). An event the clock has passed steps back (its glyph
/// fades and its title turns secondary), the way Today treats the schedule
/// rows it has cleared; a task keeps full strength until it is done, since an
/// unfinished one still needs doing. A task row completes, swipes, and
/// long-presses as every task row does, and drags onto a calendar day to
/// plan it there. An event row opens its editor on a tap, or its detail when a
/// device calendar owns the event; its context menu edits or deletes it, and a swipe deletes it, and the delete asks first at
/// the row (``MobileCalendarEventDeletion``). A free today, or a free pinned day, reads
/// "Nothing planned"; so does an agenda with no day to list.
struct MobileCalendarAgendaPanel: View {
  @Environment(\.dynamicTypeSize) private var typeSize

  /// Where the agenda stands: `.beside` the grid, a sidebar list on its own
  /// grouped background, as beside an iPad's grid; or `.under` it, a plain
  /// list that continues the grid's surface, as under the month grid of an
  /// upright phone.
  enum Placement {
    case beside
    case under
  }

  /// Every visible day, in order; the panel picks the ones it lists.
  let days: [MobileCalendarAgendaDay]
  var searchQuery = ""
  /// The logical today as `yyyy-MM-dd`.
  let todayKey: String
  /// A day as `yyyy-MM-dd` listed even when it is free, like today: the day
  /// a month grid has chosen. Nil lists only today and the days with entries.
  var pinnedDayKey: String? = nil
  var placement: Placement = .beside
  var selectDay: ((Date) -> Void)? = nil
  /// The current time in minutes since midnight, or `nil` when unknown.
  let nowMinutes: Int?
  let calendar: Calendar
  /// Whether an event edit or delete is in flight.
  let isMutating: Bool
  let editEvent: (CalendarTimelineEvent) -> Void
  /// Deletes an event that does not repeat, once its row's confirmation is
  /// accepted.
  let deleteEvent: (CalendarTimelineEvent) async -> Bool
  /// Deletes the occurrences of a repeating event that the row's choice names.
  let deleteScopedEvent: (CalendarTimelineEvent, CalendarEventEditScope) async -> Bool
  let openTask: (LorvexTask) -> Void
  /// The completion, start/pause, and defer actions of a task's row.
  let taskActions: (LorvexTask) -> MobileTaskRowActions
  /// Whether a change to the task is in flight.
  let taskIsMutating: (LorvexTask.ID) -> Bool
  /// Whether the task waits on an unfinished task, so its row reads Blocked
  /// and offers no Start.
  let taskIsBlocked: (LorvexTask.ID) -> Bool
  /// The deletion a row is asking about, shared by every row so one question
  /// shows at a time.
  @State private var eventPendingDeletion: MobileCalendarEventDeletion.Request?

  var body: some View {
    styledList
      // Reset only the list when Month selects a new date. Keep the store's
      // blocked-task cache and preserve the offset when folding the same day.
      .id(pinnedDayKey)
      .navigationTitle(
        String(
          localized: "calendar.agenda", defaultValue: "Agenda", table: "Localizable",
          bundle: MobileL10n.bundle)
      )
      .accessibilityIdentifier("mobileCalendar.agendaPanel")
  }

  private var deletion: MobileCalendarEventDeletion {
    MobileCalendarEventDeletion(
      pending: $eventPendingDeletion, deleteEvent: deleteEvent, deleteScoped: deleteScopedEvent)
  }

  @ViewBuilder
  private var styledList: some View {
    switch placement {
    case .beside: list.listStyle(.sidebar)
    case .under:
      list.listStyle(.plain)
        // The plain list's opening gap would float the day's header well
        // below the grid it continues.
        .contentMargins(.top, LorvexDesign.Spacing.xs, for: .scrollContent)
        // Leave a visible gap between the last tappable row and the tab bar,
        // including when a large title and time wrap onto several lines.
        .contentMargins(.bottom, LorvexDesign.Spacing.m, for: .scrollContent)
    }
  }

  private var list: some View {
    List {
      ForEach(listedDays) { day in
        Section {
          if day.isEmpty {
            nothingPlannedRow
          }
          ForEach(day.entries) { entry in
            switch entry {
            case .event(let event):
              eventRow(
                event, day: day,
                isPast: day.hasPassed(event, todayKey: todayKey, nowMinutes: nowMinutes, now: Date()))
            case .task(let task):
              MobileCalendarAgendaTaskRow(
                task: task, dayKey: day.key, isMutating: taskIsMutating(task.id),
                isBlocked: taskIsBlocked(task.id),
                clock: typeSize.isAccessibilitySize ? nil : MobileAgendaClock(task: task, day: day.key),
                actions: taskActions(task),
                open: {
                  selectDay?(day.date)
                  openTask(task)
                })
            }
          }
          // The rows already pad their own touch areas. Adding the default
          // list padding twice crowds the last entry under the tab bar.
          .listRowInsets(
            placement == .under
              ? EdgeInsets(
                top: LorvexDesign.Spacing.xs, leading: LorvexDesign.Spacing.l,
                bottom: LorvexDesign.Spacing.xs, trailing: LorvexDesign.Spacing.l) : nil)
        } header: {
          MobileAgendaHeading(name: dayTitle(day), dateText: dateLine(day.date))
        }
        .id(day.key)
      }

      if listedDays.isEmpty {
        Section { nothingPlannedRow }
      }
    }
  }

  private func eventRow(_ event: CalendarTimelineEvent, day: MobileCalendarAgendaDay, isPast: Bool) -> some View {
    let dayKey = day.key
    return Button {
      selectDay?(day.date)
      editEvent(event)
    } label: {
      MobileCalendarAgendaRow(
        event: event, dayKey: dayKey, isPast: isPast, searchQuery: searchQuery,
        clock: typeSize.isAccessibilitySize ? nil : MobileAgendaClock(event: event, day: dayKey))
    }
    .buttonStyle(.plain)
    .lorvexRowHoverEffect()
    .contextMenu {
      if event.editable {
        Button {
          selectDay?(day.date)
          editEvent(event)
        } label: {
          Label(
            String(
              localized: "common.edit", defaultValue: "Edit", table: "Localizable",
              bundle: MobileL10n.bundle), systemImage: "pencil")
        }
        .disabled(isMutating)

        Button(role: .destructive) {
          deletion.request(event, on: dayKey)
        } label: {
          Label(
            String(
              localized: "common.delete", defaultValue: "Delete", table: "Localizable",
              bundle: MobileL10n.bundle), systemImage: "trash")
        }
        .disabled(isMutating)
      }
    }
    // No `destructive` role: that role collapses the row when the button is
    // tapped, and the confirmation attached to the row would close with it.
    .swipeActions(edge: .trailing, allowsFullSwipe: false) {
      if event.editable {
        Button {
          deletion.request(event, on: dayKey)
        } label: {
          Label(
            String(
              localized: "common.delete", defaultValue: "Delete", table: "Localizable",
              bundle: MobileL10n.bundle), systemImage: "trash")
        }
        .mobileDestructiveSwipeStyle()
        .disabled(isMutating)
        .accessibilityIdentifier("mobileCalendar.agenda.delete.\(event.id)")
      }
    }
    .mobileCalendarEventDeletion(of: event, on: dayKey, deletion)
  }

  private var listedDays: [MobileCalendarAgendaDay] {
    MobileCalendarAgendaDay.listed(days, todayKey: todayKey, pinnedDayKey: pinnedDayKey)
  }

  private var nothingPlannedRow: some View {
    Text(
      String(
        localized: "calendar.agenda.empty", defaultValue: "Nothing planned", table: "Localizable",
        bundle: MobileL10n.bundle)
    )
    .font(LorvexDesign.Typography.secondaryText)
    .foregroundStyle(.secondary)
    .padding(.vertical, LorvexDesign.Spacing.s)
    .accessibilityIdentifier("mobileCalendar.agenda.empty")
  }

  /// The day's date, without the year inside the current year: the week
  /// header above already names it.
  private func dateLine(_ date: Date) -> String {
    calendar.isDate(date, equalTo: Date(), toGranularity: .year)
      ? LorvexDateFormatters.string(date, template: "MMMd", timeZone: calendar.timeZone)
      : LorvexDateFormatters.string(date, dateStyle: .medium, timeZone: calendar.timeZone)
  }

  /// "Today" on the logical today, the day the week strips mark, else the
  /// weekday.
  private func dayTitle(_ day: MobileCalendarAgendaDay) -> String {
    if day.key == todayKey {
      return String(
        localized: "calendar.today", defaultValue: "Today", table: "Localizable",
        bundle: MobileL10n.bundle)
    }
    return LorvexDateFormatters.string(
      day.date, template: "EEEE", timeZone: calendar.timeZone, position: .leading)
  }
}

struct MobileAgendaHeading: View {
  let name: String
  let dateText: String
  var highlighted = false

  var body: some View {
    let title = Text(verbatim: name)
      .font(LorvexDesign.Typography.primaryEmphasis)
      .foregroundStyle(highlighted ? LorvexDesign.Palette.textTint(LorvexDesign.Palette.accent) : .primary)
    let date = Text(verbatim: dateText)
      .font(LorvexDesign.Typography.secondaryText)
      .foregroundStyle(Color.primary.opacity(0.72))
    return ViewThatFits(in: .horizontal) {
      HStack(alignment: .firstTextBaseline, spacing: LorvexDesign.Spacing.s) {
        title
        date
      }
      .fixedSize(horizontal: true, vertical: false)
      VStack(alignment: .leading, spacing: LorvexDesign.Spacing.xxs) {
        title
        date
      }
      .fixedSize(horizontal: false, vertical: true)
    }
    .textCase(nil)
    .accessibilityElement(children: .combine)
    .accessibilityAddTraits(.isHeader)
  }
}
