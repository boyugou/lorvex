import LorvexCore
import SwiftUI

/// Week navigation stays in the same place when the person switches between
/// the timetable and its chronological agenda. The range owns the remaining
/// width. A year boundary can wrap the date without moving the controls.
struct MobileCalendarWeekHeader: View {
  let title: String
  let selectedDay: Date
  let today: Date
  let choose: (Date) -> Void
  let showsAgenda: Bool
  @Binding var offset: Int
  let pageRange: ClosedRange<Int>
  let isOnToday: Bool
  var modePicker: MobileCalendarModePicker? = nil
  let goToToday: () -> Void
  let toggleLayout: () -> Void
  @Environment(\.horizontalSizeClass) private var horizontalSizeClass
  @Environment(\.dynamicTypeSize) private var typeSize

  var body: some View {
    MobileCalendarHeaderRow(
      title: title, selectedDay: selectedDay, today: today, choose: choose,
      paging: MobilePeriodPager(
        today: today, step: .week, identifier: "mobileCalendar", canGoBack: offset > pageRange.lowerBound,
        canGoForward: offset < pageRange.upperBound, isOnToday: isOnToday,
        previous: { offset -= 1 }, goToToday: goToToday, next: { offset += 1 }),
      modePicker: modePicker
    ) { layoutButton }
  }

  private var layoutButton: some View {
    Button(action: toggleLayout) {
      Group {
        if horizontalSizeClass == .regular && typeSize <= .xLarge {
          ZStack {
            Label(agendaTitle, systemImage: "list.bullet").opacity(showsAgenda ? 0 : 1)
            Label(gridTitle, systemImage: "calendar").opacity(showsAgenda ? 1 : 0)
          }
          .lineLimit(1)
          .padding(.horizontal, LorvexDesign.Spacing.s)
        } else {
          Image(systemName: layoutSymbol)
        }
      }
      .font(LorvexDesign.Typography.primaryEmphasis)
      .frame(minWidth: 44, minHeight: 44)
      .contentShape(Rectangle())
    }
    .buttonStyle(.borderless)
    .accessibilityLabel(layoutTitle)
    .accessibilityIdentifier("mobileCalendar.week.layout")
  }

  private var layoutSymbol: String { showsAgenda ? "calendar" : "list.bullet" }

  private var layoutTitle: String { showsAgenda ? gridTitle : agendaTitle }

  private var gridTitle: String {
    String(
      localized: "calendar.week.time_grid", defaultValue: "Time grid", table: "Localizable",
      bundle: MobileL10n.bundle)
  }

  private var agendaTitle: String {
    String(
      localized: "calendar.agenda", defaultValue: "Agenda", table: "Localizable",
      bundle: MobileL10n.bundle)
  }
}
