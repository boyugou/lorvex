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
                store: store, task: block.task, dayKey: group.dayKey,
                time: lorvexClockRangeLabel(startMinutes: block.startMin, endMinutes: block.endMin)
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
    // Room for the date, section header and up to five rows, including
    // a wrapped title. Larger groups scroll or expand to full height.
    .mobileCompactEditorSheetPresentation(cardHeight: 130 + 76 * CGFloat(min(5, group.entries.count)))
  }

  private func eventRow(_ block: CalendarGridTimedBlock) -> some View {
    Button {
      select(.event(block.event))
    } label: {
      HStack(alignment: .top, spacing: LorvexDesign.Spacing.s) {
        Image(systemName: "calendar")
          .font(.title3)
          .foregroundStyle(LorvexDesign.Palette.eventTint(block.event.color).mix(with: .primary, by: 0.35))
          .frame(width: 44, height: 44)
          .accessibilityHidden(true)
        VStack(alignment: .leading, spacing: LorvexDesign.Spacing.xs) {
          Text(userContent: block.event.title)
            .font(LorvexDesign.Typography.primaryEmphasis)
            .fixedSize(horizontal: false, vertical: true)
          if let time = block.rangeLabel ?? block.timeLabel {
            Text(time)
              .font(LorvexDesign.Typography.secondaryText)
              .foregroundStyle(.secondary)
          }
        }
        .multilineTextAlignment(.leading)
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
      }
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityIdentifier("mobileCalendar.conflicts.event.\(block.id)")
  }
}
