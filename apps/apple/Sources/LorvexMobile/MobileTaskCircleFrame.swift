import SwiftUI

/// Frames the leading circle of a task row (the completion circle, the done
/// check, the batch-selection checkbox) and the glyph column other rows line
/// up with it. The frame is 26pt at the default text size and grows with the
/// title3 glyph through XXXL. At accessibility sizes reserve the extra width
/// for the title. Keep the same column for checkboxes and aligned icons.
struct MobileTaskCircleFrame: ViewModifier {
  /// How far the tap target of a circle that acts (completes or reopens its
  /// task) reaches past the frame on each side, which makes it 44pt across at
  /// the default text size. The reach stays inside the gap between the circle
  /// and the title and inside the row's leading inset. The control pads its
  /// label by this much, gives it a rectangular content shape, and takes the
  /// padding back with a negative padding outside the button, so the row is
  /// laid out around the circle's own size.
  static let tapOutset: CGFloat = 9

  /// Task controls align with the first line. Neighbouring icon columns
  /// borrow only their width.
  var alignsWithTitle = true
  static let baseSide: CGFloat = 26
  @ScaledMetric(relativeTo: .title3) private var side: CGFloat = MobileTaskCircleFrame.baseSide

  @ScaledMetric(relativeTo: .body) private var firstLine: CGFloat = 21

  static func columnWidth(_ scaledSide: CGFloat) -> CGFloat {
    // Keep the 26 + 2 × 9 pt completion target even at small text sizes.
    min(max(scaledSide, baseSide), 36)
  }

  func body(content: Content) -> some View {
    let width = Self.columnWidth(side)
    content
      .dynamicTypeSize(.large ... .xxxLarge)
      .frame(width: width, height: alignsWithTitle ? max(width, firstLine) : nil)
  }
}

extension View {
  /// Frames a task row's leading circle, or a column lined up with it; see
  /// ``MobileTaskCircleFrame``.
  func mobileTaskCircleFrame(alignsWithTitle: Bool = true) -> some View {
    modifier(MobileTaskCircleFrame(alignsWithTitle: alignsWithTitle))
  }
}
