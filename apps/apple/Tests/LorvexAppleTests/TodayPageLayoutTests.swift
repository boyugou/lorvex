import CoreGraphics
import Testing

@testable import LorvexApple

/// Today on macOS divides the width right of the sidebar between its column
/// and the day rail by ``TodayPageLayout``'s rules.
private func layout(
  _ areaWidth: CGFloat, inspectorOpen: Bool = false,
  before placement: TodaySchedulePlacement? = nil
) -> TodayPageLayout {
  TodayPageLayout.resolve(
    areaWidth: areaWidth, inspectorOpen: inspectorOpen, keptPlacement: placement)
}

private func rail(_ width: CGFloat, shown: Bool = true) -> TodayPageLayout {
  TodayPageLayout(schedulePlacement: .besideColumn, railWidth: width, showsRail: shown)
}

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
func todayInspectorTakesTheRailsPlaceUnlessAllThreePanesFit() {
  let threePanes =
    TodayPageMetrics.columnFullWidth + TodayPageMetrics.railMinWidth
    + MainWindowLayoutMetrics.inspectorIdealWidth
  // The column keeps every task while the inspector stands where the rail
  // was, and the rail keeps, off screen, the width it returns to.
  let hidden = layout(threePanes - 1, inspectorOpen: true, before: .besideColumn)
  #expect(hidden == rail(layout(threePanes - 1).railWidth ?? 0, shown: false))
  #expect(hidden.railWidth == TodayPageMetrics.railMaxWidth)
  #expect(
    layout(threePanes, inspectorOpen: true, before: .besideColumn)
      == rail(TodayPageMetrics.railMinWidth))
}

@Test
func todayKeepsItsPlacementWhileTheInspectorIsOpen() {
  // A narrow window grows to fit the inspector; the growth alone would fit
  // the rail, and must not move the schedule out of the column.
  let grown = TodayPageMetrics.railThreshold + 300
  #expect(layout(grown, inspectorOpen: true, before: .inColumn) == .columnOnly)
  // The page keeps it while the inspector slides out, and decides by its
  // width again once the inspector is out of the way.
  #expect(layout(grown, inspectorOpen: false, before: .inColumn) == .columnOnly)
  #expect(layout(grown, inspectorOpen: false).schedulePlacement == .besideColumn)
  // A page that first appears with the inspector open takes the placement
  // its width fits, which it then keeps.
  #expect(layout(grown, inspectorOpen: true).schedulePlacement == .besideColumn)
  #expect(layout(TodayPageMetrics.railThreshold - 1, inspectorOpen: true) == .columnOnly)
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
  let open = layout(area, inspectorOpen: true, before: .besideColumn)
  #expect(!open.showsRail)
  // Opening: the column is as wide as the pane beside the inspector, and the
  // rail keeps the place it has without the inspector.
  #expect(
    TodayPageFrame.resolve(
      open, areaWidth: area, widths: PaneWidths(withoutInspector: pane, settled: beside))
      == TodayPageFrame(columnWidth: beside, railLeading: pane - 400))
  // Closing: the page is laid out as it stands once the inspector is gone.
  #expect(
    TodayPageFrame.resolve(
      layout(area), areaWidth: area, widths: PaneWidths(withoutInspector: pane, settled: pane))
      == TodayPageFrame(columnWidth: pane - 400, railLeading: pane - 400))
}

@Test
func todayColumnWithTheScheduleInItTakesThePanesSettledWidth() {
  let area = TodayPageMetrics.railThreshold - 1
  let pane = area - 1
  #expect(
    TodayPageFrame.resolve(
      .columnOnly, areaWidth: area, widths: PaneWidths(withoutInspector: pane, settled: pane - 321))
      == TodayPageFrame(columnWidth: pane - 321, railLeading: nil))
}

@Test
func todayPageFollowsItsPaneWhereTheRailStaysBesideTheInspector() {
  let threePanes =
    TodayPageMetrics.columnFullWidth + TodayPageMetrics.railMinWidth
    + MainWindowLayoutMetrics.inspectorIdealWidth
  func frame(_ area: CGFloat, inspectorOpen: Bool) -> TodayPageFrame? {
    TodayPageFrame.resolve(
      layout(area, inspectorOpen: inspectorOpen, before: .besideColumn),
      areaWidth: area,
      widths: PaneWidths(
        withoutInspector: area - 1, settled: inspectorOpen ? area - 322 : area - 1))
  }
  #expect(layout(threePanes, inspectorOpen: true, before: .besideColumn).showsRail)
  #expect(frame(threePanes, inspectorOpen: true) == nil)
  #expect(frame(threePanes, inspectorOpen: false) == nil)
  // One point narrower, the inspector takes the rail's place.
  #expect(frame(threePanes - 1, inspectorOpen: true) != nil)
}
