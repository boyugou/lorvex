import LorvexCore
import SwiftUI

/// Lays out a habit heatmap's `weeks` week columns, oldest to newest, then
/// any month labels, one per week in the same order. It shows as many of the
/// newest weeks as the proposed width fits at the fixed cell size, between a
/// season and a year: a phone shows about five months, an iPad pane or a
/// readable-width screen the whole year. The columns that do not fit are
/// placed far outside the bounds, so what shows always ends on the current
/// week. The count is decided here, per layout pass, rather than measured
/// into view state: a navigation transition proposes alternating widths to
/// the incoming screen, and state derived from them flips every frame. The
/// month labels sit at the top of the columns where
/// ``HabitHeatmapModel/monthLabelPositions(starts:widths:leadingEdge:trailingEdge:gap:)``
/// puts them at their own widths; a label it leaves out goes outside the
/// bounds with the hidden weeks.
struct MobileHabitHeatmapLayout: Layout {
  static let minimumWeeks = 16
  static let maximumWeeks = 52
  static let cellSize: CGFloat = 10
  static let cellSpacing: CGFloat = 3
  /// The least room between two month labels.
  static let labelGap: CGFloat = 4

  /// How many of the subviews are week columns.
  let weeks: Int

  /// The columns shown of `count` in `width`: the newest that fit at the cell
  /// size and spacing, at least `minimumWeeks` (overflowing a narrower width),
  /// and all of them for an unbounded width.
  static func shownColumns(of count: Int, fitting width: CGFloat?) -> Int {
    guard let width, width.isFinite else { return count }
    let fitted = Int(max(0, width + cellSpacing) / (cellSize + cellSpacing))
    return min(count, max(minimumWeeks, fitted))
  }

  static func width(ofColumns count: Int) -> CGFloat {
    guard count > 0 else { return 0 }
    return CGFloat(count) * (cellSize + cellSpacing) - cellSpacing
  }

  func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
    let shown = Self.shownColumns(of: min(weeks, subviews.count), fitting: proposal.width)
    let height = subviews.first?.sizeThatFits(.unspecified).height ?? 0
    return CGSize(width: Self.width(ofColumns: shown), height: height)
  }

  func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
    let count = min(weeks, subviews.count)
    let shown = Self.shownColumns(of: count, fitting: bounds.width)
    let hidden = count - shown
    let starts: [CGFloat?] = (0..<count).map { index in
      index < hidden ? nil : bounds.minX + CGFloat(index - hidden) * (Self.cellSize + Self.cellSpacing)
    }
    let outside = bounds.minX - 100_000
    for (index, subview) in subviews.prefix(count).enumerated() {
      subview.place(
        at: CGPoint(x: starts[index] ?? outside, y: bounds.minY), anchor: .topLeading,
        proposal: .unspecified)
    }
    let labels = Array(subviews.dropFirst(count))
    guard !labels.isEmpty else { return }
    let positions = HabitHeatmapModel.monthLabelPositions(
      starts: starts, widths: labels.map { $0.sizeThatFits(.unspecified).width },
      leadingEdge: bounds.minX, trailingEdge: bounds.minX + Self.width(ofColumns: shown),
      gap: Self.labelGap)
    for (index, label) in labels.enumerated() {
      let x = positions.indices.contains(index) ? positions[index] : nil
      label.place(
        at: CGPoint(x: x ?? outside, y: bounds.minY), anchor: .topLeading, proposal: .unspecified)
    }
  }
}
