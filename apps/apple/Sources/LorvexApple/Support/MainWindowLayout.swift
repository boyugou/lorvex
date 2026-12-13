import SwiftUI

/// The width range of the main window's trailing inspector column.
enum MainWindowLayoutMetrics {
  // The task detail's content (priority chips, action row, checklist rows with
  // trailing menus) needs ~300pt to render without its trailing controls
  // clipping, so the inspector must not be squeezed below that.
  static let inspectorMinWidth: CGFloat = 300
  static let inspectorIdealWidth: CGFloat = 320
  static let inspectorMaxWidth: CGFloat = 380
  static let taskInspectorMaxWidth: CGFloat = InspectorColumnMetrics.maxContentWidth
}

/// The main window's columns: whether the sidebar shows, how wide the window
/// must stay for the columns on screen, and how much room its screen gives.
///
/// The window's minimum width is the sum of its visible columns: the
/// two-column base of sidebar and workspace, less the sidebar while it is
/// hidden, plus the inspector while it is open, and never more than the screen
/// is wide, so the columns are never wider than the window that holds them.
///
/// A screen narrower than all three columns cannot show them side by side.
/// There the inspector takes the sidebar's place, the way a Mac split view
/// collapses its sidebar when the window runs out of room: opening the
/// inspector hides the sidebar, and closing it shows the sidebar again, unless
/// the person had hidden the sidebar themselves. Showing the sidebar while the
/// inspector is open on such a screen closes the inspector instead, because
/// the person asked for the sidebar last. On a screen wide enough for all
/// three, the sidebar stays and the window grows to fit the inspector.
///
/// The inspector slides in and out over several frames, and the workspace's
/// pane is a different width on each of them. A workspace that would lay
/// its text out again on every one of those frames asks
/// ``inspectorSlideWidths(inspectorOpen:showsTask:)`` instead for the width
/// the pane has once the slide is over, and lays itself out for that width
/// from the slide's first frame.
///
/// `ContentView` owns one layout for the main window, binds the split view's
/// column visibility to ``columnVisibility``, and reports whether the
/// inspector is open as the window appears, the inspector opening and
/// closing, and the sidebar showing and hiding.
/// `WindowMinWidthEnforcer` holds the AppKit window to
/// ``minimumContentWidth(inspectorOpen:)`` and reports the window's width and
/// its screen's. `InspectorSplitObserver` reports how the workspace's pane and
/// the inspector column were laid out.
@MainActor
@Observable
final class MainWindowLayout {
  /// The longest the layout waits for a frame that shows the inspector all the
  /// way in or out, before it takes the slide as over.
  static let inspectorSlideAllowance: Duration = .seconds(1)

  /// The most a laid-out width may differ from the one expected and still
  /// count as it.
  private static let widthTolerance: CGFloat = 0.5

  @ObservationIgnored private let wait: @MainActor (Duration) async -> Void

  /// - Parameter wait: suspends for a duration.
  init(wait: @escaping @MainActor (Duration) async -> Void = { try? await Task.sleep(for: $0) }) {
    self.wait = wait
  }

  /// The split view's column visibility, which the toolbar's sidebar button
  /// and View ▸ Show Sidebar also set.
  var columnVisibility: NavigationSplitViewVisibility = .all

  /// The visible width of the window's screen, or nil before the window is on
  /// a screen.
  private(set) var screenWidth: CGFloat?

  /// The width of the window's content, or nil before the window is known.
  ///
  /// It is the window's own width. The split view in the window is no
  /// measure of it: while the inspector opens and closes, the split view
  /// asks for more width than the window has, and for a frame or two SwiftUI
  /// lays it out that wide.
  var windowWidth: CGFloat?
  /// The sidebar column's width as laid out, or nil before the first layout.
  var sidebarWidth: CGFloat?

  /// The width right of the sidebar: the workspace and, while it is open, the
  /// inspector. Nil before the first layout. A workspace that divides its
  /// space by how much room the window gives reads this rather than its own
  /// width, which shrinks whenever the inspector opens.
  ///
  /// A sidebar the layout hid to make room for the inspector still counts,
  /// because it returns when the inspector closes: the width a workspace is
  /// told then is the one it keeps, not a wider one for the moment before the
  /// sidebar is back.
  var detailAreaWidth: CGFloat? {
    guard let windowWidth else { return nil }
    guard isSidebarVisible || sidebarHiddenForInspector else { return windowWidth }
    return windowWidth - sidebarColumnWidth
  }

