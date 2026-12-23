import LorvexCore
import SwiftUI

extension View {
  /// Side margins for a page drawn in a scroll view rather than a list.
  ///
  /// At compact width they are the ones an inset-grouped list keeps, so the
  /// cards stay where they are as the user moves between a page like this and
  /// a list: the system's margins from iOS 26 on (16 pt on most iPhones), and
  /// 20 pt before it. At regular width they are `regular`.
  func mobilePageMargins(regular: CGFloat = LorvexDesign.Spacing.l) -> some View {
    modifier(MobilePageMargins(regular: regular))
  }

  /// Pads the scrolling content of a detail panel (a habit's or a memory
  /// entry's): the page margins, which at regular width are `Spacing.xl`, the
  /// only inset a split's detail pane has, and `Spacing.xl` above and below.
  func mobileDetailPanelPadding() -> some View {
    mobilePageMargins(regular: LorvexDesign.Spacing.xl)
      .padding(.vertical, LorvexDesign.Spacing.xl)
  }
}

private struct MobilePageMargins: ViewModifier {
  let regular: CGFloat
  @Environment(\.horizontalSizeClass) private var horizontalSizeClass

  /// The inset of a list where it is not the system's margin.
  private var listInset: CGFloat? {
    if #available(iOS 26, macOS 26, *) { nil } else { 20 }
  }

  func body(content: Content) -> some View {
    let fixed = horizontalSizeClass == .compact ? listInset : regular
    content
      .scenePadding(fixed == nil ? .horizontal : [])
      .padding(.horizontal, fixed ?? 0)
  }
}
