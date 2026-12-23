import SwiftUI

/// A list row that pushes `value` when tapped and draws no disclosure chevron.
///
/// `navigationLinkIndicatorVisibility(.hidden)` compiles back to iOS 17, but a
/// list draws the chevron regardless before iOS 26. There the link sits
/// invisible behind the row: the list still pushes it from a tap anywhere on
/// the row, and draws no chevron because the row's own content is not a link.
struct MobileRowLink<Label: View>: View {
  let value: MobileRoute
  @ViewBuilder let label: () -> Label

  var body: some View {
    #if os(iOS)
      if #available(iOS 26, *) {
        link
      } else {
        label()
          .background {
            NavigationLink(value: value) { EmptyView() }
              .opacity(0)
              .accessibilityHidden(true)
          }
          .accessibilityAddTraits(.isButton)
      }
    #else
      link
    #endif
  }

  private var link: some View {
    NavigationLink(value: value, label: label)
      .navigationLinkIndicatorVisibility(.hidden)
  }
}
