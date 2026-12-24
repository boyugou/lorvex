import LorvexCore
import SwiftUI

/// Calendar steps through calendar weeks. Review steps through seven-day
/// windows. The middle action always returns to the period containing today.
struct MobileWeekPager: View {
  let identifier: String
  let canGoBack: Bool
  let canGoForward: Bool
  let isOnToday: Bool
  let previous: () -> Void
  let goToToday: () -> Void
  let next: () -> Void

  var body: some View {
    HStack(spacing: 0) {
      Button(action: previous) {
        Image(systemName: "chevron.backward").frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
      }
      .disabled(!canGoBack)
      .accessibilityLabel(
        String(
          localized: "calendar.nav.previous_week", defaultValue: "Previous week",
          table: "Localizable", bundle: MobileL10n.bundle)
      )
      .accessibilityIdentifier("\(identifier).week.previous")
      Button(action: goToToday) {
        Image(systemName: "calendar.badge.clock").frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
      }
      .disabled(isOnToday)
      .accessibilityLabel(
        String(
          localized: "calendar.today", defaultValue: "Today", table: "Localizable",
          bundle: MobileL10n.bundle)
      )
      .accessibilityIdentifier("\(identifier).today")
      Button(action: next) {
        Image(systemName: "chevron.forward").frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
      }
      .disabled(!canGoForward)
      .accessibilityLabel(
        String(
          localized: "calendar.nav.next_week", defaultValue: "Next week", table: "Localizable",
          bundle: MobileL10n.bundle)
      )
      .accessibilityIdentifier("\(identifier).week.next")
    }
    .font(LorvexDesign.Typography.primaryEmphasis)
    .buttonStyle(.plain)
    .background {
      Capsule().fill(LorvexDesign.Palette.insetFill)
        .padding(.vertical, LorvexDesign.Spacing.xs)
    }
  }
}
