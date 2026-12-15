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
/// The inspector is told to show or hide only while it is at rest
/// (``presentsInspector(wanted:)``), so the window's views read from the
/// layout, not from the app's selection, whether the inspector is on screen.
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

  /// How often, while the inspector slides, the layout reads the split view
  /// for itself (``readWorkspaceSplit``).
  static let inspectorCheckInterval: Duration = .milliseconds(50)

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

  /// The width the split view has to itself now: the window's, less the
  /// sidebar's while the sidebar shows. Nil before the window is known.
  private var splitViewRoom: CGFloat? {
    guard let windowWidth else { return nil }
    return isSidebarVisible ? windowWidth - sidebarColumnWidth : windowWidth
  }

  /// A divider dragged out on a large display can keep its width when the
  /// window shrinks. Preserve the workspace left by a fully widened task
  /// inspector at the normal window minimum. Below that, give back the
  /// extra inspector width before squeezing Calendar's toolbar.
  func inspectorWidthLimit(showsTask: Bool) -> CGFloat {
    let widest = MainWindowLayoutMetrics.taskInspectorMaxWidth
    let limit = showsTask ? widest : MainWindowLayoutMetrics.inspectorMaxWidth
    guard let splitViewRoom else { return limit }
    let workspace = Self.columnsWidth(sidebar: false, inspector: true) - widest
    return min(limit, max(MainWindowLayoutMetrics.inspectorIdealWidth, splitViewRoom - workspace))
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

  /// Whether the split view is to show the inspector, given whether the app
  /// wants it open.
  ///
  /// The inspector is told to show or hide only while it is at rest. Told to
  /// close while it still slides in, the split view on macOS 27.2 leaves an
  /// empty inspector column part of the way in while SwiftUI counts the
  /// inspector as closed; told to open while it slides out, it finishes
  /// closing and SwiftUI reports it dismissed. So while the inspector slides
  /// this is where the slide is heading, whatever the app wants by then, and
  /// what the app wants is taken up when the slide is over. A close the
  /// person asked for holds the inspector closed from the request until its
  /// slide out is over, while the selection it clears still wants it open
  /// (``closeInspectorAfterSlide(on:close:)``).
  ///
  /// The window's views read this wherever they need to know whether the
  /// inspector is on screen, and report each change of it with
  /// ``inspectorDidChange(isOpen:)``.
  func presentsInspector(wanted: Bool) -> Bool {
    inspectorSlide == nil ? wanted && inspectorSubjectClosing == nil : inspectorIsOpen
  }

  /// The subject the person closed the inspector on, from the request until
  /// the inspector has slid out showing it; nil otherwise, and once the close
  /// is given up (``cancelInspectorClose()``).
  private(set) var inspectorSubjectClosing: InspectorSubject?
  /// The subject the person closed the inspector on, until the slide out is
  /// over even where the close was given up in the meantime, so the
  /// inspector shows it all the way out and opens on it again in the same
  /// view; nil otherwise.
  private(set) var inspectorSubjectLeaving: InspectorSubject?
  /// Clears the selection of ``inspectorSubjectClosing``, run once the
  /// inspector is out.
  @ObservationIgnored private var closeAfterSlide: (@MainActor () -> Void)?
  /// Counts the closes asked for, so the wait started by one does nothing
  /// once a later one has been asked for.
  @ObservationIgnored private var closeRequestCount = 0

  /// Ends text editing in the inspector's column, where a field there is
  /// being edited, and leaves editing elsewhere in the window alone; nil
  /// where there is no split view to look in.
  @ObservationIgnored var endEditingInInspector: (@MainActor () -> Void)?

  /// Whether the event being handled, such as the click or key press that
  /// asks for a close, belongs to another window than the inspector's; nil
  /// where there is no window to compare with.
  @ObservationIgnored var eventIsInAnotherWindow: (@MainActor () -> Bool)?

  /// Whether the inspector is on its way out: held closed for a close the
  /// person asked for, or sliding out. What it shows then takes no clicks.
  var inspectorIsLeaving: Bool {
    inspectorSubjectClosing != nil || (inspectorSlide != nil && !inspectorIsOpen)
  }

  /// Closes the inspector on `subject` the way the person closes it: with
  /// its close button, Escape, or a second click on the subject. The
  /// inspector slides out still showing `subject`, and `close`, which clears
  /// the selection, runs once the slide out is over. A field being edited in
  /// the inspector stops being edited at once, so no keystroke lands in a
  /// panel on its way out.
  ///
  /// Only an inspector that stands open (``inspectorStandsOpen``), closed
  /// from its own window, closes this way. For any other the call runs
  /// nothing and returns false, and the caller clears the selection at
  /// once: a close asked for in another window that shares the selection
  /// does not wait for this one. A request while a close is pending takes
  /// that close's place, so the selection cleared at the end is the one the
  /// person closed last, and returns true. Should no slide out begin, as in
  /// a window that draws nothing, `close` runs after
  /// ``inspectorSlideAllowance``.
  func closeInspectorAfterSlide(
    on subject: InspectorSubject, close: @escaping @MainActor () -> Void
  ) -> Bool {
    guard eventIsInAnotherWindow?() != true,
      inspectorSubjectClosing != nil || inspectorStandsOpen
    else { return false }
    if inspectorSubjectClosing != subject { inspectorSubjectClosing = subject }
    if inspectorSubjectLeaving != subject { inspectorSubjectLeaving = subject }
    closeAfterSlide = close
    endEditingInInspector?()
    closeRequestCount += 1
    let count = closeRequestCount
    Task {
      await wait(Self.inspectorSlideAllowance)
      guard count == closeRequestCount, inspectorSlide == nil else { return }
      finishClose()
    }
    return true
  }

  /// Gives up the close pending on the inspector: the selection stays, and
  /// the inspector opens on it again once its slide out is over.
  func cancelInspectorClose() {
    guard inspectorSubjectClosing != nil else { return }
    closeAfterSlide = nil
    inspectorSubjectClosing = nil
    if inspectorSlide == nil { inspectorSubjectLeaving = nil }
  }

  /// Runs the pending close. The selection is cleared before the close stops
  /// holding the inspector shut, so no reading in between finds the
  /// inspector wanted.
  private func finishClose() {
    guard inspectorSubjectClosing != nil else { return }
    closeAfterSlide?()
    closeAfterSlide = nil
    inspectorSubjectClosing = nil
    if inspectorSlide == nil { inspectorSubjectLeaving = nil }
  }

  /// Counts the times the split view was asked again to show or hide the
  /// inspector.
  ///
  /// The split view on macOS 27.2 drops a request to hide the inspector that
  /// reaches it in the moment the inspector has come to the whole of its
  /// width, and nothing it publishes tells when that moment is over. SwiftUI
  /// passes the request on again whenever the view that presents the
  /// inspector is updated. So while the inspector slides the layout reads
  /// the split view at each ``inspectorCheckInterval``, and counts up here
  /// for as long as the split view has not begun to follow. Making the
  /// inspector's binding reads the count
  /// (``inspectorPresentation(wanted:dismiss:)``), which is what updates the
  /// view that presents the inspector.
  private(set) var inspectorAskCount = 0

  /// The binding the split view's inspector is presented with.
  ///
  /// Its value is ``presentsInspector(wanted:)``. A false set through it is
  /// the person dismissing the inspector, and calls `dismiss`, only while
  /// the inspector stands open (``inspectorStandsOpen``).
  ///
  /// Making the binding reads ``inspectorAskCount``, so a view that makes it
  /// in its body is updated each time the split view is asked again, and
  /// SwiftUI passes the binding's value to the split view at each update.
  ///
  /// - Parameters:
  ///   - wanted: whether the app wants the inspector open, asked each time
  ///     the binding is read.
  ///   - dismiss: closes the inspector for the app, after which `wanted`
  ///     is false.
  func inspectorPresentation(
    wanted: @escaping @MainActor () -> Bool, dismiss: @escaping @MainActor () -> Void
  ) -> Binding<Bool> {
    _ = inspectorAskCount
    return Binding(
      get: { self.presentsInspector(wanted: wanted()) },
      set: { presented in
        if !presented, self.inspectorStandsOpen { dismiss() }
      })
  }

  /// Reads how the split view is laid out at the moment it is called, and
  /// whether the inspector shows a task; nil where there is no split view to
  /// read.
  ///
  /// While the inspector slides the layout calls it at each
  /// ``inspectorCheckInterval`` and takes what it reads as a frame
  /// (``workspaceSplitDidLayOut(_:showsTask:)``): the split view reports no
  /// frame that changes the inspector's view and leaves the pane alone, and
  /// such a frame can be the one the slide ends on. Without it the layout
  /// has the reported frames alone and asks the split view nothing again.
  @ObservationIgnored var readWorkspaceSplit:
    (@MainActor () -> (layout: WorkspaceSplitLayout, showsTask: Bool)?)?

  /// Whether the inspector stands open and at rest, the only time a
  /// dismissal the split view reports is the user's.
  ///
  /// The split view also reports the inspector dismissed as a closing it was
  /// told to make comes to its end. By then the selection may ask for the
  /// inspector again, and taking that report as a dismissal would clear it.
  var inspectorStandsOpen: Bool {
    inspectorIsOpen && inspectorSlide == nil
  }

  /// Whether the inspector is closed and not sliding.
  var inspectorRestsClosed: Bool {
    !inspectorIsOpen && inspectorSlide == nil
  }

  /// Whether the inspector's column is sized for a task, whose inspector is
  /// wider than a habit's or an event's.
  ///
  /// While the split view shows the inspector this is what the selection
  /// asks for. With nothing selected, and while the inspector slides out,
  /// it is what the inspector last showed: an inspector that finishes
  /// sliding in after its selection was cleared, or slides out, keeps the
  /// widths it has.
  ///
  /// - Parameter selected: whether the selection asks the inspector for a
  ///   task (true), for a habit or an event (false), or for nothing (nil).
  func inspectorShowsTask(selected: Bool?) -> Bool {
    if let selected, presentsInspector(wanted: true) { return selected }
    return inspectorLastShowedTask
  }

  /// The ideal width of the inspector's column.
  ///
  /// While the split view shows the inspector it is the ideal width of what
  /// the inspector shows. While the inspector slides out, and while it is
  /// closed, it is the width the column last stood open at. An inspector the
  /// person resized, or one whose subject changed while it stood open, does
  /// not stand at that ideal width, and a closing begins with the split
  /// view bringing the column to the ideal width it is given.
  ///
  /// - Parameters:
  ///   - presented: whether the split view shows the inspector
  ///     (``presentsInspector(wanted:)``).
  ///   - showsTask: whether the column is sized for a task
  ///     (``inspectorShowsTask(selected:)``).
  func inspectorColumnIdealWidth(presented: Bool, showsTask: Bool) -> CGFloat {
    let subject = inspectorOpeningWidth(showsTask: showsTask)
    return presented ? subject : inspectorStandingWidth ?? subject
  }

  /// Takes note of what the inspector shows: a task, or a habit or an event.
  /// A view reports each change of it while the split view shows the
  /// inspector.
  func inspectorSubjectDidChange(isTask: Bool) {
    if inspectorLastShowedTask != isTask { inspectorLastShowedTask = isTask }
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
      beginSlide(.leaving(widthsKnown: true))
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
    /// The pane's width with the inspector open beside it: the width an
    /// opening ends at, and the width the pane stood at before a closing.
    let besideInspector: CGFloat
  }

  private enum InspectorSlide: Equatable {
    /// Sliding in. `widthsKnown` is false where the pane's width at the end
    /// cannot be told ahead. `endWidth` is the width the split view gives
    /// the inspector, once a frame of the slide has shown it.
    case arriving(widthsKnown: Bool, endWidth: CGFloat?)
    /// Sliding out. `widthsKnown` is false once something else has resized
    /// the pane during the slide.
    case leaving(widthsKnown: Bool)

    /// The same slide with the pane's widths at its ends no longer known.
    var withoutWidths: InspectorSlide {
      switch self {
      case .arriving(_, let endWidth): .arriving(widthsKnown: false, endWidth: endWidth)
      case .leaving: .leaving(widthsKnown: false)
      }
    }
  }

  private struct WorkspaceSplit: Equatable {
    var width: CGFloat
    var dividerThickness: CGFloat
  }

  /// Whether the inspector is open, as the layout was last told.
  private var inspectorIsOpen = false
  /// Whether the inspector last showed a task.
  private var inspectorLastShowedTask = false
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
  /// The inspector column's width as last laid out while the inspector stood
  /// open; nil before that, and from the start of an opening until a frame
  /// shows the inspector standing open again.
  @ObservationIgnored private var inspectorStandingWidth: CGFloat?
  /// The inspector column's width as the slide in progress began, where the
  /// split view could be read then.
  @ObservationIgnored private var inspectorWidthAsTheSlideBegan: CGFloat?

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
  /// grows to fit the inspector, from the moment the sidebar shows or hides
  /// during the slide, and for an opening in a window whose split view has
  /// shown that the width the inspector ends at cannot be read from it.
  ///
  /// An opening's `settled` width takes the inspector to open at its ideal
  /// width, until a frame of the slide shows the width the split view gives
  /// it. Where no frame shows one, the ideal width stands for the whole
  /// slide. A closing's `besideInspector` width takes the inspector at the
  /// width it stood open at, or at its ideal width where no frame showed it
  /// standing open.
  ///
  /// A view reads this in the update that opens or closes the inspector,
  /// before ``inspectorDidChange(isOpen:)`` is called. The widths follow
  /// `inspectorOpen`, so they are the same just before that call and just
  /// after it.
  ///
  /// - Parameters:
  ///   - inspectorOpen: whether the split view shows the inspector now
  ///     (``presentsInspector(wanted:)``).
  ///   - showsTask: whether it shows a task, whose inspector is wider than a
  ///     habit's or an event's.
  func inspectorSlideWidths(inspectorOpen: Bool, showsTask: Bool) -> WorkspaceWidths? {
    let slide: InspectorSlide?
    if inspectorOpen == inspectorIsOpen {
      slide = inspectorSlide
    } else if inspectorOpen {
      slide = .arriving(widthsKnown: opensAtAKnownWidth, endWidth: nil)
    } else {
      slide = .leaving(widthsKnown: true)
    }
    guard let slide, fitsAllColumns, let split = workspaceSplit else { return nil }
    switch slide {
    case .leaving(let widthsKnown):
      guard widthsKnown else { return nil }
      let inspector = inspectorStandingWidth ?? inspectorOpeningWidth(showsTask: showsTask)
      return WorkspaceWidths(
        withoutInspector: split.width, settled: split.width,
        besideInspector: split.width - split.dividerThickness - inspector)
    case .arriving(let widthsKnown, let endWidth):
      guard widthsKnown else { return nil }
      let inspector = endWidth ?? inspectorOpeningWidth(showsTask: showsTask)
      let beside = split.width - split.dividerThickness - inspector
      return WorkspaceWidths(
        withoutInspector: split.width, settled: beside, besideInspector: beside)
    }
  }

  /// The width a workspace's pane has beside the inspector the split view
  /// shows or is about to show, which a workspace divides among columns of
  /// its own.
  ///
  /// While the inspector stands open it is the pane's own width. While the
  /// inspector slides in it is the width the pane ends at, from the update
  /// that opens the inspector on, where that width can be told ahead
  /// (``inspectorSlideWidths(inspectorOpen:showsTask:)``). Otherwise it is
  /// an estimate, a divider or two wider than the pane: what the inspector
  /// leaves of the area right of the sidebar, at the width the slide has
  /// shown it ends at, the width it stands at, or its ideal width.
  ///
  /// - Parameters:
  ///   - paneWidth: the pane's width as laid out now, or zero before it is
  ///     laid out.
  ///   - showsTask: whether the inspector shows a task, whose inspector is
  ///     wider than a habit's or an event's.
  func workspaceWidthBesideInspector(paneWidth: CGFloat, showsTask: Bool) -> CGFloat {
    if inspectorStandsOpen, paneWidth > 0 { return paneWidth }
    if let widths = inspectorSlideWidths(inspectorOpen: true, showsTask: showsTask) {
      return widths.settled
    }
    guard let detailAreaWidth else { return paneWidth }
    let inspector: CGFloat
    if case .arriving(_, let endWidth?) = inspectorSlide {
      inspector = endWidth
    } else if inspectorStandsOpen, let inspectorStandingWidth {
      inspector = inspectorStandingWidth
    } else {
      inspector = inspectorOpeningWidth(showsTask: showsTask)
    }
    return detailAreaWidth - inspector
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
  /// its width, and a closing in the frame that shows the inspector's column
  /// closed and the pane filling the split view. A frame whose pane all but
  /// fills the split view beside a column still closing does not end the
  /// slide: the inspector is not yet at rest.
  ///
  /// A split view laid out wider than the area right of the sidebar says
  /// nothing about where the pane comes to rest, and only the width it gives
  /// the inspector is taken from it. The split view is that wide for a frame
  /// or two as the inspector starts to open and as it finishes closing, with
  /// the pane at its full width and the inspector beside it, and for as long
  /// as the inspector stands in the sidebar's place, where a workspace is
  /// given no widths.
  ///
  /// A slide ends on a frame no wider than the split view has room for
  /// (``splitViewRoom``), which where the inspector stands in the sidebar's
  /// place is the window's whole width.
  ///
  /// - Parameter showsTask: whether the inspector shows a task.
  func workspaceSplitDidLayOut(_ layout: WorkspaceSplitLayout, showsTask: Bool) {
    takeInspectorEndWidth(from: layout)
    if detailAreaWidth.map({ layout.width <= $0 + Self.widthTolerance }) ?? true {
      let split = WorkspaceSplit(width: layout.width, dividerThickness: layout.dividerThickness)
      if workspaceSplit != split { workspaceSplit = split }
    }
    if let splitViewRoom, layout.width > splitViewRoom + Self.widthTolerance { return }
    switch inspectorSlide {
    case .arriving(_, let endWidth):
      let whole = endWidth ?? inspectorOpeningWidth(showsTask: showsTask)
      if let width = layout.inspectorWidth, width >= whole - Self.widthTolerance {
        endSlide()
      }
    case .leaving:
      if layout.inspectorWidth == nil, layout.workspaceWidth >= layout.width - Self.widthTolerance {
        endSlide()
      }
    case nil:
      break
    }
    if inspectorStandsOpen, let width = layout.inspectorWidth, inspectorStandingWidth != width {
      inspectorStandingWidth = width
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
  ///
  /// An opening that gives a workspace no widths reads the view's width for
  /// its own end alone, once a frame has shown the view wider than its
  /// column: the width the inspector was expected to open at does not hold
  /// where the window grows for it.
  private func takeInspectorEndWidth(from layout: WorkspaceSplitLayout) {
    guard case .arriving(let widthsKnown, let taken) = inspectorSlide,
      let view = layout.inspectorEndWidth, let column = layout.inspectorWidth
    else { return }
    let narrowest = MainWindowLayoutMetrics.inspectorMinWidth - Self.widthTolerance
    guard widthsKnown else {
      guard view >= narrowest, taken != view, taken != nil || view > column + Self.widthTolerance
      else { return }
      inspectorSlide = .arriving(widthsKnown: false, endWidth: view)
      return
    }
    guard inspectorViewKeepsItsWidth != false else { return }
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
  /// way in or out or, where no frame shows that, after the allowance.
  ///
  /// While it goes on the layout reads the split view at each interval,
  /// takes what it reads as a frame, and asks the split view again if it
  /// has not begun to follow.
  private func beginSlide(_ slide: InspectorSlide) {
    if case .arriving = slide { inspectorStandingWidth = nil }
    inspectorSlide = slide
    inspectorWidthAsTheSlideBegan = readWorkspaceSplit?()?.layout.inspectorWidth
    slideCount += 1
    let count = slideCount
    Task {
      await wait(Self.inspectorSlideAllowance)
      guard count == slideCount, inspectorSlide != nil else { return }
      endSlide()
    }
    Task {
      while true {
        await wait(Self.inspectorCheckInterval)
        guard count == slideCount, inspectorSlide != nil, let read = readWorkspaceSplit?()
        else { return }
        workspaceSplitDidLayOut(read.layout, showsTask: read.showsTask)
        guard let slide = inspectorSlide else { return }
        if !splitViewFollows(slide, in: read.layout) { inspectorAskCount += 1 }
      }
    }
  }

  @ObservationIgnored private(set) var slideEndedAt: ContinuousClock.Instant?

  /// Ends the slide in progress, and runs a close the person asked for
  /// (``closeInspectorAfterSlide(on:close:)``), which waits for nothing
  /// more once a slide is over.
  private func endSlide() {
    slideEndedAt = .now
    inspectorSlide = nil
    finishClose()
    inspectorSubjectLeaving = nil
  }

  /// Whether the split view laid out as `split` has begun `slide`.
  ///
  /// For a slide in, it shows the inspector's column, however narrow. For a
  /// slide out, it counts the inspector as hidden, or shows its column
  /// narrower than it was as the slide began, or closed. A split view that
  /// does not tell whether it counts the inspector as hidden is taken to
  /// follow.
  private func splitViewFollows(_ slide: InspectorSlide, in split: WorkspaceSplitLayout) -> Bool {
    switch slide {
    case .arriving:
      return split.inspectorWidth != nil
    case .leaving:
      guard let column = split.inspectorWidth, split.inspectorEndWidth != nil else { return true }
      guard let before = inspectorWidthAsTheSlideBegan else { return false }
      return column < before - Self.widthTolerance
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
  /// pane's width as well, so the widths at the slide's ends no longer hold,
  /// and a workspace follows its pane through the rest of the slide.
  func sidebarVisibilityDidChange(inspectorOpen: Bool) -> Bool {
    if let slide = inspectorSlide, slide != slide.withoutWidths {
      inspectorSlide = slide.withoutWidths
    }
    guard isSidebarVisible else { return false }
    sidebarHiddenForInspector = false
    // A close the person asked for is already taking the inspector out, and
    // the sidebar it brings back closes nothing more.
    return inspectorOpen && inspectorSubjectClosing == nil && !fitsAllColumns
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
