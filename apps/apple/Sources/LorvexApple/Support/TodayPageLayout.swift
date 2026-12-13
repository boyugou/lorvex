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
  /// is as wide as the inspector opens, so the inspector takes its place
  /// without moving the column.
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
/// rail is on screen only if all three panes fit with the column at its full
/// width. Otherwise the inspector stands in the rail's place: the column
/// keeps its rows, and the rail keeps its width and its place on the time
/// axis off screen, so it returns as it was when the inspector closes.
struct TodayPageLayout: Equatable {
  let schedulePlacement: TodaySchedulePlacement
  /// The rail's width while the schedule stands beside the column, on screen
  /// or not; nil with the schedule in the column.
  let railWidth: CGFloat?
  /// Whether the rail is on screen.
  let showsRail: Bool

  /// The schedule in the column and no rail.
  static let columnOnly = TodayPageLayout(
    schedulePlacement: .inColumn, railWidth: nil, showsRail: false)

  /// - Parameters:
  ///   - areaWidth: the width right of the sidebar, the inspector included.
  ///   - inspectorOpen: whether the window's inspector takes part of it.
  ///   - keptPlacement: the placement the page had and keeps, while the
  ///     inspector is open and while it slides out; nil where the page takes
  ///     the placement its width fits.
  static func resolve(
    areaWidth: CGFloat, inspectorOpen: Bool, keptPlacement: TodaySchedulePlacement? = nil
  ) -> TodayPageLayout {
    let fitted: TodaySchedulePlacement =
      areaWidth >= TodayPageMetrics.railThreshold ? .besideColumn : .inColumn
    let placement = keptPlacement ?? fitted
    guard placement == .besideColumn else { return .columnOnly }
    // The width the rail has without the inspector, which it keeps off screen.
    let restingWidth = railWidth(besideFullColumnIn: areaWidth)
    guard inspectorOpen else {
      return TodayPageLayout(schedulePlacement: .besideColumn, railWidth: restingWidth, showsRail: true)
    }
    let room = areaWidth - MainWindowLayoutMetrics.inspectorIdealWidth
    guard room - TodayPageMetrics.columnFullWidth >= TodayPageMetrics.railMinWidth else {
      return TodayPageLayout(schedulePlacement: .besideColumn, railWidth: restingWidth, showsRail: false)
    }
    return TodayPageLayout(
      schedulePlacement: .besideColumn, railWidth: railWidth(besideFullColumnIn: room), showsRail: true)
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
  /// moves the rail instead of covering it.
  ///
  /// - Parameters:
  ///   - areaWidth: the width right of the sidebar, the inspector included,
  ///     which decides whether the rail stays beside the inspector.
  ///   - widths: the pane's widths at the two ends of the slide.
  static func resolve(
    _ layout: TodayPageLayout, areaWidth: CGFloat, widths: MainWindowLayout.WorkspaceWidths
  ) -> TodayPageFrame? {
    guard let railWidth = layout.railWidth else {
      return TodayPageFrame(columnWidth: widths.settled, railLeading: nil)
    }
    let besideOpenInspector = TodayPageLayout.resolve(
      areaWidth: areaWidth, inspectorOpen: true, keptPlacement: .besideColumn)
    guard !besideOpenInspector.showsRail else { return nil }
    let railLeading = widths.withoutInspector - railWidth
    return TodayPageFrame(
      columnWidth: layout.showsRail ? railLeading : widths.settled, railLeading: railLeading)
  }
}
