import Foundation
import SwiftUI
import Testing

@testable import LorvexApple

/// The main window's columns: the window's floor is the sum of the visible
/// columns, and a screen too narrow for all three gives the sidebar's place to
/// the inspector.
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
    #expect(layout.minimumContentWidth(inspectorOpen: true) == 1088)

    layout.inspectorDidChange(isOpen: false)
    #expect(layout.columnVisibility == .all)
    #expect(layout.minimumContentWidth(inspectorOpen: false) == 1000)
  }

  @Test("On a wide screen the sidebar stays beside the inspector")
  func wideScreenKeepsTheSidebar() {
    let layout = Self.layout(screenWidth: Self.wide)
    layout.inspectorDidChange(isOpen: true)
    #expect(layout.columnVisibility == .all)
    #expect(layout.minimumContentWidth(inspectorOpen: true) == 1320)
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
    #expect(layout.minimumContentWidth(inspectorOpen: true) == 1_320)
  }

  @Test("The floor never exceeds the screen, even without the sidebar")
  func floorStaysWithinTheScreen() {
    let layout = Self.layout(screenWidth: 1024)
    layout.inspectorDidChange(isOpen: true)
    #expect(layout.columnVisibility == .detailOnly)
    #expect(layout.minimumContentWidth(inspectorOpen: true) == 1024)
  }

  @Test("A sidebar the person hid stays hidden after the inspector closes")
  func personHiddenSidebarStaysHidden() {
    let layout = Self.layout(screenWidth: Self.narrow)
    layout.columnVisibility = .detailOnly
    #expect(!layout.sidebarVisibilityDidChange(inspectorOpen: false))

    layout.inspectorDidChange(isOpen: true)
    layout.inspectorDidChange(isOpen: false)
    #expect(layout.columnVisibility == .detailOnly)
    #expect(layout.minimumContentWidth(inspectorOpen: false) == 768)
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
    #expect(layout.minimumContentWidth(inspectorOpen: true) == 1320)

    layout.screenDidChange(width: Self.narrow, inspectorOpen: true)
    #expect(layout.columnVisibility == .detailOnly)
    #expect(layout.minimumContentWidth(inspectorOpen: true) == 1088)
  }

  @Test("Before the window is on a screen, all columns count as fitting and the floor is uncapped")
  func unknownScreenFitsEverything() {
    let layout = Self.layout(screenWidth: nil)
    #expect(layout.fitsAllColumns)
    layout.inspectorDidChange(isOpen: true)
    #expect(layout.columnVisibility == .all)
    #expect(layout.minimumContentWidth(inspectorOpen: true) == 1320)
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

  private static let opening = Widths(withoutInspector: splitWidth, settled: besideTask)
  private static let closing = Widths(withoutInspector: splitWidth, settled: splitWidth)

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
  /// closed. Without `waits`, the wait for a slide to end never ends by
  /// itself.
  private static func slidingLayout(
    screenWidth: CGFloat = 1_728, windowWidth: CGFloat = 1_440, sidebarWidth: CGFloat = 180,
    waits: Waits? = nil
  ) -> MainWindowLayout {
    let layout = MainWindowLayout(wait: { _ in
      if let waits {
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
  private static func layoutWithOpenTaskInspector(waits: Waits? = nil) -> MainWindowLayout {
    let layout = slidingLayout(waits: waits)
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
        == Widths(withoutInspector: Self.splitWidth, settled: Self.besideOther))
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
    #expect(widths(layout, open: true) == Widths(withoutInspector: Self.splitWidth, settled: beside))
    // The pane stops short of the width the ideal would have left it, and
    // the opening is over there.
    layout.workspaceSplitDidLayOut(
      Self.frame(workspace: beside, inspector: 430, end: 430), showsTask: true)
    #expect(widths(layout, open: true) == nil)
  }

  @Test("An inspector view sized with its column tells no width: that opening keeps the widths it began with, and later ones follow the pane")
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

  @Test("Where the inspector takes the sidebar's place its view is not read, and a wider screen later has widths")
  func theInspectorsViewIsNotReadWhereItTakesTheSidebarsPlace() {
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

  @Test("A closing gives the pane's full width from the update that closes the inspector, until the pane fills the split view")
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
    layout.workspaceSplitDidLayOut(Self.frame(workspace: Self.splitWidth), showsTask: false)
    #expect(widths(layout, open: false) == nil)
  }

  @Test("An inspector opened again while it closes slides back in, and one closed while it opens slides back out")
  func turningBackDuringASlide() {
    let layout = Self.layoutWithOpenTaskInspector()
    layout.inspectorDidChange(isOpen: false)
    layout.workspaceSplitDidLayOut(Self.frame(workspace: 1_100, inspector: 158), showsTask: false)
    #expect(widths(layout, open: true) == Self.opening)
    layout.inspectorDidChange(isOpen: true)
    #expect(widths(layout, open: true) == Self.opening)
    layout.workspaceSplitDidLayOut(
      Self.frame(workspace: 900, inspector: 358, end: 492), showsTask: true)
    #expect(widths(layout, open: true) == Self.opening)

    #expect(widths(layout, open: false) == Self.closing)
    layout.inspectorDidChange(isOpen: false)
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
    let beside = Widths(withoutInspector: Self.splitWidth, settled: Self.splitWidth - 1 - 483)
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

  @Test("While the window grows to fit the inspector the workspace follows its pane, and the next slide starts from the window's new width")
  func aWindowGrowingForTheInspectorIsFollowed() {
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

    #expect(widths(layout, open: false) == Widths(withoutInspector: 1_087, settled: 1_087))
  }

  @Test("The sidebar showing or hiding during a slide ends it, and the next slide has widths again")
  func aSidebarShowingOrHidingEndsTheSlide() {
    let layout = Self.slidingLayout()
    layout.inspectorDidChange(isOpen: true)
    #expect(widths(layout, open: true) == Self.opening)
    layout.columnVisibility = .detailOnly
    #expect(!layout.sidebarVisibilityDidChange(inspectorOpen: true))
    #expect(widths(layout, open: true) == nil)
    // Later frames of the opening start nothing.
    layout.workspaceSplitDidLayOut(
      Self.frame(split: 1_440, workspace: 947, inspector: 492, end: 492), showsTask: true)
    #expect(widths(layout, open: true) == nil)

    layout.inspectorDidChange(isOpen: false)
    #expect(widths(layout, open: false) == Widths(withoutInspector: 1_440, settled: 1_440))
    layout.columnVisibility = .all
    #expect(!layout.sidebarVisibilityDidChange(inspectorOpen: false))
    #expect(widths(layout, open: false) == nil)

    layout.workspaceSplitDidLayOut(Self.frame(workspace: Self.splitWidth), showsTask: false)
    #expect(widths(layout, open: true) == Self.opening)
  }

  @Test("A slide no frame ends is over after the allowance")
  func slidesEndAfterTheAllowance() async {
    let waits = Waits()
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
    let waits = Waits()
    let layout = Self.layoutWithOpenTaskInspector(waits: waits)
    layout.inspectorDidChange(isOpen: false)
    #expect(await waits.started(2))
    // The opening's allowance runs out while the inspector is closing.
    #expect(await waits.endNext())
    #expect(widths(layout, open: false) == Self.closing)
    #expect(await waits.endNext())
    #expect(widths(layout, open: false) == nil)
  }

  @Test("An inspector that stands open as the window appears is at rest, whatever is laid out, and slides out from there")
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

  @Test("Before the split view is laid out, and where the inspector takes the sidebar's place, the workspace follows its pane")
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

/// Stands in for the wait that ends a slide no frame has ended: each wait
/// goes on until the test ends it.
@MainActor
private final class Waits {
  private var waiters: [CheckedContinuation<Void, Never>] = []
  private var ended = 0
  private var returned = 0

  /// Suspends until the test ends this wait.
  func wait() async {
    await withCheckedContinuation { waiters.append($0) }
    returned += 1
  }

  /// Whether `count` waits are going, polled for up to two seconds.
  func started(_ count: Int) async -> Bool {
    for _ in 0..<100 {
      if waiters.count == count { return true }
      try? await Task.sleep(for: .milliseconds(20))
    }
    return false
  }

  /// Ends the earliest wait still going, and returns once the code that
  /// waited has run on from it; false if it has not within two seconds.
  func endNext() async -> Bool {
    guard !waiters.isEmpty else { return false }
    waiters.removeFirst().resume()
    ended += 1
    for _ in 0..<400 {
      // The wait returns and its caller runs on in one turn of the main
      // actor, so a turn that sees the wait returned comes after both.
      if returned == ended { return true }
      try? await Task.sleep(for: .milliseconds(5))
    }
    return false
  }
}
