import LorvexCore
import SwiftUI

/// Two question/scale pairs separated by a rule. Both scales must fit before
/// either question moves beside its choices. Resizing only moves the controls,
/// preserving keyboard focus and the same accessibility elements.
struct JournalRatingLayout: Layout {
  let largeText: Bool
  private let columnGap = LorvexDesign.Spacing.m
  private let rowGap = LorvexDesign.Spacing.xs
  private let questionWidth: CGFloat = 114

  func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout Void) -> CGSize {
    arrange(width: proposal.width, subviews: subviews, origin: nil)
  }

  func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout Void) {
    _ = arrange(width: bounds.width, subviews: subviews, origin: bounds.origin)
  }

  private func arrange(width proposed: CGFloat?, subviews: Subviews, origin: CGPoint?) -> CGSize {
    guard subviews.count == 5 else { return .zero }
    let choicesWidth = max(subviews[1].sizeThatFits(.unspecified).width, subviews[4].sizeThatFits(.unspecified).width)
    let natural = choicesWidth + columnGap + questionWidth
    let width = max(0, proposed.flatMap { $0.isFinite ? $0 : nil } ?? natural)
    let stacked = largeText || width < natural
    let inset = stacked ? 0 : questionWidth + columnGap

    func place(_ view: LayoutSubview, at x: CGFloat, _ y: CGFloat, width: CGFloat, height: CGFloat) {
      guard let origin else { return }
      view.place(
        at: CGPoint(x: origin.x + x, y: origin.y + y), anchor: .topLeading,
        proposal: ProposedViewSize(width: width, height: height))
    }

    func row(_ index: Int, at top: CGFloat) -> CGFloat {
      let question = subviews[index]
      let scale = subviews[index + 1]
      let labelWidth = stacked ? width : questionWidth
      let questionHeight = question.sizeThatFits(.init(width: labelWidth, height: nil)).height
      let scaleHeight = scale.sizeThatFits(.init(width: width - inset, height: nil)).height
      let height = stacked ? questionHeight + rowGap + scaleHeight : max(questionHeight, scaleHeight)
      place(
        question, at: 0, top + (stacked ? 0 : (height - questionHeight) / 2),
        width: labelWidth, height: questionHeight)
      place(
        scale, at: inset, top + (stacked ? questionHeight + rowGap : (height - scaleHeight) / 2),
        width: width - inset, height: scaleHeight)
      return top + height
    }

    let first = row(0, at: 0)
    let ruleHeight = subviews[2].sizeThatFits(.init(width: width, height: nil)).height
    place(subviews[2], at: 0, first + rowGap, width: width, height: ruleHeight)
    let end = row(3, at: first + rowGap * 2 + ruleHeight)
    return CGSize(width: width, height: end)
  }
}
