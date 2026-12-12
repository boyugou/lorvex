import LorvexCore
import SwiftUI

/// Week navigation stays in the same place when the person switches between
/// the timetable and its chronological agenda. Compact screens keep the
/// date on its own row so changing weeks cannot move the buttons.
struct MobileCalendarWeekHeader: View {
  let title: String
  let showsAgenda: Bool
  @Binding var offset: Int
  let pageRange: ClosedRange<Int>
  let isOnToday: Bool
  let goToToday: () -> Void
  let toggleLayout: () -> Void
  @Environment(\.horizontalSizeClass) private var horizontalSizeClass
  @Environment(\.dynamicTypeSize) private var typeSize

  var body: some View {
    Group {
      if horizontalSizeClass == .regular && !typeSize.isAccessibilitySize {
        HStack(spacing: LorvexDesign.Spacing.m) {
          dateTitle.layoutPriority(1)
          controls
        }
      } else {
        VStack(alignment: .leading, spacing: 0) {
          // An accessible date may take several lines. Put the controls
          // above it so paging keeps the next tap in the same place.
          if typeSize.isAccessibilitySize {
            controls
            dateTitle
          } else {
            dateTitle
            controls
          }
        }
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(.horizontal, LorvexDesign.Spacing.m)
  }

  private var dateTitle: some View {
    Text(title)
      .font(LorvexDesign.Typography.primaryEmphasis)
      .lineLimit(typeSize.isAccessibilitySize ? nil : 1)
      .fixedSize(horizontal: false, vertical: true)
      .minimumScaleFactor(0.8)
      .accessibilityAddTraits(.isHeader)
      .accessibilityIdentifier("mobileCalendar.header")
  }

  private var controls: some View {
    HStack(spacing: LorvexDesign.Spacing.xs) {
      Button {
        offset -= 1
      } label: {
        Image(systemName: "chevron.backward").frame(minWidth: 44, minHeight: 44)
      }
      .disabled(offset <= pageRange.lowerBound)
      .accessibilityLabel(
        String(
          localized: "calendar.nav.previous_week", defaultValue: "Previous week",
          table: "Localizable", bundle: MobileL10n.bundle)
      )
      .accessibilityIdentifier("mobileCalendar.week.previous")
      Button {
        offset += 1
      } label: {
        Image(systemName: "chevron.forward").frame(minWidth: 44, minHeight: 44)
      }
      .disabled(offset >= pageRange.upperBound)
      .accessibilityLabel(
        String(
          localized: "calendar.nav.next_week", defaultValue: "Next week", table: "Localizable",
          bundle: MobileL10n.bundle)
      )
      .accessibilityIdentifier("mobileCalendar.week.next")
      Button(action: goToToday) {
        Image(systemName: "calendar.badge.clock").frame(minWidth: 44, minHeight: 44)
      }
      .disabled(isOnToday)
      .accessibilityLabel(
        String(
          localized: "calendar.today", defaultValue: "Today", table: "Localizable",
          bundle: MobileL10n.bundle)
      )
      .accessibilityIdentifier("mobileCalendar.today")
      Spacer(minLength: 0)
      Button(action: toggleLayout) {
        ViewThatFits(in: .horizontal) {
          Label(layoutTitle, systemImage: layoutSymbol)
            .fixedSize(horizontal: true, vertical: false)
          Image(systemName: layoutSymbol)
        }
        .frame(minWidth: 44, minHeight: 44)
      }
      .accessibilityLabel(layoutTitle)
      .accessibilityIdentifier("mobileCalendar.week.layout")
    }
    .buttonStyle(.borderless)
  }

  private var layoutSymbol: String { showsAgenda ? "calendar" : "list.bullet" }

  private var layoutTitle: String {
    if showsAgenda {
      String(
        localized: "calendar.week.time_grid", defaultValue: "Time grid", table: "Localizable",
        bundle: MobileL10n.bundle)
    } else {
      String(
        localized: "calendar.agenda", defaultValue: "Agenda", table: "Localizable",
        bundle: MobileL10n.bundle)
    }
  }
}
