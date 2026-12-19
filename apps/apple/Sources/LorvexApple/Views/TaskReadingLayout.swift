import LorvexCore
import SwiftUI

/// The text column and, on cross-list surfaces, the task's home. Leave the
/// leading column room for a date, a clock range and a deadline. A split pane
/// that can't afford both columns puts the list below, aligned with the title.
struct TaskReadingLayout: Layout {
  static let minimumReadingWidth: CGFloat = 320
  static let contextWidth: CGFloat = 128

  struct Columns {
    let reading: CGFloat
    let context: CGFloat
    let stacked: Bool

    init(width: CGFloat, hasContext: Bool) {
      let available = max(0, width)
      let reserve = Self.reserve
      stacked = hasContext && available < minimumReadingWidth + reserve
      reading = hasContext && !stacked ? available - reserve : available
      context = hasContext ? (stacked ? available : contextWidth) : 0
    }

    private static var reserve: CGFloat { contextWidth + LorvexDesign.Spacing.l }
  }

  func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout Void) -> CGSize {
    guard let text = subviews.first else { return .zero }
    let width =
      proposal.width.flatMap { $0.isFinite ? $0 : nil }
      ?? (text.sizeThatFits(.unspecified).width
        + (subviews.count > 1 ? Self.contextWidth + LorvexDesign.Spacing.l : 0))
    let columns = Columns(width: width, hasContext: subviews.count > 1)
    let height = text.sizeThatFits(.init(width: columns.reading, height: nil)).height
    guard subviews.count > 1 else { return CGSize(width: width, height: height) }
    let listHeight = subviews[1].sizeThatFits(.init(width: columns.context, height: nil)).height
    return CGSize(
      width: width,
      height: columns.stacked
        ? height + LorvexDesign.Spacing.xs + listHeight : max(height, listHeight))
  }

  func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout Void) {
    guard let text = subviews.first else { return }
    let columns = Columns(width: bounds.width, hasContext: subviews.count > 1)
    text.place(at: bounds.origin, proposal: .init(width: columns.reading, height: nil))
    guard subviews.count > 1 else { return }
    let point =
      columns.stacked
      ? CGPoint(x: bounds.minX, y: bounds.maxY)
      : CGPoint(x: bounds.maxX - columns.context, y: bounds.minY)
    subviews[1].place(
      at: point, anchor: columns.stacked ? .bottomLeading : .topLeading,
      proposal: .init(width: columns.context, height: nil))
  }
}
