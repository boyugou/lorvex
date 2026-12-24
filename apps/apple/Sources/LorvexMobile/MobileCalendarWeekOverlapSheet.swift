import LorvexCore
import SwiftUI

/// Open the usual editor or task detail after dismissing this chooser.
enum MobileCalendarWeekSelection {
  case event(CalendarTimelineEvent)
  case task(LorvexTask)
}

struct MobileCalendarWeekOverlapSheet: View {
  let store: MobileStore
  let group: MobileCalendarWeekOverlap
  let calendar: Calendar
  let select: (MobileCalendarWeekSelection) -> Void
  @Environment(\.dismiss) private var dismiss

  private var rows: [MobileCalendarWeekOverlap.Entry] {
    let day = CalendarGridModel.buildDays(
      rangeStart: group.date, dayCount: 1, calendar: calendar,
      events: store.calendarTimeline?.events ?? [], tasks: store.calendarScheduledTasks,
      dayKeyFor: { _ in group.dayKey })
    guard let first = day.first else { return [] }
    return group.current(in: first)
  }

  var body: some View {
    let entries = rows
    NavigationStack {
      List {
        Section {
          ForEach(entries) { entry in
            switch entry {
            case .event(let block):
              eventRow(block)
            case .task(let block):
              MobileCalendarWeekTaskRow(
                store: store, task: block.task, dayKey: group.dayKey
              ) { select(.task($0)) }
            }
          }
        } header: {
          Text(MobileCalendarWeekOverlap.title).textCase(nil)
        }
      }
      .listStyle(.plain)
      .contentMargins(.top, LorvexDesign.Spacing.xs, for: .scrollContent)
      .mobileSheetTitle(
        LorvexDateFormatters.string(
          group.date, template: "EEEEMMMd", timeZone: calendar.timeZone)
      )
      .toolbar {
        ToolbarItem(placement: .confirmationAction) {
          Button(
            String(
              localized: "common.done", defaultValue: "Done", table: "Localizable",
              bundle: MobileL10n.bundle)
          ) { dismiss() }
          .accessibilityIdentifier("mobileCalendar.conflicts.done")
        }
      }
      .onChange(of: entries.isEmpty, initial: true) { _, empty in
        if empty { dismiss() }
      }
    }
    .mobileCalendarWeekSheet(rowCount: group.entries.count)
  }

  private func eventRow(_ block: CalendarGridTimedBlock) -> some View {
    Button {
      select(.event(block.event))
    } label: {
      MobileCalendarAgendaRow(event: block.event, dayKey: group.dayKey, showsFullTitle: true)
    }
    .buttonStyle(.plain)
    .accessibilityIdentifier("mobileCalendar.conflicts.event.\(block.id)")
  }
}

extension View {
  /// Room for the date, section header and up to five rows with wrapped
  /// titles. Larger groups scroll or expand to full height.
  func mobileCalendarWeekSheet(rowCount: Int) -> some View {
    mobileCompactEditorSheetPresentation(cardHeight: 130 + 84 * CGFloat(min(5, rowCount)))
  }
}
