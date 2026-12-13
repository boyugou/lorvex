import CoreGraphics
import LorvexCore

/// The widths Today's page is built from.
enum TodayPageMetrics {
  /// The widest the column's text runs.
  static let columnMaxWidth: CGFloat = 720
  /// The narrowest column a rail may leave beside it: room for a task row's
  /// circle, its title, and a metadata line of a time, a list and a due date.
  static let columnMinWidth: CGFloat = 480
  /// The narrowest and the widest the day rail is drawn. At its narrowest it
  /// is as wide as a habit's or an event's inspector opens, so that
  /// inspector takes its place without moving the column.
  static let railMinWidth: CGFloat = MainWindowLayoutMetrics.inspectorIdealWidth
  static let railMaxWidth: CGFloat = 460

  /// The column's leading inset, which puts its date line on the edge every
  /// workspace title starts from.
  static let columnLeadingInset = WorkspaceHeaderTitleMetrics.titleInset
  /// The column's trailing inset beside the rail, where a divider already
  /// separates the two; with the schedule in the column it matches the
  /// leading inset.
  static let columnTrailingInsetBesideRail = LorvexDesign.Spacing.xl

  /// The column at its full text width beside the rail, insets included.
  static let columnFullWidth = columnLeadingInset + columnMaxWidth + columnTrailingInsetBesideRail
  /// The narrowest area that holds the narrowest column and the narrowest rail.
  static let railThreshold =
    columnLeadingInset + columnMinWidth + columnTrailingInsetBesideRail + railMinWidth
}

/// How Today divides the width it is given: one column that holds the day's
/// schedule above its tasks, or a column that lists every task with the day
/// on a time grid in a rail beside it.
///
/// The rail stands when the area right of the sidebar fits the narrowest
/// column and the narrowest rail. Opening the inspector never moves the
/// schedule between the column and the rail, which would reorder the rows
/// under the pointer: the page keeps the placement it had before the
/// inspector opened, whatever the window does to make room for it, and
/// decides again once the inspector has closed.
///
/// While the inspector is open beside a column that lists every task, the
/// rail is on screen only if the page's pane beside the inspector, at the
/// width the inspector has (for a task up to 500 points), holds the column at
/// its full width and the rail at its narrowest. The rail then narrows to
/// leave the column its full width, at rest and on each frame of the
/// inspector's slide, so the column's text keeps its lines. Otherwise the
/// inspector stands in the rail's place: the column keeps its rows, and the
/// rail keeps its width and its place on the time axis off screen, so it
/// returns as it was when the inspector closes.
struct TodayPageLayout: Equatable {
  let schedulePlacement: TodaySchedulePlacement
  /// The rail's width while the schedule stands beside the column, on screen
  /// or not; nil with the schedule in the column. A rail that keeps the
  /// column at its full width is at most this wide (``railWidth(inRow:share:)``).
  let railWidth: CGFloat?
  /// Whether the rail is on screen.
  let showsRail: Bool
  /// Whether the rail narrows, down to its narrowest, to leave the column
  /// its full width while it takes width from the row
  /// (``railWidth(inRow:share:)``): while the window's inspector is open, or
  /// sliding beside a rail that stays on screen. A rail the open inspector
  /// takes the place of leaves the row at the width it stood at.
  var keepsColumnFull = false

  /// The schedule in the column and no rail.
  static let columnOnly = TodayPageLayout(
    schedulePlacement: .inColumn, railWidth: nil, showsRail: false)

  /// The layout depends on the width right of the sidebar and on the pane's
  /// width beside the inspector, and not on the pane's width as it shrinks
  /// or grows while the inspector slides: the page has one layout for the
  /// whole slide.
  ///
  /// - Parameters:
  ///   - areaWidth: the width right of the sidebar, the inspector included.
  ///   - widthBesideInspector: the width of the page's pane with the window's
  ///     inspector open beside it: the width it has while the inspector
  ///     stands open, the width an opening ends at, and the width it stood at
  ///     before a closing. Nil with the inspector closed, and through a
  ///     closing whose ends are not known.
  ///   - inspectorOpen: whether the inspector is open or sliding in, and not
  ///     sliding out.
  ///   - keptPlacement: the placement the page had and keeps, while the
  ///     inspector is open and while it slides out; nil where the page takes
  ///     the placement its width fits.
  static func resolve(
    areaWidth: CGFloat, widthBesideInspector: CGFloat? = nil, inspectorOpen: Bool = false,
    keptPlacement: TodaySchedulePlacement? = nil
  ) -> TodayPageLayout {
    let fitted: TodaySchedulePlacement =
      areaWidth >= TodayPageMetrics.railThreshold ? .besideColumn : .inColumn
    let placement = keptPlacement ?? fitted
    guard placement == .besideColumn else { return .columnOnly }
    // The width the rail has without the inspector, which it keeps off screen.
    let restingWidth = railWidth(besideFullColumnIn: areaWidth)
    guard let widthBesideInspector else {
      return TodayPageLayout(schedulePlacement: .besideColumn, railWidth: restingWidth, showsRail: true)
    }
    // Where the pane beside the inspector holds the rail, the pane is never
    // narrower than that through the slide, so the rail stays for all of it.
    // Otherwise the open inspector stands in the rail's place, which a
    // closing gives back.
    let holdsRail = holdsRailBesideFullColumn(widthBesideInspector)
    return TodayPageLayout(
      schedulePlacement: .besideColumn, railWidth: restingWidth,
      showsRail: holdsRail || !inspectorOpen, keepsColumnFull: holdsRail || inspectorOpen)
  }