  /// Give notes and checklists more room when the workspace can keep its
  /// normal minimum width. The default and the window's floor stay compact.
  var taskInspectorIdealWidth: CGFloat {
    guard let detailAreaWidth else { return MainWindowLayoutMetrics.inspectorIdealWidth }
    let workspace = Self.columnsWidth(sidebar: false, inspector: false)
    return min(MainWindowLayoutMetrics.taskInspectorMaxWidth,
      max(MainWindowLayoutMetrics.inspectorIdealWidth, detailAreaWidth - workspace))
  }

  /// The sidebar's width as laid out, or its ideal width before it is laid
  /// out and while it is hidden or sliding in, when the width it reports is
  /// less than the column allows.
  private var sidebarColumnWidth: CGFloat {
    guard let sidebarWidth, sidebarWidth >= SidebarMetrics.columnMinWidth else {
      return SidebarMetrics.columnIdealWidth
    }
    return sidebarWidth
  }

  /// Whether the layout hid the sidebar to make room for the inspector, so
  /// closing the inspector shows the sidebar again.
  private(set) var sidebarHiddenForInspector = false

  var isSidebarVisible: Bool { columnVisibility != .detailOnly }

  /// Whether the screen fits the sidebar, the workspace, and the inspector
  /// side by side. True while the screen is unknown.
  var fitsAllColumns: Bool {
    guard let screenWidth else { return true }
    return Self.columnsWidth(sidebar: true, inspector: true) <= screenWidth
  }

  /// The window's minimum content width for the columns on screen, never more
  /// than the screen is wide.
  func minimumContentWidth(inspectorOpen: Bool) -> CGFloat {
    let width = Self.columnsWidth(sidebar: isSidebarVisible, inspector: inspectorOpen)
    guard let screenWidth else { return width }
    return min(width, screenWidth)
  }

  /// The width a set of columns needs. The two-column base
  /// (`LorvexWindowID.main.minimumContentSize`) budgets the sidebar at its
  /// ideal width, so a hidden sidebar gives that width back; an open
  /// inspector adds its ideal width.
  static func columnsWidth(sidebar: Bool, inspector: Bool) -> CGFloat {
    var width = LorvexWindowID.main.minimumContentSize.width
    if !sidebar { width -= SidebarMetrics.columnIdealWidth }
    if inspector { width += MainWindowLayoutMetrics.inspectorIdealWidth }
    return width
  }

  /// Takes note of whether the inspector is open as the window appears, when
  /// nothing slides.
  func windowDidAppear(inspectorOpen: Bool) {
    if inspectorIsOpen != inspectorOpen { inspectorIsOpen = inspectorOpen }
  }

  /// Fits the columns to the inspector opening or closing.
  func inspectorDidChange(isOpen: Bool) {
    let wasOpen = inspectorIsOpen
    inspectorIsOpen = isOpen
    if isOpen {
      beginSlide(.arriving(widthsKnown: opensAtAKnownWidth, endWidth: nil))
      makeRoomForInspector()
    } else {
      showSidebarHiddenForInspector()
      guard wasOpen else { return }
      beginSlide(.leaving)
    }
  }

  // MARK: The inspector's slide

  /// How the split view that holds the workspace's pane and the inspector
  /// column was laid out in one frame.
  struct WorkspaceSplitLayout: Equatable {
    /// The split view's width.
    var width: CGFloat
    /// The width of the divider between the pane and an open inspector.
    var dividerThickness: CGFloat
    /// The workspace pane's width.
    var workspaceWidth: CGFloat
    /// The inspector column's width as far as it has slid in, or nil while
    /// the column is closed.
    var inspectorWidth: CGFloat?
    /// The width of the view the inspector column holds, or nil while the
    /// inspector is closed or closing and where the split view does not
    /// tell. Where that view keeps its width while its column slides in,
    /// this is the width the column ends at.
    var inspectorEndWidth: CGFloat?
  }

  /// The widths of a workspace's pane at the two ends of the inspector's
  /// slide.
  struct WorkspaceWidths: Equatable {
    /// The pane's width without the inspector beside it.
    let withoutInspector: CGFloat
    /// The pane's width once the inspector has finished sliding in or out.
    let settled: CGFloat
  }

  private enum InspectorSlide: Equatable {
    /// Sliding in. `widthsKnown` is false where the pane's width at the end
    /// cannot be told ahead. `endWidth` is the width the split view gives
    /// the inspector, once a frame of the slide has shown it.
    case arriving(widthsKnown: Bool, endWidth: CGFloat?)
    /// Sliding out.
    case leaving
  }

