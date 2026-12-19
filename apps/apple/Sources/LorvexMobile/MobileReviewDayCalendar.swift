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
        Button {
          openEvent(event)
        } label: {
          MobileCalendarAgendaRow(event: event, dayKey: date)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("review.day.calendar.event.\(event.id)")
      }
    } label: {
      HStack(spacing: LorvexDesign.Spacing.s) {
        Image(systemName: "calendar")
          .foregroundStyle(LorvexDesign.Palette.Destination.calendar)
          .accessibilityHidden(true)
        Text(MobileTab.calendar.title)
          .font(LorvexDesign.Typography.primaryEmphasis)
          .foregroundStyle(Color.primary)
          .fixedSize(horizontal: false, vertical: true)
        Spacer(minLength: 0)
        Text(events.count, format: .number)
          .font(LorvexDesign.Typography.secondaryText.monospacedDigit())
          .foregroundStyle(Color.primary.opacity(0.72))
          .fixedSize()
      }
      .frame(minHeight: 44)
      .contentShape(Rectangle())
    }
    .padding(.horizontal, LorvexDesign.Spacing.s)
    .lorvexCard(padding: LorvexDesign.Spacing.s)
    .accessibilityIdentifier("review.day.calendar")
  }
}
