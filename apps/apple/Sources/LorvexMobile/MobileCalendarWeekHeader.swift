import LorvexCore
import SwiftUI

/// Week navigation stays in the same place when the person switches between
/// the timetable and its chronological agenda. The range owns the remaining
/// width. A year boundary can wrap the date without moving the controls.
struct MobileCalendarWeekHeader: View {
  let title: String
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
    Group {
      if typeSize > .xLarge {
        VStack(alignment: .leading, spacing: 0) {
          HStack(spacing: LorvexDesign.Spacing.s) {
            paging
            Spacer(minLength: 0)
            modePicker?.fixedSize()
            layoutButton
          }
          // Only the symbols share this cap. The full date below scales freely.
          .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
          dateTitle
        }
      } else {
        HStack(alignment: .top, spacing: LorvexDesign.Spacing.s) {
          dateTitle
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
          modePicker?.fixedSize().frame(minHeight: 44).padding(.trailing, LorvexDesign.Spacing.s)
          paging.fixedSize()
          layoutButton
        }
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(.horizontal, LorvexDesign.Spacing.m)
  }

  private var dateTitle: some View {
    Text(verbatim: title)
      .font(LorvexDesign.Typography.sectionHeader)
      .monospacedDigit()
      .fixedSize(horizontal: false, vertical: true)
      .accessibilityAddTraits(.isHeader)
      .accessibilityIdentifier("mobileCalendar.header")
  }

  private var paging: some View {
    HStack(spacing: 0) {
      Button {
        offset -= 1
      } label: {
        Image(systemName: "chevron.backward").frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
      }
      .disabled(offset <= pageRange.lowerBound)
      .accessibilityLabel(
        String(
          localized: "calendar.nav.previous_week", defaultValue: "Previous week",
          table: "Localizable", bundle: MobileL10n.bundle)
      )
      .accessibilityIdentifier("mobileCalendar.week.previous")
      Button(action: goToToday) {
        Image(systemName: "calendar.badge.clock").frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
      }
      .disabled(isOnToday)
      .accessibilityLabel(
        String(
          localized: "calendar.today", defaultValue: "Today", table: "Localizable",
          bundle: MobileL10n.bundle)
      )
      .accessibilityIdentifier("mobileCalendar.today")
      Button {
        offset += 1
      } label: {
        Image(systemName: "chevron.forward").frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
      }
      .disabled(offset >= pageRange.upperBound)
      .accessibilityLabel(
        String(
          localized: "calendar.nav.next_week", defaultValue: "Next week", table: "Localizable",
          bundle: MobileL10n.bundle)
      )
      .accessibilityIdentifier("mobileCalendar.week.next")
    }
    .font(LorvexDesign.Typography.primaryEmphasis)
    .buttonStyle(.plain)
    .background {
      Capsule().fill(LorvexDesign.Palette.insetFill)
        .padding(.vertical, LorvexDesign.Spacing.xs)
    }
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