  private struct WorkspaceSplit: Equatable {
    var width: CGFloat
    var dividerThickness: CGFloat
  }

  /// Whether the inspector is open, as the layout was last told.
  private var inspectorIsOpen = false
  /// The slide in progress, or nil while the inspector is at rest.
  private var inspectorSlide: InspectorSlide?
  /// The split view's width and its divider's, as last laid out no wider
  /// than the area right of the sidebar.
  private var workspaceSplit: WorkspaceSplit?
  /// Whether the view the inspector column holds keeps its width while the
  /// column slides in, so that the width the column ends at can be read from
  /// it: nil until a frame of an opening has shown which. Once false it
  /// stays false.
  private var inspectorViewKeepsItsWidth: Bool?
  /// Counts the inspector's slides, so a wait started by one does nothing
  /// once the next has begun.
  @ObservationIgnored private var slideCount = 0

  /// The widths of the workspace's pane at the two ends of the inspector's
  /// slide, or nil where a workspace takes its pane's width on each frame.
  ///
  /// While the inspector opens, `settled` is the pane's width beside it, and
  /// while it closes the pane's full width, each from the slide's first
  /// frame. A workspace that lays itself out for that width, rather than for
  /// the width of the pane as it shrinks or grows, is laid out once for the
  /// whole slide.
  ///
  /// There are no widths while the inspector is at rest, open or closed, and
  /// for a slide whose ends cannot be told ahead: before the split view has
  /// been laid out, on a screen where the inspector takes the sidebar's
  /// place, whose slide changes the pane's width as well, while the window
  /// grows to fit the inspector, once the sidebar shows or hides during the
  /// slide, and for an opening in a window whose split view has shown that
  /// the width the inspector ends at cannot be read from it.
  ///
  /// An opening's `settled` width takes the inspector to open at its ideal
  /// width, until a frame of the slide shows the width the split view gives
  /// it. Where no frame shows one, the ideal width stands for the whole
  /// slide.
  ///
  /// A view reads this in the update that opens or closes the inspector,
  /// before ``inspectorDidChange(isOpen:)`` is called. The widths follow
  /// `inspectorOpen`, so they are the same just before that call and just
  /// after it.
  ///
  /// - Parameters:
  ///   - inspectorOpen: whether the inspector is open now.
  ///   - showsTask: whether it shows a task, whose inspector is wider than a
  ///     habit's or an event's.
  func inspectorSlideWidths(inspectorOpen: Bool, showsTask: Bool) -> WorkspaceWidths? {
    let slide: InspectorSlide?
    if inspectorOpen == inspectorIsOpen {
      slide = inspectorSlide
    } else if inspectorOpen {
      slide = .arriving(widthsKnown: opensAtAKnownWidth, endWidth: nil)
    } else {
      slide = .leaving
    }
    guard let slide, fitsAllColumns, let split = workspaceSplit else { return nil }
    switch slide {
    case .leaving:
      return WorkspaceWidths(withoutInspector: split.width, settled: split.width)
    case .arriving(let widthsKnown, let endWidth):
      guard widthsKnown else { return nil }
      let inspector = endWidth ?? inspectorOpeningWidth(showsTask: showsTask)
      return WorkspaceWidths(
        withoutInspector: split.width,
        settled: split.width - split.dividerThickness - inspector)
    }
  }

  /// The width an inspector opens at: its ideal width.
  private func inspectorOpeningWidth(showsTask: Bool) -> CGFloat {
    showsTask ? taskInspectorIdealWidth : MainWindowLayoutMetrics.inspectorIdealWidth
  }

  /// Whether the pane's width beside an inspector that opens now can be told
  /// ahead: the screen fits all three columns and the window does not have
  /// to grow for the inspector, either of which changes the pane's width on
  /// its own, and no earlier opening has shown that the width the inspector
  /// ends at cannot be read from the split view.
  private var opensAtAKnownWidth: Bool {
    fitsAllColumns && inspectorViewKeepsItsWidth != false && !windowGrowsForInspector
  }

  /// Whether the window is narrower than its columns with the inspector
  /// open, so that opening the inspector makes the window wider.
  private var windowGrowsForInspector: Bool {
    guard let windowWidth else { return false }
    return windowWidth < minimumContentWidth(inspectorOpen: true) - Self.widthTolerance
  }

