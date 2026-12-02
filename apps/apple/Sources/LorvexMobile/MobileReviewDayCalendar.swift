import LorvexCore
import SwiftUI

/// Calendar context for the selected journal day. An empty day takes no space,
/// and a busy day's agenda stays folded until the writer wants to consult it.
struct MobileReviewDayCalendar: View {
  let events: [CalendarTimelineEvent]
  let date: String
  let openEvent: (CalendarTimelineEvent) -> Void

  @State private var isExpanded = false

  var body: some View {
    DisclosureGroup(isExpanded: $isExpanded) {
      ForEach(events) { event in
        Button { openEvent(event) } label: {
          MobileCalendarAgendaRow(event: event, dayKey: date)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("review.day.calendar.event.\(event.id)")
      }
    } label: {
      HStack(spacing: LorvexDesign.Spacing.s) {
        Label(MobileTab.calendar.title, systemImage: "calendar")
          .font(LorvexDesign.Typography.primaryEmphasis)
        Text(events.count, format: .number)
          .font(LorvexDesign.Typography.secondaryText.monospacedDigit())
          .foregroundStyle(.secondary)
      }
      .frame(minHeight: 44)
    }
    .accessibilityIdentifier("review.day.calendar")
  }
}
