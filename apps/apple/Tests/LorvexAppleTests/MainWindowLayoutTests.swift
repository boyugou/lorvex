import Foundation
import SwiftUI
import Synchronization
import Testing

@testable import LorvexApple

/// The window keeps its width when the inspector takes the sidebar’s place.
@MainActor
struct MainWindowLayoutTests {
  /// The visible width of a 13-inch display at a larger text size.
  private static let narrow: CGFloat = 1147
  private static let wide: CGFloat = 1440

  private static func layout(screenWidth: CGFloat?) -> MainWindowLayout {
    let layout = MainWindowLayout()
    layout.screenDidChange(width: screenWidth, inspectorOpen: false)
    return layout
  }

  @Test("Each set of columns needs its own width: 1320, 1000, 1088, 768")
  func columnWidths() {
    #expect(MainWindowLayout.columnsWidth(sidebar: true, inspector: true) == 1320)
    #expect(MainWindowLayout.columnsWidth(sidebar: true, inspector: false) == 1000)
    #expect(MainWindowLayout.columnsWidth(sidebar: false, inspector: true) == 1088)
    #expect(MainWindowLayout.columnsWidth(sidebar: false, inspector: false) == 768)
  }

  @Test("On a narrow screen the inspector hides the sidebar, and closing it shows the sidebar again")
  func narrowScreenSwapsTheSidebarForTheInspector() {
    let layout = Self.layout(screenWidth: Self.narrow)
    #expect(!layout.fitsAllColumns)

    layout.inspectorDidChange(isOpen: true)
    #expect(layout.columnVisibility == .detailOnly)
    #expect(layout.minimumContentWidth == 1000)

    layout.inspectorDidChange(isOpen: false)
    #expect(layout.columnVisibility == .all)
    #expect(layout.minimumContentWidth == 1000)
  }

  @Test("On a wide screen the sidebar stays beside the inspector")
  func wideScreenKeepsTheSidebar() {
    let layout = Self.layout(screenWidth: Self.wide)
    layout.inspectorDidChange(isOpen: true)
    #expect(layout.columnVisibility == .all)
    #expect(layout.minimumContentWidth == 1000)
  }

  @Test("Widening a tiled window restores only a sidebar the inspector borrowed")
  func resizeWhileInspecting() {
    let layout = Self.layout(screenWidth: 1920)
    layout.windowWidth = 1000
    layout.windowDidAppear(inspectorOpen: true)
    #expect(layout.columnVisibility == .detailOnly)
    layout.screenDidChange(width: 2560, inspectorOpen: true)
    #expect(layout.columnVisibility == .detailOnly)
    layout.windowWidth = 1320
    #expect(layout.columnVisibility == .all)
    #expect(!layout.sidebarVisibilityDidChange(inspectorOpen: true))
    layout.windowWidth = 1319
    #expect(layout.columnVisibility == .detailOnly)
    #expect(layout.minimumContentWidth == 1000)
    layout.inspectorDidChange(isOpen: false)
    #expect(layout.columnVisibility == .all)

    layout.columnVisibility = .detailOnly
    layout.inspectorDidChange(isOpen: true)
    layout.windowWidth = 1440
    #expect(layout.columnVisibility == .detailOnly)
    layout.windowWidth = 768
    layout.inspectorDidChange(isOpen: false)
    #expect(layout.columnVisibility == .detailOnly)
    #expect(layout.minimumContentWidth == 768)
  }

  @Test("A wide workspace gives a task inspector room for longer notes")
  func taskInspectorUsesAvailableWidth() {
    let layout = Self.layout(screenWidth: 1_728)
    layout.sidebarWidth = 232
    layout.windowWidth = 1_320
    #expect(layout.taskInspectorIdealWidth == 320)
    layout.windowWidth = 1_440
    #expect(layout.taskInspectorIdealWidth == 440)
    layout.windowWidth = 1_728
    #expect(layout.taskInspectorIdealWidth == 500)
    #expect(layout.minimumContentWidth == 1000)
  }

  @Test("A manually widened inspector leaves room for the toolbar after a window shrinks")
  func inspectorLimitFollowsAvailableRoom() {
    let layout = Self.layout(screenWidth: 866)
    layout.inspectorDidChange(isOpen: true)
    layout.windowWidth = 866
    #expect(layout.inspectorWidthLimit(showsTask: true) == 320)
    #expect(layout.inspectorWidthLimit(showsTask: false) == 320)
    layout.windowWidth = 988
    #expect(layout.inspectorWidthLimit(showsTask: true) == 400)
    #expect(layout.inspectorWidthLimit(showsTask: false) == 380)
    layout.windowWidth = 1088
    #expect(layout.inspectorWidthLimit(showsTask: true) == 500)
    layout.screenDidChange(width: 1440, inspectorOpen: true)
    layout.windowWidth = 1320
    layout.sidebarWidth = 232
    #expect(layout.inspectorWidthLimit(showsTask: true) == 500)
    layout.sidebarWidth = 300
    #expect(layout.inspectorWidthLimit(showsTask: true) == 432)
  }

  @Test("The floor never exceeds the screen, even without the sidebar")
  func floorStaysWithinTheScreen() {
    let layout = Self.layout(screenWidth: 900)
    layout.inspectorDidChange(isOpen: true)
    #expect(layout.columnVisibility == .detailOnly)
    #expect(layout.minimumContentWidth == 900)
  }

  @Test("A sidebar the person hid stays hidden after the inspector closes")
  func personHiddenSidebarStaysHidden() {
    let layout = Self.layout(screenWidth: Self.narrow)
    layout.columnVisibility = .detailOnly
    #expect(!layout.sidebarVisibilityDidChange(inspectorOpen: false))

    layout.inspectorDidChange(isOpen: true)
    layout.inspectorDidChange(isOpen: false)
    #expect(layout.columnVisibility == .detailOnly)
    #expect(layout.minimumContentWidth == 768)
  }

  @Test("Showing the sidebar beside an open inspector closes the inspector only on a narrow screen")
  func showingTheSidebarClosesTheInspectorWithoutRoom() {
    let narrow = Self.layout(screenWidth: Self.narrow)
    narrow.inspectorDidChange(isOpen: true)
    narrow.columnVisibility = .all
    #expect(narrow.sidebarVisibilityDidChange(inspectorOpen: true))
    // Once the inspector closes, the sidebar the person showed stays.
    narrow.inspectorDidChange(isOpen: false)
    #expect(narrow.columnVisibility == .all)

    let wide = Self.layout(screenWidth: Self.wide)
    wide.columnVisibility = .detailOnly
    wide.inspectorDidChange(isOpen: true)
    wide.columnVisibility = .all
    #expect(!wide.sidebarVisibilityDidChange(inspectorOpen: true))
  }

