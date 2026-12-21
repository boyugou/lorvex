import CoreGraphics
import Testing

@testable import LorvexApple

/// Today on macOS divides the width right of the sidebar between its column
/// and the day rail by ``TodayPageLayout``'s rules.
///
/// - Parameters:
///   - besideInspector: the width of the page's pane with the window's
///     inspector open beside it, or nil with the inspector closed.
///   - closing: whether that inspector is sliding out.
private func layout(
  _ areaWidth: CGFloat, besideInspector: CGFloat? = nil, closing: Bool = false,
  before placement: TodaySchedulePlacement? = nil
) -> TodayPageLayout {
  TodayPageLayout.resolve(
    areaWidth: areaWidth, widthBesideInspector: besideInspector,
    inspectorOpen: besideInspector != nil && !closing, keptPlacement: placement)
}

private func rail(_ width: CGFloat, shown: Bool = true, keepsColumnFull: Bool = false)
  -> TodayPageLayout
{
  TodayPageLayout(
    schedulePlacement: .besideColumn, railWidth: width, showsRail: shown,
    keepsColumnFull: keepsColumnFull)
}

/// The narrowest pane that holds the column at its full width and the rail.
private let fullColumnAndRail = TodayPageMetrics.columnFullWidth + TodayPageMetrics.railMinWidth

@Test
func todayKeepsTheScheduleInTheColumnWhenTheRailDoesNotFit() {
  #expect(layout(TodayPageMetrics.railThreshold - 1) == .columnOnly)
}

@Test
func todayGivesTheRailTheWidthTheFullColumnLeaves() {
  // At the narrowest area the rail holds its minimum and the column gives way.
  #expect(layout(TodayPageMetrics.railThreshold) == rail(TodayPageMetrics.railMinWidth))
  // Past the full column, the spare width goes to the rail, up to its maximum.
  #expect(layout(TodayPageMetrics.columnFullWidth + 400) == rail(400))
  #expect(layout(TodayPageMetrics.columnFullWidth + 2_000) == rail(TodayPageMetrics.railMaxWidth))
}

@Test
func todayInspectorTakesTheRailsPlaceUnlessTheFullColumnAndTheRailFitBesideIt() {
  let area = fullColumnAndRail + 500
  // The column keeps every task while the inspector stands where the rail
  // was, and the rail keeps, off screen, the width it returns to.
  let hidden = layout(area, besideInspector: fullColumnAndRail - 1, before: .besideColumn)
  #expect(hidden == rail(layout(area).railWidth ?? 0, shown: false, keepsColumnFull: true))
  #expect(hidden.railWidth == TodayPageMetrics.railMaxWidth)
  #expect(hidden.railWidth(inRow: fullColumnAndRail - 1, share: 0) == TodayPageMetrics.railMaxWidth)
  // One point wider, the rail stays, and narrows to leave the column its
  // full width.
  let kept = layout(area, besideInspector: fullColumnAndRail, before: .besideColumn)
  #expect(kept == rail(TodayPageMetrics.railMaxWidth, keepsColumnFull: true))
  #expect(kept.railWidth(inRow: fullColumnAndRail) == TodayPageMetrics.railMinWidth)
}

@Test
func todayRailTakesWhatTheFullColumnLeavesThroughTheInspectorsSlide() {
  // A pane 1600 points wide without the inspector, and beside it wide enough
  // for the full column and a rail of 395 points.
  let full = TodayPageMetrics.columnFullWidth
  let area: CGFloat = 1_601
  let beside = full + 395
  let widest = TodayPageMetrics.railMaxWidth
  #expect(layout(area) == rail(widest))
  // The page has one layout for the whole slide, in and out.
  let opening = layout(area, besideInspector: beside, before: .besideColumn)
  #expect(layout(area, besideInspector: beside, closing: true, before: .besideColumn) == opening)
  // The rail keeps its width while its row has room for it beside the full
  // column, and gives way as the row narrows to its width beside the
  // inspector.
  for (row, width) in [(1_600, widest), (full + 500, widest), (full + 445, 445), (beside, 395)]
    as [(CGFloat, CGFloat)]
  {
    #expect(opening.railWidth(inRow: row) == width, "row at \(row)")
  }
  // Without the inspector the rail has its own width in any row.
  #expect(layout(area).railWidth(inRow: beside) == widest)
}

