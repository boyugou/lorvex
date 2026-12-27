import LorvexCore
import SwiftUI

/// The text column and, on cross-list surfaces, the task's home. Leave the
/// leading column room for a date, a clock range and a deadline. A split pane
/// that can't afford both columns puts the list below, aligned with the title.
struct TaskReadingLayout: Layout {
  /// Kept clear at the text's trailing side for the row's hover actions.
  var actionsWidth: CGFloat = 0
  /// Moves the list name off the trailing edge, for a control that needs it.
  var contextInset: CGFloat = 0

  // Room for a clock range, a deadline and a checklist count at secondaryText.
  static let minimumReadingWidth: CGFloat = 260
  static let contextWidth: CGFloat = 128

  struct Columns {
    let reading: CGFloat
    let context: CGFloat
    let stacked: Bool

    init(width: CGFloat, listWidth: CGFloat?) {
      let available = max(0, width)
      let name = min(contextWidth, listWidth ?? 0)
      let reserve = name + LorvexDesign.Spacing.l
      stacked = listWidth != nil && available < minimumReadingWidth + reserve
      reading = listWidth != nil && !stacked ? available - reserve : available
      context = stacked ? available : name
    }
  }

  // Hover, selection and layout must all agree on the space next to the name.
  // A short name like Inbox should cost only its own width, even in Today.
  private func columns(_ width: CGFloat, _ subviews: Subviews) -> Columns {
    let name = subviews.count > 1 ? subviews[1].sizeThatFits(.unspecified).width : nil
    return Columns(width: width - actionsWidth, listWidth: name)
  }

  func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout Void) -> CGSize {
    guard let text = subviews.first else { return .zero }
    let width =
      proposal.width.flatMap { $0.isFinite ? $0 : nil }
      ?? (text.sizeThatFits(.unspecified).width
        + (subviews.count > 1 ? Self.contextWidth + LorvexDesign.Spacing.l : 0))
    let columns = columns(width, subviews)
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
    let columns = columns(bounds.width, subviews)
    text.place(at: bounds.origin, proposal: .init(width: columns.reading, height: nil))
    guard subviews.count > 1 else { return }
    let point =
      columns.stacked
      ? CGPoint(x: bounds.minX, y: bounds.maxY)
      : CGPoint(x: bounds.maxX - contextInset, y: bounds.minY)
    subviews[1].place(
      at: point, anchor: columns.stacked ? .bottomLeading : .topTrailing,
      proposal: .init(width: columns.context, height: nil))
  }

  /// The row's hover actions stand just before the list name, or at the row's
  /// trailing edge where no name is beside the title.
  func explicitAlignment(
    of guide: HorizontalAlignment, in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews,
    cache: inout Void
  ) -> CGFloat? {
    guard guide == .taskRowActions else { return nil }
    let columns = columns(bounds.width, subviews)
    guard subviews.count > 1, !columns.stacked else { return bounds.maxX - contextInset }
    return bounds.maxX - contextInset - columns.context - LorvexDesign.Spacing.s
  }
}

extension HorizontalAlignment {
  private enum TaskRowActions: AlignmentID {
    static func defaultValue(in context: ViewDimensions) -> CGFloat { context[.trailing] }
  }

  /// Where a task row's hover actions end (``TaskReadingLayout``).
  static let taskRowActions = HorizontalAlignment(TaskRowActions.self)
}