  @Test("The layout's own sidebar changes never ask the inspector to close")
  func layoutChangesDoNotCloseTheInspector() {
    let layout = Self.layout(screenWidth: Self.narrow)
    layout.inspectorDidChange(isOpen: true)
    #expect(!layout.sidebarVisibilityDidChange(inspectorOpen: true))
    layout.inspectorDidChange(isOpen: false)
    #expect(!layout.sidebarVisibilityDidChange(inspectorOpen: false))
  }

  @Test("Moving between a narrow and a wide screen with the inspector open re-fits the sidebar")
  func screenChangesRefitTheColumns() {
    let layout = Self.layout(screenWidth: Self.narrow)
    layout.inspectorDidChange(isOpen: true)
    #expect(layout.columnVisibility == .detailOnly)

    layout.screenDidChange(width: Self.wide, inspectorOpen: true)
    #expect(layout.columnVisibility == .all)
    #expect(layout.minimumContentWidth == 1000)

    layout.screenDidChange(width: Self.narrow, inspectorOpen: true)
    #expect(layout.columnVisibility == .detailOnly)
    #expect(layout.minimumContentWidth == 1000)
  }

  @Test("Before the window is on a screen, all columns count as fitting and the floor is uncapped")
  func unknownScreenFitsEverything() {
    let layout = Self.layout(screenWidth: nil)
    #expect(layout.fitsAllColumns)
    layout.inspectorDidChange(isOpen: true)
    #expect(layout.columnVisibility == .all)
    #expect(layout.minimumContentWidth == 1000)
  }

  @Test("The width right of the sidebar counts a sidebar hidden for the inspector, not one the person hid")
  func detailAreaWidthCountsASidebarThatReturns() {
    let layout = Self.layout(screenWidth: Self.narrow)
    #expect(layout.detailAreaWidth == nil)
    layout.windowWidth = 1100
    // Before the sidebar is laid out it counts at its ideal width.
    #expect(layout.detailAreaWidth == 1100 - SidebarMetrics.columnIdealWidth)
    layout.sidebarWidth = 250
    #expect(layout.detailAreaWidth == 850)

    // The inspector takes the sidebar's place. The hidden sidebar reports no
    // width and still counts, because it returns when the inspector closes.
    layout.inspectorDidChange(isOpen: true)
    #expect(layout.columnVisibility == .detailOnly)
    layout.sidebarWidth = 0
    #expect(layout.detailAreaWidth == 1100 - SidebarMetrics.columnIdealWidth)
    layout.inspectorDidChange(isOpen: false)
    #expect(layout.detailAreaWidth == 1100 - SidebarMetrics.columnIdealWidth)

    // A sidebar the person hid gives its width to the workspace.
    layout.columnVisibility = .detailOnly
    #expect(!layout.sidebarVisibilityDidChange(inspectorOpen: false))
    #expect(layout.detailAreaWidth == 1100)
  }

  // MARK: The inspector's slide

  private typealias Widths = MainWindowLayout.WorkspaceWidths

  /// The split view of a 1440 point window beside a 180 point sidebar and
  /// its divider, and what it leaves the workspace beside a task inspector
  /// at its ideal 492 points and beside another inspector at its 320.
  private static let splitWidth: CGFloat = 1_259
  private static let besideTask: CGFloat = 766
  private static let besideOther: CGFloat = 938

  private static let opening = Widths(
    withoutInspector: splitWidth, settled: besideTask, besideInspector: besideTask)
  private static let closing = Widths(
    withoutInspector: splitWidth, settled: splitWidth, besideInspector: besideTask)

  /// One frame of the split view: the pane, a one point divider, the
  /// inspector column as far as it has slid in, and the width of the view
  /// that column holds.
  private static func frame(
    split: CGFloat = splitWidth, workspace: CGFloat, inspector: CGFloat? = nil,
    end: CGFloat? = nil
  ) -> MainWindowLayout.WorkspaceSplitLayout {
    MainWindowLayout.WorkspaceSplitLayout(
      width: split, dividerThickness: 1, workspaceWidth: workspace, inspectorWidth: inspector,
      inspectorEndWidth: end)
  }

  /// A layout whose window is laid out and at rest with the inspector
  /// closed. `waits` stands in for the wait for a slide to end and `checks`
  /// for the wait before each reading of the split view; without one, that
  /// wait never ends by itself.
  private static func slidingLayout(
    screenWidth: CGFloat = 1_728, windowWidth: CGFloat = 1_440, sidebarWidth: CGFloat = 180,
    waits: LayoutWaits? = nil, checks: LayoutWaits? = nil
  ) -> MainWindowLayout {
    let layout = MainWindowLayout(wait: { duration in
      if let waits = duration == MainWindowLayout.inspectorSlideAllowance ? waits : checks {
        await waits.wait()
      } else {
        try? await Task.sleep(for: .seconds(3_600))
      }
    })
    layout.screenDidChange(width: screenWidth, inspectorOpen: false)
    layout.windowWidth = windowWidth
    layout.sidebarWidth = sidebarWidth
    layout.windowDidAppear(inspectorOpen: false)
    let split = windowWidth - sidebarWidth - 1
    layout.workspaceSplitDidLayOut(frame(split: split, workspace: split), showsTask: false)
    return layout
  }

  /// A layout whose task inspector has slid in and stands open.
  private static func layoutWithOpenTaskInspector(
    waits: LayoutWaits? = nil, checks: LayoutWaits? = nil
  ) -> MainWindowLayout {
    let layout = slidingLayout(waits: waits, checks: checks)
    layout.inspectorDidChange(isOpen: true)
    layout.workspaceSplitDidLayOut(
      frame(workspace: besideTask, inspector: 492, end: 492), showsTask: true)
    return layout
  }

  private func widths(_ layout: MainWindowLayout, open: Bool, task: Bool = true) -> Widths? {
    layout.inspectorSlideWidths(inspectorOpen: open, showsTask: task)
  }

