import SwiftUI

extension View {
  /// The width of a Day / Week / Month switch: what its words need, with room for a thumb where
  /// they are one character long, and never more than the maximum.
  ///
  /// It is one number for every proposal. Given a range, the navigation bar of iOS 18 took the
  /// narrow end on one visit to a page and the wide end on the next.
  func mobilePeriodWidth(_ periods: Int, maximum: CGFloat) -> some View {
    MobilePeriodWidthLayout(minimum: CGFloat(periods) * 72, maximum: maximum) { self }
  }
}

private struct MobilePeriodWidthLayout: Layout {
  let minimum: CGFloat
  let maximum: CGFloat

  func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
    guard let control = subviews.first else { return .zero }
    let width = min(max(control.sizeThatFits(.unspecified).width, minimum), maximum)
    return CGSize(width: width, height: control.sizeThatFits(.init(width: width, height: nil)).height)
  }

  func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
    subviews.first?.place(at: bounds.origin, proposal: .init(bounds.size))
  }
}
