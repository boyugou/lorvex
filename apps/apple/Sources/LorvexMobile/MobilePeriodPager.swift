import LorvexCore
import SwiftUI

/// The middle action always returns to the period containing today.
struct MobilePeriodPager: View {
  enum Step: String {
    case day, week, month

    var previousTitle: String {
      switch self {
      case .day:
        String(
          localized: "calendar.nav.previous_day", defaultValue: "Previous day", table: "Localizable",
          bundle: MobileL10n.bundle)
      case .week:
        String(
          localized: "calendar.nav.previous_week", defaultValue: "Previous week", table: "Localizable",
          bundle: MobileL10n.bundle)
      case .month:
        String(
          localized: "calendar.nav.previous_month", defaultValue: "Previous month", table: "Localizable",
          bundle: MobileL10n.bundle)
      }
    }

    var nextTitle: String {
      switch self {
      case .day:
        String(
          localized: "calendar.nav.next_day", defaultValue: "Next day", table: "Localizable", bundle: MobileL10n.bundle)
      case .week:
        String(
          localized: "calendar.nav.next_week", defaultValue: "Next week", table: "Localizable",
          bundle: MobileL10n.bundle)
      case .month:
        String(
          localized: "calendar.nav.next_month", defaultValue: "Next month", table: "Localizable",
          bundle: MobileL10n.bundle)
      }
    }
  }

  let today: Date
  let step: Step
  let identifier: String
  let canGoBack: Bool
  let canGoForward: Bool
  let isOnToday: Bool
  let previous: () -> Void
  let goToToday: () -> Void
  let next: () -> Void
  var todayLabel: String?

  var body: some View {
    HStack(spacing: 0) {
      Button(action: previous) {
        Image(systemName: "chevron.backward").frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
      }
      .disabled(!canGoBack)
      .accessibilityLabel(step.previousTitle)
      .accessibilityIdentifier("\(identifier).\(step.rawValue).previous")
      Button(action: goToToday) {
        TodayGlyph(today: today)
          .frame(minWidth: 44, minHeight: 44)
          .contentShape(Rectangle())
      }
      .disabled(isOnToday)
      .accessibilityLabel(
        todayLabel
          ?? String(
            localized: "calendar.today", defaultValue: "Today", table: "Localizable",
            bundle: MobileL10n.bundle)
      )
      .accessibilityIdentifier("\(identifier).today")
      Button(action: next) {
        Image(systemName: "chevron.forward").frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
      }
      .disabled(!canGoForward)
      .accessibilityLabel(step.nextTitle)
      .accessibilityIdentifier("\(identifier).\(step.rawValue).next")
    }
    .font(LorvexDesign.Typography.primaryEmphasis)
    .buttonStyle(.plain)
    .background {
      Capsule().fill(LorvexDesign.Palette.insetFill)
        .padding(.vertical, LorvexDesign.Spacing.xs)
    }
  }
}

/// The destination stays the workspace's today as the visible pages change.
private struct TodayGlyph: View {
  let today: Date
  @ScaledMetric(relativeTo: .body) private var side: CGFloat = 20

  var body: some View {
    let outline = RoundedRectangle(cornerRadius: side / 5, style: .continuous)
    Text(verbatim: LorvexDateFormatters.dayNumber(today, timeZone: Calendar.current.timeZone))
      .font(.caption2.weight(.bold).monospacedDigit())
      .lineLimit(1)
      .minimumScaleFactor(0.75)
      .padding(.top, side / 5)
      .frame(width: side, height: side)
      .overlay(alignment: .top) { Rectangle().fill(.foreground).frame(height: side / 4) }
      .clipShape(outline)
      .overlay { outline.strokeBorder(lineWidth: side / 12) }
  }
}

/// Day and Week keep the page controls in the same place, independent
/// of date length. At larger sizes the heading gets the full line.
struct MobileReviewPeriodHeader<DateButton: View>: View {
  @Environment(\.dynamicTypeSize) private var typeSize
  let pager: MobilePeriodPager
  let dateButton: DateButton

  var body: some View {
    let controls = pager.dynamicTypeSize(...DynamicTypeSize.xxxLarge).fixedSize()
    Group {
      if typeSize > .xLarge {
        VStack(alignment: .leading, spacing: LorvexDesign.Spacing.s) {
          controls
          dateButton
        }
        .padding(.bottom, LorvexDesign.Spacing.s)
      } else {
        HStack(alignment: .top, spacing: LorvexDesign.Spacing.s) {
          dateButton
          controls
        }
      }
    }
    .frame(maxWidth: LorvexDesign.TextColumn.page, alignment: .leading)
  }
}