@Test
func todayRailLeavesTheRowAtTheWidthItStoodAt() {
  // The person widens the open inspector until the pane beside it no longer
  // holds the full column and the rail. The rail leaves the row at the
  // width it stood at, so the column does not narrow as the rail goes, and
  // takes its own width again once it is all the way off the row.
  let area = fullColumnAndRail + 500
  let kept = layout(area, besideInspector: fullColumnAndRail, before: .besideColumn)
  let pane = fullColumnAndRail - 1
  let leaving = layout(area, besideInspector: pane, before: .besideColumn)
  #expect(!leaving.showsRail)
  let stoodAt = kept.railWidth(inRow: fullColumnAndRail)
  #expect(stoodAt == TodayPageMetrics.railMinWidth)
  for share in [1, 0.5, 0.01] as [CGFloat] {
    #expect(leaving.railWidth(inRow: pane, share: share) == stoodAt, "share \(share)")
  }
  #expect(leaving.railWidth(inRow: pane, share: 0) == TodayPageMetrics.railMaxWidth)
}

@Test
func todayRailReturnsAtItsRestingWidthAsTheInspectorLeavesItsPlace() {
  let area = fullColumnAndRail + 500
  let beside = fullColumnAndRail - 1
  #expect(
    layout(area, besideInspector: beside, closing: true, before: .besideColumn)
      == layout(area))
  #expect(layout(area).showsRail)
}

@Test
func todayKeepsItsPlacementWhileTheInspectorIsOpen() {
  // The person widens the window during opening. That alone would fit
  // the rail, and must not move the schedule out of the column.
  let grown = TodayPageMetrics.railThreshold + 300
  let beside = grown - MainWindowLayoutMetrics.inspectorIdealWidth
  #expect(layout(grown, besideInspector: beside, before: .inColumn) == .columnOnly)
  // Closing goes directly to the layout that fits the resized window.
  #expect(layout(grown, besideInspector: beside, closing: true, before: .inColumn) == layout(grown))
  let small = TodayPageMetrics.railThreshold - 1
  #expect(layout(small, besideInspector: beside, closing: true, before: .besideColumn) == .columnOnly)
  #expect(layout(grown).schedulePlacement == .besideColumn)
  // A page that first appears with the inspector open takes the placement
  // its width fits, which it then keeps.
  #expect(layout(grown, besideInspector: beside).schedulePlacement == .besideColumn)
  #expect(
    layout(TodayPageMetrics.railThreshold - 1, besideInspector: beside) == .columnOnly)
}

// MARK: The page's frame while the inspector slides

private typealias PaneWidths = MainWindowLayout.WorkspaceWidths

@Test
func todayColumnHasItsFinalWidthFromTheFirstFrameOfTheInspectorsSlide() {
  // The rail stands at 400 points in a pane one point (a divider) narrower
  // than the width right of the sidebar, and the inspector takes its place.
  let area: CGFloat = TodayPageMetrics.columnFullWidth + 400
  let pane = area - 1
  let beside = pane - 441
  let open = layout(area, besideInspector: beside, before: .besideColumn)
  #expect(!open.showsRail)
  // Opening: the column is as wide as the pane beside the inspector, and the
  // rail keeps the place it has without the inspector.
  #expect(
    TodayPageFrame.resolve(
      open, widths: PaneWidths(withoutInspector: pane, settled: beside, besideInspector: beside))
      == TodayPageFrame(columnWidth: beside, railLeading: pane - 400))
  // Closing: the page is laid out as it stands once the inspector is gone.
  #expect(
    TodayPageFrame.resolve(
      layout(area), widths: PaneWidths(withoutInspector: pane, settled: pane, besideInspector: beside))
      == TodayPageFrame(columnWidth: pane - 400, railLeading: pane - 400))
}

@Test
func todayColumnWithTheScheduleInItTakesThePanesSettledWidth() {
  let pane = TodayPageMetrics.railThreshold - 2
  #expect(
    TodayPageFrame.resolve(
      .columnOnly,
      widths: PaneWidths(withoutInspector: pane, settled: pane - 321, besideInspector: pane - 321))
      == TodayPageFrame(columnWidth: pane - 321, railLeading: nil))
}

@Test
func todayPageFollowsItsPaneWhereTheRailStaysBesideTheInspector() {
  /// The page's frame in a 2000 point area while the inspector slides in
  /// (`opening`) or out, the pane `beside` points wide beside it.
  func frame(beside: CGFloat, opening: Bool) -> TodayPageFrame? {
    TodayPageFrame.resolve(
      layout(2_000, besideInspector: beside, closing: !opening, before: .besideColumn),
      widths: PaneWidths(
        withoutInspector: 1_999, settled: opening ? beside : 1_999, besideInspector: beside))
  }
  #expect(layout(2_000, besideInspector: fullColumnAndRail, before: .besideColumn).showsRail)
  #expect(frame(beside: fullColumnAndRail, opening: true) == nil)
  #expect(frame(beside: fullColumnAndRail, opening: false) == nil)
  // One point narrower, the inspector takes the rail's place, and the page
  // is laid out once for either slide.
  #expect(frame(beside: fullColumnAndRail - 1, opening: true) != nil)
  #expect(frame(beside: fullColumnAndRail - 1, opening: false) != nil)
}