  /// The rail's width in a row `rowWidth` wide, or nil without a rail.
  ///
  /// Where the rail keeps the column full and takes width from the row, it
  /// is what the column at its full width leaves of the row, between the
  /// rail's narrowest and ``railWidth``. Otherwise, and all the way off the
  /// row, it is ``railWidth``.
  ///
  /// - Parameter share: how much of its width the rail takes from the row,
  ///   from 1 on screen to 0 off it, and between the two while it comes or
  ///   goes.
  func railWidth(inRow rowWidth: CGFloat, share: CGFloat = 1) -> CGFloat? {
    guard let railWidth else { return nil }
    guard keepsColumnFull, share > 0 else { return railWidth }
    return min(
      railWidth,
      max(rowWidth - TodayPageMetrics.columnFullWidth, TodayPageMetrics.railMinWidth))
  }

  /// Whether a pane `width` wide holds the column at its full width and the
  /// rail at its narrowest, which keeps the rail on screen beside an open
  /// inspector.
  static func holdsRailBesideFullColumn(_ width: CGFloat) -> Bool {
    width - TodayPageMetrics.columnFullWidth >= TodayPageMetrics.railMinWidth
  }

  /// What `room` leaves beside the column at its full width, held between the
  /// rail's narrowest and widest.
  private static func railWidth(besideFullColumnIn room: CGFloat) -> CGFloat {
    min(
      max(room - TodayPageMetrics.columnFullWidth, TodayPageMetrics.railMinWidth),
      TodayPageMetrics.railMaxWidth)
  }
}

/// Where Today's column and rail stand while the main window's inspector
/// slides in or out, so the page is laid out once for the whole slide instead
/// of once for each of its frames.
///
/// The page's pane shrinks as the inspector slides in and grows as it slides
/// out. A column as wide as the pane would wrap its text again on every one
/// of those frames. With a frame the column has from the slide's first frame
/// the width it has at its end, and the rail stands where it stands without
/// the inspector: opening, the inspector slides over the rail as the rail
/// fades; closing, the inspector slides off it as it returns.
///
/// The page has a frame only for a slide whose ends are known. Otherwise it
/// has its pane's width, and a rail the inspector has taken the place of
/// stands off the page.
struct TodayPageFrame: Equatable {
  /// The column's width.
  let columnWidth: CGFloat
  /// The rail's leading edge, measured from the page's, or nil without a
  /// rail.
  let railLeading: CGFloat?

  /// The frame for a page laid out as `layout` while the inspector slides,
  /// or nil where the page follows its pane: in a window wide enough that
  /// the rail stays on screen beside the open inspector, where the inspector
  /// moves the rail and takes width from it instead of covering it
  /// (``TodayPageLayout/railWidth(inRow:share:)``).
  ///
  /// - Parameter widths: the pane's widths at the two ends of the slide. Its
  ///   width beside the inspector decides whether the rail stays there.
  static func resolve(
    _ layout: TodayPageLayout, widths: MainWindowLayout.WorkspaceWidths
  ) -> TodayPageFrame? {
    guard let railWidth = layout.railWidth else {
      return TodayPageFrame(columnWidth: widths.settled, railLeading: nil)
    }
    guard !TodayPageLayout.holdsRailBesideFullColumn(widths.besideInspector) else { return nil }
    let railLeading = widths.withoutInspector - railWidth
    return TodayPageFrame(
      columnWidth: layout.showsRail ? railLeading : widths.settled, railLeading: railLeading)
  }
}