  @Test("With the inspector at rest, closed or open, a workspace takes its pane's width")
  func noWidthsAtRest() {
    let closed = Self.slidingLayout()
    #expect(widths(closed, open: false) == nil)
    closed.inspectorDidChange(isOpen: false)
    #expect(widths(closed, open: false) == nil)

    let open = Self.layoutWithOpenTaskInspector()
    #expect(widths(open, open: true) == nil)
    // Another subject in the open inspector is no slide.
    #expect(widths(open, open: true, task: false) == nil)
  }

  @Test("An opening gives the pane's width beside the inspector from the update that opens it")
  func openingSettlesBesideTheInspector() {
    let layout = Self.slidingLayout()
    // The view reads the widths in the update that opens the inspector,
    // before the layout is told.
    #expect(widths(layout, open: true) == Self.opening)
    #expect(
      widths(layout, open: true, task: false)
        == Widths(
          withoutInspector: Self.splitWidth, settled: Self.besideOther,
          besideInspector: Self.besideOther))
    layout.inspectorDidChange(isOpen: true)
    #expect(widths(layout, open: true) == Self.opening)
  }

  @Test("An opening is over in the frame that shows the inspector all the way in")
  func openingEndsWithTheInspectorAllTheWayIn() {
    let layout = Self.slidingLayout()
    layout.inspectorDidChange(isOpen: true)
    for (workspace, inspector) in [(1_258, 0), (1_000, 258), (800, 458)] as [(CGFloat, CGFloat)] {
      layout.workspaceSplitDidLayOut(
        Self.frame(workspace: workspace, inspector: inspector, end: 492), showsTask: true)
      #expect(widths(layout, open: true) == Self.opening)
    }
    layout.workspaceSplitDidLayOut(
      Self.frame(workspace: Self.besideTask, inspector: 492, end: 492), showsTask: true)
    #expect(widths(layout, open: true) == nil)
  }

  @Test("The width of the inspector's view replaces the ideal width the opening began with")
  func openingTakesTheInspectorsWidthFromTheSplitView() {
    let layout = Self.slidingLayout()
    layout.inspectorDidChange(isOpen: true)
    #expect(widths(layout, open: true) == Self.opening)
    // The split view opens this inspector 430 points wide, not its ideal 492:
    // the view in the column is that wide while the column has yet to show.
    let beside: CGFloat = Self.splitWidth - 1 - 430
    layout.workspaceSplitDidLayOut(
      Self.frame(workspace: 1_258, inspector: 0, end: 430), showsTask: true)
    #expect(
      widths(layout, open: true)
        == Widths(withoutInspector: Self.splitWidth, settled: beside, besideInspector: beside))
    // The pane stops short of the width the ideal would have left it, and
    // the opening is over there.
    layout.workspaceSplitDidLayOut(
      Self.frame(workspace: beside, inspector: 430, end: 430), showsTask: true)
    #expect(widths(layout, open: true) == nil)
  }

  @Test(
    "An inspector view sized with its column tells no width: that opening keeps the widths it began with, and later ones follow the pane"
  )
  func anInspectorViewSizedWithItsColumnTellsNoWidth() {
    let layout = Self.slidingLayout()
    layout.inspectorDidChange(isOpen: true)
    #expect(widths(layout, open: true) == Self.opening)
    // The view is as wide as the column has come, 83 points of 492.
    layout.workspaceSplitDidLayOut(
      Self.frame(workspace: 1_175, inspector: 83, end: 83), showsTask: true)
    #expect(widths(layout, open: true) == Self.opening)
    // A view seen wider than its column later does not undo that.
    layout.workspaceSplitDidLayOut(
      Self.frame(workspace: 900, inspector: 358, end: 400), showsTask: true)
    #expect(widths(layout, open: true) == Self.opening)
    layout.workspaceSplitDidLayOut(
      Self.frame(workspace: Self.besideTask, inspector: 492, end: 492), showsTask: true)
    #expect(widths(layout, open: true) == nil)

    // A closing needs no width from the inspector.
    #expect(widths(layout, open: false) == Self.closing)
    layout.inspectorDidChange(isOpen: false)
    layout.workspaceSplitDidLayOut(Self.frame(workspace: Self.splitWidth), showsTask: false)
    #expect(widths(layout, open: false) == nil)

    #expect(widths(layout, open: true) == nil)
    layout.inspectorDidChange(isOpen: true)
    #expect(widths(layout, open: true) == nil)
  }

  @Test(
    "Where the inspector takes the sidebar's place its view does not show whether views keep their width, and a wider screen later has widths"
  )
  func theInspectorsViewShowsNothingWhereItTakesTheSidebarsPlace() {
    let layout = Self.slidingLayout(screenWidth: Self.narrow, windowWidth: 1_147)
    layout.inspectorDidChange(isOpen: true)
    layout.workspaceSplitDidLayOut(
      Self.frame(split: 1_147, workspace: 1_063, inspector: 83, end: 83), showsTask: true)
    layout.workspaceSplitDidLayOut(
      Self.frame(split: 1_147, workspace: 826, inspector: 320, end: 320), showsTask: true)
    layout.inspectorDidChange(isOpen: false)
    layout.workspaceSplitDidLayOut(Self.frame(split: 966, workspace: 966), showsTask: false)

    layout.screenDidChange(width: 1_728, inspectorOpen: false)
    layout.windowWidth = 1_440
    layout.workspaceSplitDidLayOut(Self.frame(workspace: Self.splitWidth), showsTask: false)
    #expect(widths(layout, open: true) == Self.opening)
  }

  @Test("A view as wide as its column, seen no wider, is not taken for the width the opening ends at")
  func aViewAsWideAsItsColumnIsNotTheEndWidth() {
    let layout = Self.slidingLayout()
    layout.inspectorDidChange(isOpen: true)
    // Wide enough to be an inspector's whole width, and still sliding in.
    layout.workspaceSplitDidLayOut(
      Self.frame(workspace: 948, inspector: 310, end: 310), showsTask: true)
    #expect(widths(layout, open: true) == Self.opening)
    layout.workspaceSplitDidLayOut(
      Self.frame(workspace: Self.besideTask, inspector: 492, end: 492), showsTask: true)
    #expect(widths(layout, open: true) == nil)
  }

  @Test(
    "A closing gives the pane's full width from the update that closes the inspector, until the pane fills the split view"
  )
  func closingSettlesAtFullWidth() {
    let layout = Self.layoutWithOpenTaskInspector()
    #expect(widths(layout, open: false) == Self.closing)
    layout.inspectorDidChange(isOpen: false)
    #expect(widths(layout, open: false) == Self.closing)
    for (workspace, inspector) in [(988, 270), (1_100, 158), (1_250, 8)] as [(CGFloat, CGFloat)] {
      layout.workspaceSplitDidLayOut(
        Self.frame(workspace: workspace, inspector: inspector), showsTask: false)
      #expect(widths(layout, open: false) == Self.closing)
    }
    // A column already read as closed beside a pane that is still growing.
    layout.workspaceSplitDidLayOut(Self.frame(workspace: 1_255), showsTask: false)
    #expect(widths(layout, open: false) == Self.closing)
    // A pane that all but fills the split view beside a column not yet
    // closed.
    layout.workspaceSplitDidLayOut(
      Self.frame(workspace: Self.splitWidth - 0.3, inspector: 0.3), showsTask: false)
    #expect(widths(layout, open: false) == Self.closing)
    layout.workspaceSplitDidLayOut(Self.frame(workspace: Self.splitWidth), showsTask: false)
    #expect(widths(layout, open: false) == nil)
  }

  @Test("A frame laid out wider than the window ends no slide and gives no width but the inspector's")
  func framesWiderThanTheWindowArePassedOver() {
    let layout = Self.slidingLayout()
    layout.inspectorDidChange(isOpen: true)
    // The pane at its full width with the inspector beside it, in a split
    // view wider than the 1260 points right of the sidebar.
    let beside = Widths(
      withoutInspector: Self.splitWidth, settled: Self.splitWidth - 1 - 483,
      besideInspector: Self.splitWidth - 1 - 483)
    layout.workspaceSplitDidLayOut(
      Self.frame(split: 1_500, workspace: Self.splitWidth, inspector: 240, end: 483),
      showsTask: true)
    #expect(widths(layout, open: true) == beside)
    layout.workspaceSplitDidLayOut(
      Self.frame(split: 1_743, workspace: Self.splitWidth, inspector: 483, end: 483),
      showsTask: true)
    #expect(widths(layout, open: true) == beside)

    let open = Self.layoutWithOpenTaskInspector()
    open.inspectorDidChange(isOpen: false)
    open.workspaceSplitDidLayOut(
      Self.frame(split: 1_280, workspace: Self.splitWidth, inspector: 20), showsTask: false)
    #expect(widths(open, open: false) == Self.closing)
  }

  @Test(
    "While the person widens the window during opening the workspace follows its pane, and the next slide starts from the window's new width"
  )
  func resizingDuringOpeningFollowsThePane() {
    // 1200 points hold the sidebar and the workspace, and not the inspector
    // as well.
    let layout = Self.slidingLayout(windowWidth: 1_200, sidebarWidth: 232)
    #expect(widths(layout, open: true) == nil)
    layout.inspectorDidChange(isOpen: true)
    #expect(widths(layout, open: true) == nil)
    layout.windowWidth = 1_320
    layout.workspaceSplitDidLayOut(
      Self.frame(split: 1_087, workspace: 900, inspector: 186, end: 320), showsTask: true)
    #expect(widths(layout, open: true) == nil)
    layout.workspaceSplitDidLayOut(
      Self.frame(split: 1_087, workspace: 766, inspector: 320, end: 320), showsTask: true)
    #expect(widths(layout, open: true) == nil)

    #expect(
      widths(layout, open: false)
        == Widths(withoutInspector: 1_087, settled: 1_087, besideInspector: 766))
  }

  @Test(
    "The sidebar showing or hiding during a slide takes the slide's widths away, and the next slide has widths again")
  func aSidebarShowingOrHidingTakesTheWidthsAway() {
    let layout = Self.slidingLayout()
    layout.inspectorDidChange(isOpen: true)
    #expect(widths(layout, open: true) == Self.opening)
    layout.columnVisibility = .detailOnly
    #expect(!layout.sidebarVisibilityDidChange(inspectorOpen: true))
    #expect(widths(layout, open: true) == nil)
    // The inspector slides on, so it is not yet told to close.
    #expect(layout.presentsInspector(wanted: false))
    // Later frames of the opening bring no widths back, and the last of
    // them ends it at the width its view has, which is not the 500 points a
    // task inspector would open at beside no sidebar.
    layout.workspaceSplitDidLayOut(
      Self.frame(split: 1_440, workspace: 1_100, inspector: 339, end: 492), showsTask: true)
    #expect(widths(layout, open: true) == nil)
    #expect(layout.presentsInspector(wanted: false))
    layout.workspaceSplitDidLayOut(
      Self.frame(split: 1_440, workspace: 947, inspector: 492, end: 492), showsTask: true)
    #expect(widths(layout, open: true) == nil)
    #expect(!layout.presentsInspector(wanted: false))

    layout.inspectorDidChange(isOpen: false)
    #expect(
      widths(layout, open: false)
        == Widths(withoutInspector: 1_440, settled: 1_440, besideInspector: 947))
    layout.columnVisibility = .all
    #expect(!layout.sidebarVisibilityDidChange(inspectorOpen: false))
    #expect(widths(layout, open: false) == nil)
    #expect(!layout.presentsInspector(wanted: true))

    layout.workspaceSplitDidLayOut(Self.frame(workspace: Self.splitWidth), showsTask: false)
    #expect(widths(layout, open: true) == Self.opening)
  }

  @Test("A slide no frame ends is over after the allowance")
  func slidesEndAfterTheAllowance() async {
    let waits = LayoutWaits()
    let layout = Self.slidingLayout(waits: waits)
    layout.inspectorDidChange(isOpen: true)
    #expect(await waits.started(1))
    #expect(widths(layout, open: true) == Self.opening)
    #expect(await waits.endNext())
    #expect(widths(layout, open: true) == nil)

    layout.inspectorDidChange(isOpen: false)
    #expect(await waits.started(1))
    #expect(widths(layout, open: false) == Self.closing)
    #expect(await waits.endNext())
    #expect(widths(layout, open: false) == nil)
  }

  @Test("The allowance of a slide that another has replaced ends nothing")
  func aLaterSlideOutlivesAnEarlierAllowance() async {
    let waits = LayoutWaits()
    let layout = Self.layoutWithOpenTaskInspector(waits: waits)
    layout.inspectorDidChange(isOpen: false)
    #expect(await waits.started(2))
    // The opening's allowance runs out while the inspector is closing.
    #expect(await waits.endNext())
    #expect(widths(layout, open: false) == Self.closing)
    #expect(await waits.endNext())
    #expect(widths(layout, open: false) == nil)
  }

  // MARK: Showing and hiding the inspector

  @Test("At rest the split view shows the inspector whenever the selection asks for it")
  func presentationFollowsTheSelectionAtRest() {
    let closed = Self.slidingLayout()
    #expect(!closed.presentsInspector(wanted: false))
    #expect(closed.presentsInspector(wanted: true))
    #expect(!closed.inspectorStandsOpen)

    let open = Self.layoutWithOpenTaskInspector()
    #expect(open.presentsInspector(wanted: true))
    #expect(!open.presentsInspector(wanted: false))
    #expect(open.inspectorStandsOpen)
  }

  @Test("An inspector asked to close while it slides in is shown until it is all the way in")
  func aClosingWaitsForTheOpeningToEnd() {
    let layout = Self.slidingLayout()
    layout.inspectorDidChange(isOpen: true)
    layout.inspectorSubjectDidChange(isTask: true)
    #expect(layout.presentsInspector(wanted: false))
    #expect(!layout.inspectorStandsOpen)
    // With nothing selected any more, and before a frame has shown the width
    // the inspector ends at, the opening keeps a task inspector's widths.
    #expect(widths(layout, open: true, task: layout.inspectorShowsTask(selected: nil)) == Self.opening)
    #expect(widths(layout, open: true, task: false) != Self.opening)
    layout.workspaceSplitDidLayOut(
      Self.frame(workspace: 900, inspector: 358, end: 492), showsTask: true)
    #expect(layout.presentsInspector(wanted: false))

    layout.workspaceSplitDidLayOut(
      Self.frame(workspace: Self.besideTask, inspector: 492, end: 492), showsTask: true)
    #expect(!layout.presentsInspector(wanted: false))
    // The closing that follows has widths from its first update.
    #expect(widths(layout, open: false) == Self.closing)
  }

  @Test("An inspector asked to open while it slides out stays hidden until its column is closed")
  func anOpeningWaitsForTheClosingToEnd() {
    let layout = Self.layoutWithOpenTaskInspector()
    layout.inspectorDidChange(isOpen: false)
    #expect(!layout.presentsInspector(wanted: true))
    #expect(!layout.inspectorStandsOpen)
    layout.workspaceSplitDidLayOut(Self.frame(workspace: 1_100, inspector: 158), showsTask: true)
    #expect(!layout.presentsInspector(wanted: true))
    #expect(widths(layout, open: false) == Self.closing)
    // The pane all but fills the split view, and the column is not closed.
    layout.workspaceSplitDidLayOut(
      Self.frame(workspace: Self.splitWidth - 0.3, inspector: 0.3), showsTask: true)
    #expect(!layout.presentsInspector(wanted: true))

    layout.workspaceSplitDidLayOut(Self.frame(workspace: Self.splitWidth), showsTask: true)
    #expect(layout.presentsInspector(wanted: true))
    #expect(!layout.inspectorStandsOpen)
    // The opening that follows has widths from its first update.
    #expect(widths(layout, open: true) == Self.opening)
  }

  @Test(
    "The inspector's column keeps the widths of what it last showed while nothing is selected and while it slides out")
  func theInspectorKeepsItsSubjectsWidths() {
    let layout = Self.slidingLayout()
    // Closed and at rest, the selection decides, and nothing has been shown.
    #expect(layout.inspectorShowsTask(selected: true))
    #expect(!layout.inspectorShowsTask(selected: false))
    #expect(!layout.inspectorShowsTask(selected: nil))

    layout.inspectorDidChange(isOpen: true)
    layout.inspectorSubjectDidChange(isTask: true)
    // Sliding in: the selection cleared, and an event selected instead.
    #expect(layout.inspectorShowsTask(selected: nil))
    #expect(!layout.inspectorShowsTask(selected: false))
    layout.workspaceSplitDidLayOut(
      Self.frame(workspace: Self.besideTask, inspector: 492, end: 492), showsTask: true)
    // The update that clears the selection of an inspector that stands open.
    #expect(layout.inspectorShowsTask(selected: nil))

    layout.inspectorDidChange(isOpen: false)
    // Sliding out, whatever is selected by then.
    #expect(layout.inspectorShowsTask(selected: nil))
    #expect(layout.inspectorShowsTask(selected: false))
    layout.workspaceSplitDidLayOut(Self.frame(workspace: Self.splitWidth), showsTask: true)
    #expect(!layout.inspectorShowsTask(selected: false))
    #expect(layout.inspectorShowsTask(selected: nil))
  }

  @Test(
    "The inspector's binding shows what the layout presents, and takes a false set through it for a dismissal only while the inspector stands open"
  )
  func theBindingTakesADismissalOnlyWhileTheInspectorStandsOpen() {
    let app = AppSelection()
    let layout = Self.slidingLayout()
    let binding = layout.inspectorPresentation(wanted: { app.wantsInspector }, dismiss: { app.dismiss() })
    #expect(!binding.wrappedValue)
    binding.wrappedValue = false
    #expect(app.dismissals == 0)

    // Sliding in, with the selection cleared on the way.
    app.wantsInspector = true
    #expect(binding.wrappedValue)
    layout.inspectorDidChange(isOpen: true)
    app.wantsInspector = false
    #expect(binding.wrappedValue)
    binding.wrappedValue = false
    #expect(app.dismissals == 0)
    layout.workspaceSplitDidLayOut(
      Self.frame(workspace: Self.besideTask, inspector: 492, end: 492), showsTask: true)
    #expect(!binding.wrappedValue)

    // Sliding out, with something selected again on the way: the false the
    // split view sets as the closing ends is no dismissal, before the frame
    // that ends the slide or after it.
    layout.inspectorDidChange(isOpen: false)
    app.wantsInspector = true
    #expect(!binding.wrappedValue)
    binding.wrappedValue = false
    layout.workspaceSplitDidLayOut(Self.frame(workspace: Self.splitWidth), showsTask: true)
    binding.wrappedValue = false
    #expect(app.dismissals == 0)
    #expect(binding.wrappedValue)

    // Standing open.
    layout.inspectorDidChange(isOpen: true)
    layout.workspaceSplitDidLayOut(
      Self.frame(workspace: Self.besideTask, inspector: 492, end: 492), showsTask: true)
    binding.wrappedValue = true
    #expect(app.dismissals == 0)
    binding.wrappedValue = false
    #expect(app.dismissals == 1)
    #expect(!binding.wrappedValue)
  }

  @Test("A view that makes the inspector's binding is updated each time the split view is asked again")
  func makingTheBindingReadsTheCountOfRepeatedRequests() async {
    let checks = LayoutWaits()
    let layout = Self.slidingLayout(checks: checks)
    // A split view that never shows the inspector.
    layout.readWorkspaceSplit = { (Self.frame(workspace: Self.splitWidth), true) }
    layout.inspectorDidChange(isOpen: true)
    let updates = Updates()
    withObservationTracking {
      _ = layout.inspectorPresentation(wanted: { true }, dismiss: {})
    } onChange: {
      updates.note()
    }
    #expect(updates.count == 0)
    #expect(await checks.started(1))
    #expect(await checks.endNext())
    #expect(layout.inspectorAskCount == 1)
    #expect(updates.count == 1)
  }

  @Test(
    "The inspector's column takes its subject's ideal width while it is shown, and keeps the width it stood open at while it slides out and while it is closed"
  )
  func theColumnKeepsTheWidthItStoodAt() {
    let unopened = Self.slidingLayout()
    #expect(unopened.inspectorColumnIdealWidth(presented: false, showsTask: true) == 492)
    #expect(unopened.inspectorColumnIdealWidth(presented: false, showsTask: false) == 320)

    let layout = Self.layoutWithOpenTaskInspector()
    // The person narrows the inspector to 380 points.
    layout.workspaceSplitDidLayOut(
      Self.frame(workspace: 878, inspector: 380, end: 380), showsTask: true)
    #expect(layout.inspectorColumnIdealWidth(presented: true, showsTask: true) == 492)
    #expect(layout.inspectorColumnIdealWidth(presented: false, showsTask: true) == 380)

    // The frames of the closing leave that width as it is.
    layout.inspectorDidChange(isOpen: false)
    layout.workspaceSplitDidLayOut(Self.frame(workspace: 1_000, inspector: 258), showsTask: true)
    layout.workspaceSplitDidLayOut(Self.frame(workspace: Self.splitWidth), showsTask: true)
    #expect(layout.inspectorColumnIdealWidth(presented: false, showsTask: true) == 380)
    #expect(layout.inspectorColumnIdealWidth(presented: true, showsTask: true) == 492)

    // An opening forgets it, and a frame of the opening does not stand in
    // for it.
    layout.inspectorDidChange(isOpen: true)
    layout.workspaceSplitDidLayOut(
      Self.frame(workspace: 938, inspector: 320, end: 492), showsTask: true)
    #expect(layout.inspectorColumnIdealWidth(presented: false, showsTask: true) == 492)
    layout.workspaceSplitDidLayOut(
      Self.frame(workspace: Self.besideTask, inspector: 492, end: 492), showsTask: true)
    #expect(layout.inspectorColumnIdealWidth(presented: false, showsTask: false) == 492)
  }

  @Test(
    "A workspace has its width beside the inspector from the update that opens it: the width the opening ends at, then its pane's own width"
  )
  func theWorkspacesWidthBesideTheInspector() {
    let layout = Self.slidingLayout()
    func beside(pane: CGFloat, task: Bool = true) -> CGFloat {
      layout.workspaceWidthBesideInspector(paneWidth: pane, showsTask: task)
    }
    // About to open and sliding in: the width the pane ends at.
    #expect(beside(pane: Self.splitWidth) == Self.besideTask)
    #expect(beside(pane: Self.splitWidth, task: false) == Self.besideOther)
    layout.inspectorDidChange(isOpen: true)
    #expect(beside(pane: Self.splitWidth) == Self.besideTask)
    layout.workspaceSplitDidLayOut(
      Self.frame(workspace: 1_100, inspector: 158, end: 483), showsTask: true)
    #expect(beside(pane: 1_100) == Self.splitWidth - 1 - 483)

    // Standing open: the pane's own width, as the person drags the
    // inspector's edge.
    layout.workspaceSplitDidLayOut(
      Self.frame(workspace: Self.splitWidth - 1 - 483, inspector: 483, end: 483), showsTask: true)
    #expect(beside(pane: 775) == 775)
    #expect(beside(pane: 900) == 900)
    // Before the pane is laid out: what the inspector leaves of the 1260
    // points right of the sidebar, at the width it stands at.
    #expect(beside(pane: 0) == 777)
  }

  @Test(
    "Where an opening's end cannot be told ahead, a workspace's width beside the inspector is what the inspector's ideal width leaves"
  )
  func theWorkspacesWidthBesideAnInspectorWhoseEndIsNotKnown() {
    // 1200 points hold the sidebar and the workspace and not the inspector
    // as well: the person widens the window, and a task's inspector opens at 320.
    let layout = Self.slidingLayout(windowWidth: 1_200, sidebarWidth: 232)
    #expect(widths(layout, open: true) == nil)
    // 968 points right of the sidebar, and 1088 once the window has grown.
    #expect(layout.workspaceWidthBesideInspector(paneWidth: 967, showsTask: true) == 648)
    layout.inspectorDidChange(isOpen: true)
    layout.windowWidth = 1_320
    #expect(layout.workspaceWidthBesideInspector(paneWidth: 900, showsTask: true) == 768)
    // A frame of the slide shows the view the inspector's column holds at
    // 340 points, the width it ends at.
    layout.workspaceSplitDidLayOut(
      Self.frame(split: 1_087, workspace: 900, inspector: 186, end: 340), showsTask: true)
    #expect(layout.workspaceWidthBesideInspector(paneWidth: 900, showsTask: true) == 748)
  }

  @Test("A closing's widths tell the width the pane stood at beside the inspector")
  func aClosingTellsTheWidthThePaneStoodAt() {
    let layout = Self.layoutWithOpenTaskInspector()
    // The person narrows the inspector from 492 points to 380.
    layout.workspaceSplitDidLayOut(
      Self.frame(workspace: 878, inspector: 380, end: 380), showsTask: true)
    let closing = Widths(
      withoutInspector: Self.splitWidth, settled: Self.splitWidth, besideInspector: 878)
    #expect(widths(layout, open: false) == closing)
    layout.inspectorDidChange(isOpen: false)
    layout.workspaceSplitDidLayOut(Self.frame(workspace: 1_000, inspector: 258), showsTask: true)
    #expect(widths(layout, open: false) == closing)
  }

  @Test(
    "Where the inspector takes the sidebar's place, an opening ends on the frame that shows it at its whole width, and a closing once the sidebar is back"
  )
  func slidesEndWhereTheInspectorTakesTheSidebarsPlace() {
    let layout = Self.slidingLayout(screenWidth: Self.narrow, windowWidth: 1_147)
    layout.inspectorDidChange(isOpen: true)
    #expect(!layout.isSidebarVisible)
    #expect(!layout.sidebarVisibilityDidChange(inspectorOpen: true))
    // The pane at its full width with the inspector beside it, in a split
    // view wider than the window.
    layout.workspaceSplitDidLayOut(
      Self.frame(split: 1_287, workspace: 966, inspector: 320, end: 320), showsTask: true)
    #expect(layout.presentsInspector(wanted: false))
    layout.workspaceSplitDidLayOut(
      Self.frame(split: 1_100, workspace: 900, inspector: 199, end: 320), showsTask: true)
    #expect(layout.presentsInspector(wanted: false))
    layout.workspaceSplitDidLayOut(
      Self.frame(split: 1_147, workspace: 826, inspector: 320, end: 320), showsTask: true)
    #expect(!layout.presentsInspector(wanted: false))
    #expect(layout.inspectorStandsOpen)

    layout.inspectorDidChange(isOpen: false)
    #expect(layout.isSidebarVisible)
    #expect(!layout.sidebarVisibilityDidChange(inspectorOpen: false))
    // The column is closed while the sidebar is still on its way in.
    layout.workspaceSplitDidLayOut(Self.frame(split: 1_050, workspace: 1_050), showsTask: true)
    #expect(!layout.presentsInspector(wanted: true))
    layout.workspaceSplitDidLayOut(Self.frame(split: 966, workspace: 966), showsTask: true)
    #expect(layout.presentsInspector(wanted: true))
  }

  @Test(
    "An opening that gives a workspace no widths ends at the width its view shows, not at the width it was expected to open at"
  )
  func anOpeningWithoutWidthsEndsAtItsViewsWidth() {
    // 1200 points hold the sidebar and the workspace, and not the inspector
    // as well. In the 1320 points the person chooses, a task inspector's
    // ideal width is 372 points, and the split view gives it 320.
    let layout = Self.slidingLayout(windowWidth: 1_200)
    layout.inspectorDidChange(isOpen: true)
    layout.windowWidth = 1_320
    layout.workspaceSplitDidLayOut(
      Self.frame(split: 1_139, workspace: 952, inspector: 186, end: 320), showsTask: true)
    #expect(layout.presentsInspector(wanted: false))
    layout.workspaceSplitDidLayOut(
      Self.frame(split: 1_139, workspace: 818, inspector: 320, end: 320), showsTask: true)
    #expect(!layout.presentsInspector(wanted: false))
    #expect(
      widths(layout, open: false)
        == Widths(withoutInspector: 1_139, settled: 1_139, besideInspector: 818))
  }

  @Test(
    "In an opening that gives a workspace no widths, a view as wide as its column does not end the opening before the column is as wide as it was expected to open"
  )
  func aViewSizedWithItsColumnEndsNoOpeningEarly() {
    let layout = Self.slidingLayout(screenWidth: Self.narrow, windowWidth: 1_147)
    layout.inspectorDidChange(isOpen: true)
    #expect(!layout.sidebarVisibilityDidChange(inspectorOpen: true))
    layout.workspaceSplitDidLayOut(
      Self.frame(split: 1_147, workspace: 836, inspector: 310, end: 310), showsTask: true)
    #expect(layout.presentsInspector(wanted: false))
    layout.workspaceSplitDidLayOut(
      Self.frame(split: 1_147, workspace: 826, inspector: 320, end: 320), showsTask: true)
    #expect(!layout.presentsInspector(wanted: false))
  }

  @Test(
    "While the inspector slides the layout reads the split view at each interval, and the slide ends on what it reads where no frame was reported"
  )
  func aSlideEndsOnWhatTheLayoutReads() async {
    let checks = LayoutWaits()
    let split = SplitNow(Self.frame(workspace: 900, inspector: 358, end: 492))
    let layout = Self.slidingLayout(checks: checks)
    layout.readWorkspaceSplit = { split.read }
    layout.inspectorDidChange(isOpen: true)
    #expect(await checks.started(1))
    #expect(await checks.endNext())
    #expect(layout.presentsInspector(wanted: false))
    #expect(widths(layout, open: true) == Self.opening)

    // An event takes the task's place, and the column ends at the width of
    // the view it holds by then.
    split.layout = Self.frame(workspace: 878, inspector: 380, end: 380)
    #expect(await checks.started(1))
    #expect(await checks.endNext())
    #expect(!layout.presentsInspector(wanted: false))
    #expect(layout.inspectorAskCount == 0)
    #expect(await checks.started(0))
  }

  @Test("A split view that has not begun to hide the inspector is asked again at each interval, until it has")
  func aSplitViewThatDoesNotFollowIsAskedAgain() async {
    let checks = LayoutWaits()
    let split = SplitNow(Self.frame(workspace: Self.besideTask, inspector: 492, end: 492))
    let layout = Self.layoutWithOpenTaskInspector(checks: checks)
    layout.readWorkspaceSplit = { split.read }
    layout.inspectorDidChange(isOpen: false)
    #expect(await checks.started(2))
    // The check the opening left behind reads nothing and asks nothing.
    #expect(await checks.endNext())
    #expect(layout.inspectorAskCount == 0)

    // The split view still counts the inspector as shown, as wide as it was.
    #expect(await checks.endNext())
    #expect(layout.inspectorAskCount == 1)
    #expect(await checks.started(1))
    #expect(await checks.endNext())
    #expect(layout.inspectorAskCount == 2)

    // The column is narrower than it was, so the split view is closing it,
    // though it still counts the inspector as shown.
    split.layout = Self.frame(workspace: 800, inspector: 458, end: 492)
    #expect(await checks.started(1))
    #expect(await checks.endNext())
    #expect(layout.inspectorAskCount == 2)

    // It counts the inspector as hidden, with the column still on its way out.
    split.layout = Self.frame(workspace: 1_000, inspector: 258)
    #expect(await checks.started(1))
    #expect(await checks.endNext())
    #expect(layout.inspectorAskCount == 2)
    #expect(!layout.presentsInspector(wanted: true))

    // The column closed ends the slide, and the reading with it.
    split.layout = Self.frame(workspace: Self.splitWidth)
    #expect(await checks.started(1))
    #expect(await checks.endNext())
    #expect(layout.presentsInspector(wanted: true))
    #expect(layout.inspectorAskCount == 2)
    #expect(await checks.started(0))
  }

  @Test(
    "Where the width a closing began at was not read, a narrower column shows nothing, and the split view counting the inspector as hidden tells that it follows"
  )
  func aClosingWhoseFirstWidthWasNotReadGoesByTheSplitViewsCount() async {
    let checks = LayoutWaits()
    let layout = Self.layoutWithOpenTaskInspector(checks: checks)
    layout.inspectorDidChange(isOpen: false)
    // Read only from now on.
    let split = SplitNow(Self.frame(workspace: 800, inspector: 458, end: 492))
    layout.readWorkspaceSplit = { split.read }
    #expect(await checks.started(2))
    #expect(await checks.endNext())
    #expect(await checks.endNext())
    #expect(layout.inspectorAskCount == 1)

    split.layout = Self.frame(workspace: 1_000, inspector: 258)
    #expect(await checks.started(1))
    #expect(await checks.endNext())
    #expect(layout.inspectorAskCount == 1)
  }

  @Test("A split view that has not begun to show the inspector is asked again, and one that shows its column is not")
  func aSplitViewThatDoesNotShowTheInspectorIsAskedAgain() async {
    let checks = LayoutWaits()
    let split = SplitNow(Self.frame(workspace: Self.splitWidth))
    let layout = Self.slidingLayout(checks: checks)
    layout.readWorkspaceSplit = { split.read }
    layout.inspectorDidChange(isOpen: true)
    #expect(await checks.started(1))
    #expect(await checks.endNext())
    #expect(layout.inspectorAskCount == 1)

    // The column is there, as narrow as a slide in begins.
    split.layout = Self.frame(workspace: Self.splitWidth - 1, inspector: 0, end: 492)
    #expect(await checks.started(1))
    #expect(await checks.endNext())
    #expect(layout.inspectorAskCount == 1)
    #expect(await checks.started(1))
  }

  @Test("Nothing is read or asked without a split view to read, nor once the slide is over")
  func nothingIsAskedWithoutASplitViewOrAfterTheSlide() async {
    let checks = LayoutWaits()
    let unread = Self.slidingLayout(checks: checks)
    unread.inspectorDidChange(isOpen: true)
    #expect(await checks.started(1))
    #expect(await checks.endNext())
    #expect(unread.inspectorAskCount == 0)
    #expect(await checks.started(0))

    // A slide a frame has ended, read by a split view that would not follow.
    let over = Self.slidingLayout(checks: checks)
    over.readWorkspaceSplit = { (Self.frame(workspace: Self.splitWidth), true) }
    over.inspectorDidChange(isOpen: true)
    over.workspaceSplitDidLayOut(
      Self.frame(workspace: Self.besideTask, inspector: 492, end: 492), showsTask: true)
    #expect(await checks.started(1))
    #expect(await checks.endNext())
    #expect(over.inspectorAskCount == 0)
    #expect(await checks.started(0))
  }

  @Test(
    "An inspector that stands open as the window appears is at rest, whatever is laid out, and slides out from there")
  func anInspectorOpenAsTheWindowAppearsIsAtRest() {
    let layout = Self.slidingLayout()
    layout.windowDidAppear(inspectorOpen: true)
    #expect(widths(layout, open: true) == nil)
    layout.workspaceSplitDidLayOut(
      Self.frame(workspace: Self.besideTask, inspector: 492, end: 492), showsTask: true)
    #expect(widths(layout, open: true) == nil)
    // A frame that shows no inspector column does not make the layout take
    // the inspector for one about to open.
    layout.workspaceSplitDidLayOut(Self.frame(workspace: Self.splitWidth), showsTask: true)
    #expect(widths(layout, open: true) == nil)

    #expect(widths(layout, open: false) == Self.closing)
    layout.inspectorDidChange(isOpen: false)
    #expect(widths(layout, open: false) == Self.closing)
  }

  @Test(
    "Before the split view is laid out, and where the inspector takes the sidebar's place, the workspace follows its pane"
  )
  func noWidthsWhereTheEndsCannotBeTold() {
    let unlaid = MainWindowLayout()
    #expect(widths(unlaid, open: true) == nil)
    unlaid.inspectorDidChange(isOpen: true)
    #expect(widths(unlaid, open: true) == nil)

    let narrow = Self.slidingLayout(screenWidth: Self.narrow, windowWidth: 1_147)
    #expect(widths(narrow, open: true) == nil)
    narrow.inspectorDidChange(isOpen: true)
    #expect(widths(narrow, open: true) == nil)
    #expect(widths(narrow, open: false) == nil)
    narrow.inspectorDidChange(isOpen: false)
    #expect(widths(narrow, open: false) == nil)
  }
}

/// Stands in for the app's selection: whether it asks for the inspector, and
/// how often the inspector's binding has dismissed it.
@MainActor
private final class AppSelection {
  var wantsInspector = false
  private(set) var dismissals = 0

  func dismiss() {
    dismissals += 1
    wantsInspector = false
  }
}

/// Counts the changes observation reports, from whichever thread reports
/// them.
private final class Updates: Sendable {
  private let changes = Mutex(0)

  var count: Int { changes.withLock { $0 } }

  func note() { changes.withLock { $0 += 1 } }
}

/// How a test's split view is laid out at the moment the layout reads it,
/// beside an inspector that shows a task.
@MainActor
private final class SplitNow {
  var layout: MainWindowLayout.WorkspaceSplitLayout

  init(_ layout: MainWindowLayout.WorkspaceSplitLayout) {
    self.layout = layout
  }

  var read: (layout: MainWindowLayout.WorkspaceSplitLayout, showsTask: Bool)? { (layout, true) }
}