  /// Takes note of how the split view was laid out in the frame just drawn.
  ///
  /// An opening is over in the frame that shows the inspector at the whole of
  /// its width, and a closing in the frame whose pane fills the split view.
  ///
  /// A split view laid out wider than the area right of the sidebar says
  /// nothing about where the pane comes to rest, and only the width it gives
  /// the inspector is taken from it. The split view is that wide for a frame
  /// or two as the inspector starts to open and as it finishes closing, with
  /// the pane at its full width and the inspector beside it, and for as long
  /// as the inspector stands in the sidebar's place, where a workspace is
  /// given no widths.
  ///
  /// - Parameter showsTask: whether the inspector shows a task.
  func workspaceSplitDidLayOut(_ layout: WorkspaceSplitLayout, showsTask: Bool) {
    takeInspectorEndWidth(from: layout)
    if let detailAreaWidth, layout.width > detailAreaWidth + Self.widthTolerance { return }
    let split = WorkspaceSplit(width: layout.width, dividerThickness: layout.dividerThickness)
    if workspaceSplit != split { workspaceSplit = split }
    switch inspectorSlide {
    case .arriving(_, let endWidth):
      let whole = endWidth ?? inspectorOpeningWidth(showsTask: showsTask)
      if let width = layout.inspectorWidth, width >= whole - Self.widthTolerance {
        inspectorSlide = nil
      }
    case .leaving:
      if layout.workspaceWidth >= layout.width - Self.widthTolerance { inspectorSlide = nil }
    case nil:
      break
    }
  }

  /// Reads the width the inspector ends its opening at from the view its
  /// column holds, where that view keeps its width while the column slides
  /// in.
  ///
  /// A view wider than its column, and at least as wide as an inspector can
  /// be, shows that it does, and its width is the one the column ends at. A
  /// view as wide as a column that has only started to slide in is sized
  /// with the column and tells nothing. The opening that finds this out
  /// keeps the widths it has, and every later opening in the window has
  /// none, so a workspace follows its pane through it.
  private func takeInspectorEndWidth(from layout: WorkspaceSplitLayout) {
    guard inspectorViewKeepsItsWidth != false,
      case .arriving(true, let taken) = inspectorSlide,
      let view = layout.inspectorEndWidth, let column = layout.inspectorWidth
    else { return }
    let narrowest = MainWindowLayoutMetrics.inspectorMinWidth - Self.widthTolerance
    if column > Self.widthTolerance, column < narrowest, abs(view - column) <= Self.widthTolerance {
      inspectorViewKeepsItsWidth = false
      return
    }
    guard view >= narrowest else { return }
    if view > column + Self.widthTolerance, inspectorViewKeepsItsWidth != true {
      inspectorViewKeepsItsWidth = true
    }
    guard inspectorViewKeepsItsWidth == true, taken != view else { return }
    inspectorSlide = .arriving(widthsKnown: true, endWidth: view)
  }

  /// Starts a slide, which ends in the frame that shows the inspector all the
  /// way in or out or, where no frame reports that, after the allowance.
  private func beginSlide(_ slide: InspectorSlide) {
    inspectorSlide = slide
    slideCount += 1
    let count = slideCount
    Task {
      await wait(Self.inspectorSlideAllowance)
      guard count == slideCount, inspectorSlide != nil else { return }
      inspectorSlide = nil
    }
  }

  /// Records the visible width of the window's screen, after the window moves
  /// to another screen or the screen's resolution changes, and fits the
  /// columns to it.
  func screenDidChange(width: CGFloat?, inspectorOpen: Bool) {
    guard width != screenWidth else { return }
    screenWidth = width
    guard inspectorOpen else { return }
    if fitsAllColumns {
      showSidebarHiddenForInspector()
    } else {
      makeRoomForInspector()
    }
  }

  /// Takes note of the sidebar showing or hiding, and returns whether the
  /// inspector must close: true when the sidebar was shown while the inspector
  /// is open on a screen without room for both.
  ///
  /// A sidebar that shows or hides while the inspector slides changes the
  /// pane's width as well, so the slide's ends no longer hold: the slide is
  /// taken as over, and a workspace follows its pane from then on.
  func sidebarVisibilityDidChange(inspectorOpen: Bool) -> Bool {
    if inspectorSlide != nil { inspectorSlide = nil }
    guard isSidebarVisible else { return false }
    sidebarHiddenForInspector = false
    return inspectorOpen && !fitsAllColumns
  }

  private func makeRoomForInspector() {
    guard !fitsAllColumns, isSidebarVisible else { return }
    sidebarHiddenForInspector = true
    columnVisibility = .detailOnly
  }

  private func showSidebarHiddenForInspector() {
    guard sidebarHiddenForInspector else { return }
    sidebarHiddenForInspector = false
    columnVisibility = .all
  }
}
