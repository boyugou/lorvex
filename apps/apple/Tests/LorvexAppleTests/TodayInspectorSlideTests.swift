import AppKit
import Foundation
import LorvexCore
import SwiftUI
import Testing

@testable import LorvexApple

/// Today's page is laid out once for the inspector's whole slide: while the
/// inspector slides, the page's column keeps one width as the pane it stands
/// in narrows and widens, and at rest the page has its pane's width.
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct TodayInspectorSlideTests {
  /// The width right of the sidebar in a main window 1440 points wide, the
  /// width of the split view in it (the page's pane without the inspector),
  /// the day rail's width (what the column at its full width leaves of the
  /// area), and the pane's width beside a task inspector at the 440 points
  /// that is its ideal width there, a one point divider between them.
  private static let area: CGFloat = 1_208
  private static let split: CGFloat = area - 1
  private static let rail: CGFloat = area - TodayPageMetrics.columnFullWidth
  private static let beside: CGFloat = split - 1 - 440

  /// Today in a pane of its own, off screen, with the window layout a main
  /// window `windowWidth` points wide (1440 by default) would give it, its
  /// split view `split` points wide (1207 by default). The page has its first
  /// layout here. The test reports the split view's frames to the layout, as
  /// the window's split view does.
  private func makePage(
    windowWidth: CGFloat = 1_440, split: CGFloat = TodayInspectorSlideTests.split
  ) async throws -> (
    store: AppStore, layout: MainWindowLayout, host: NSHostingView<AnyView>, panel: NSPanel,
    cleanUp: () -> Void
  ) {
    let suite = "LorvexAppleTests-\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suite))
    let store = AppStore(core: try await makeSeededInMemoryCore(), defaults: defaults)
    await store.refresh()
    // A slide ends when the test reports the frame that ends it.
    let layout = MainWindowLayout(wait: { _ in try? await Task.sleep(for: .seconds(3_600)) })
    layout.screenDidChange(width: 1_728, inspectorOpen: false)
    layout.windowWidth = windowWidth
    layout.sidebarWidth = 232
    layout.workspaceSplitDidLayOut(
      MainWindowLayout.WorkspaceSplitLayout(
        width: split, dividerThickness: 1, workspaceWidth: split, inspectorWidth: nil,
        inspectorEndWidth: nil),
      showsTask: false)
    let host = NSHostingView(rootView: AnyView(TodayView(store: store).environment(layout)))
    let panel = NSPanel(
      contentRect: NSRect(x: 0, y: 0, width: split, height: 800),
      styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    panel.contentView = host
    return (store, layout, host, panel, { defaults.removePersistentDomain(forName: suite) })
  }

  /// One frame of the window's split view: the pane, a one point divider, the
  /// inspector as far as it has slid in, and the width it slides in to.
  private static func frame(workspace: CGFloat, inspector: CGFloat? = nil, end: CGFloat? = nil)
    -> MainWindowLayout.WorkspaceSplitLayout
  {
    MainWindowLayout.WorkspaceSplitLayout(
      width: split, dividerThickness: 1, workspaceWidth: workspace, inspectorWidth: inspector,
      inspectorEndWidth: end)
  }

  /// The split view of a main window 1760 points wide: 1528 points right of
  /// the sidebar hold the rail beside the full column and a habit's or an
  /// event's inspector at its 320 points, and not beside a task's, which
  /// opens 500 points wide there.
  private static let wideSplit: CGFloat = 1_527

  /// One frame of that window's split view.
  private static func wideFrame(workspace: CGFloat, inspector: CGFloat? = nil, end: CGFloat? = nil)
    -> MainWindowLayout.WorkspaceSplitLayout
  {
    MainWindowLayout.WorkspaceSplitLayout(
      width: wideSplit, dividerThickness: 1, workspaceWidth: workspace, inspectorWidth: inspector,
      inspectorEndWidth: end)
  }

  /// Makes the page's window 1760 points wide, on a screen that holds it.
  private static func widenWindow(_ layout: MainWindowLayout, _ panel: NSPanel, _ host: NSView) {
    layout.screenDidChange(width: 1_920, inspectorOpen: false)
    layout.windowWidth = 1_760
    layout.workspaceSplitDidLayOut(wideFrame(workspace: wideSplit), showsTask: false)
    setPaneWidth(wideSplit, panel, host)
  }

  /// The width of the page's column: of the scroll view that starts at the
  /// page's leading edge. The rail's scroll view starts further in.
  private static func columnWidth(in host: NSView) -> CGFloat? {
    scrollViewFrames(in: host).filter { $0.minX < 1 && $0.width > 100 }.map(\.width).max()
  }

  /// The leading edge of the rail's scroll view, or nil without a rail.
  private static func railLeading(in host: NSView) -> CGFloat? {
    scrollViewFrames(in: host).filter { $0.minX >= 1 }.map(\.minX).min()
  }

  /// The width of the rail's scroll view, or nil without a rail.
  private static func railWidth(in host: NSView) -> CGFloat? {
    scrollViewFrames(in: host).filter { $0.minX >= 1 }.min { $0.minX < $1.minX }?.width
  }

  /// The frame of the quick-add field at the foot of the column: the text
  /// field that stands lowest on the page.
  private static func quickAddFrame(in host: NSView) -> CGRect? {
    var found: [NSTextField] = []
    func collect(_ view: NSView) {
      if let field = view as? NSTextField { found.append(field) }
      view.subviews.forEach(collect)
    }
    collect(host)
    return found.map { $0.convert($0.bounds, to: host) }.max { $0.minY < $1.minY }
  }

  /// The frames of the page's scroll views, in the page's coordinates.
  private static func scrollViewFrames(in host: NSView) -> [CGRect] {
    var found: [NSScrollView] = []
    func collect(_ view: NSView) {
      if let scroll = view as? NSScrollView { found.append(scroll) }
      view.subviews.forEach(collect)
    }
    collect(host)
    return found.map { $0.convert($0.bounds, to: host) }
  }

  /// Gives the pane a width and lays the page out in it.
  private static func setPaneWidth(_ width: CGFloat, _ panel: NSPanel, _ host: NSView) {
    panel.setContentSize(NSSize(width: width, height: 800))
    host.layoutSubtreeIfNeeded()
  }

  /// The widths the column has, one after another, as the page is laid out
  /// again and again until the column is `width` wide, for up to three
  /// seconds. A column that moves to a width at once has it the first time
  /// the page is laid out; one that is animated there shows widths between.
  private static func columnWidths(in host: NSView, until width: CGFloat) async throws -> [CGFloat] {
    var seen: [CGFloat] = []
    for _ in 0..<300 {
      host.layoutSubtreeIfNeeded()
      if let now = columnWidth(in: host), seen.last != now { seen.append(now) }
      if seen.last == width { break }
      try await Task.sleep(for: .milliseconds(10))
    }
    return seen
  }

  /// Whether this Mac animates: with Reduce Motion on, every change is at
  /// its end the first time the page is laid out.
  private static var animates: Bool { !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

  /// Polls for up to three seconds, laying the page out before each look.
  private static func settles(_ host: NSView, _ condition: () -> Bool) async throws -> Bool {
    for _ in 0..<150 {
      host.layoutSubtreeIfNeeded()
      if condition() { return true }
      try await Task.sleep(for: .milliseconds(20))
    }
    return false
  }

  @Test("With no inspector on screen the column has what the rail leaves of its pane")
  func columnFollowsItsPaneWithoutAnInspector() async throws {
    let (_, _, host, panel, cleanUp) = try await makePage()
    defer {
      panel.contentView = nil
      cleanUp()
    }
    #expect(try await Self.settles(host) { Self.columnWidth(in: host) == Self.split - Self.rail })
    Self.setPaneWidth(1_300, panel, host)
    #expect(try await Self.settles(host) { Self.columnWidth(in: host) == 1_300 - Self.rail })
  }

  @Test("The column has its width beside the inspector from the opening's first frame to its last")
  func columnKeepsOneWidthWhileTheInspectorOpens() async throws {
    let (store, layout, host, panel, cleanUp) = try await makePage()
    defer {
      panel.contentView = nil
      cleanUp()
    }
    #expect(try await Self.settles(host) { Self.columnWidth(in: host) == Self.split - Self.rail })
    let task = try #require(store.today.tasks.first { $0.status.isActionable })

    store.selectOnlyTodayTask(task.id)
    layout.inspectorDidChange(isOpen: true)
    // The pane is still its full width when the page is next laid out, and
    // the column has its width beside the inspector at once.
    let opening = try await Self.columnWidths(in: host, until: Self.beside)
    #expect(opening == [Self.beside])
    for (pane, inspector) in [(1_150, 56), (1_000, 206), (900, 306), (800, 406)]
      as [(CGFloat, CGFloat)]
    {
      layout.workspaceSplitDidLayOut(
        Self.frame(workspace: pane, inspector: inspector, end: 440), showsTask: true)
      Self.setPaneWidth(pane, panel, host)
      #expect(host.frame.width == pane)
      #expect(Self.columnWidth(in: host) == Self.beside, "pane at \(pane)")
      // The rail fades where it stood beside the column.
      #expect(Self.railLeading(in: host) == Self.split - Self.rail, "pane at \(pane)")
    }
    // Once the inspector stands open, the column follows its pane again, as
    // the person drags the inspector's edge.
    layout.workspaceSplitDidLayOut(
      Self.frame(workspace: Self.beside, inspector: 440, end: 440), showsTask: true)
    Self.setPaneWidth(Self.beside, panel, host)
    #expect(try await Self.settles(host) { Self.columnWidth(in: host) == Self.beside })
    Self.setPaneWidth(700, panel, host)
    #expect(try await Self.settles(host) { Self.columnWidth(in: host) == 700 })
  }

  @Test("The column takes the width the split view gives the inspector, where that is not its ideal width")
  func columnTakesTheInspectorsWidthFromTheSplitView() async throws {
    let (store, layout, host, panel, cleanUp) = try await makePage()
    defer {
      panel.contentView = nil
      cleanUp()
    }
    let task = try #require(store.today.tasks.first { $0.status.isActionable })
    store.selectOnlyTodayTask(task.id)
    layout.inspectorDidChange(isOpen: true)
    #expect(try await Self.settles(host) { Self.columnWidth(in: host) == Self.beside })
    // The slide's first frame: the inspector has not moved yet, and the split
    // view says it opens 380 points wide.
    layout.workspaceSplitDidLayOut(
      Self.frame(workspace: Self.split - 1, inspector: 0, end: 380), showsTask: true)
    #expect(try await Self.settles(host) { Self.columnWidth(in: host) == Self.split - 1 - 380 })
  }

  @Test("A rail the inspector has taken the place of stands off the page, and the column has the clicks")
  func hiddenRailStandsOffThePage() async throws {
    let (store, layout, host, panel, cleanUp) = try await makePage()
    defer {
      panel.contentView = nil
      cleanUp()
    }
    let task = try #require(store.today.tasks.first { $0.status.isActionable })
    store.selectOnlyTodayTask(task.id)
    layout.inspectorDidChange(isOpen: true)
    // An inspector narrower than the rail: the pane reaches past the place
    // the rail has without the inspector.
    let pane: CGFloat = Self.split - 1 - 320
    let railPlace = Self.split - Self.rail
    #expect(railPlace < pane - 40)
    layout.workspaceSplitDidLayOut(
      Self.frame(workspace: Self.split - 1, inspector: 0, end: 320), showsTask: true)
    layout.workspaceSplitDidLayOut(
      Self.frame(workspace: pane, inspector: 320, end: 320), showsTask: true)
    Self.setPaneWidth(pane, panel, host)
    #expect(try await Self.settles(host) { Self.columnWidth(in: host) == pane })
    #expect(try await Self.settles(host) { (Self.railLeading(in: host) ?? 0) >= pane })

    let point = NSPoint(x: railPlace + 40, y: 300)
    let hit = try #require(host.hitTest(host.convert(point, to: host.superview)))
    var scroll: NSView? = hit
    while let view = scroll, !(view is NSScrollView) { scroll = view.superview }
    let frame = try #require(scroll.map { $0.convert($0.bounds, to: host) })
    #expect(frame.minX < 1, "The click lands in the column's scroll view")
  }

  @Test("Under a rail that fades beside a narrower inspector, the column's quick add stays where it stood")
  func quickAddStaysUnderAFadingRail() async throws {
    let (store, layout, host, panel, cleanUp) = try await makePage()
    defer {
      panel.contentView = nil
      cleanUp()
    }
    let railPlace = Self.split - Self.rail
    #expect(try await Self.settles(host) { Self.columnWidth(in: host) == railPlace })
    let atRest = try #require(Self.quickAddFrame(in: host))
    #expect(atRest.maxX < railPlace)

    // A habit's inspector is 320 points wide, narrower than the rail, so the
    // column widens under the rail's leading strip while the rail fades.
    store.selectedHabitID = "a-habit"
    layout.inspectorDidChange(isOpen: true)
    let beside: CGFloat = Self.split - 1 - 320
    #expect(railPlace < beside - 40)
    #expect(try await Self.settles(host) { Self.columnWidth(in: host) == beside })
    #expect(Self.railLeading(in: host) == railPlace)
    // The column at rest is a divider's point short of its full width, so
    // the field may gain that point and no more.
    let widened = try #require(Self.quickAddFrame(in: host))
    #expect(widened.minX == atRest.minX)
    #expect(widened.maxX <= atRest.maxX + 1)
    #expect(widened.maxX < railPlace)
  }

  @Test("A task's inspector takes the rail's place in a window that holds the rail beside a narrower inspector")
  func aTaskInspectorTakesTheRailsPlaceWhereANarrowerOneLeavesIt() async throws {
    let (store, layout, host, panel, cleanUp) = try await makePage()
    defer {
      panel.contentView = nil
      cleanUp()
    }
    Self.widenWindow(layout, panel, host)
    let railPlace = Self.wideSplit - TodayPageMetrics.railMaxWidth
    #expect(try await Self.settles(host) { Self.columnWidth(in: host) == railPlace })

    // Beside the task's inspector the pane is narrower than the full column
    // and the narrowest rail: the column has that width at once and for the
    // whole slide, and the rail fades where it stood.
    let task = try #require(store.today.tasks.first { $0.status.isActionable })
    store.selectOnlyTodayTask(task.id)
    layout.inspectorDidChange(isOpen: true)
    let beside: CGFloat = Self.wideSplit - 1 - 500
    #expect(beside < TodayPageMetrics.columnFullWidth + TodayPageMetrics.railMinWidth)
    #expect(try await Self.columnWidths(in: host, until: beside) == [beside])
    for (pane, inspector) in [(1_400, 126), (1_200, 326), (1_100, 426)] as [(CGFloat, CGFloat)] {
      layout.workspaceSplitDidLayOut(
        Self.wideFrame(workspace: pane, inspector: inspector, end: 500), showsTask: true)
      Self.setPaneWidth(pane, panel, host)
      #expect(Self.columnWidth(in: host) == beside, "pane at \(pane)")
      #expect(Self.railLeading(in: host) == railPlace, "pane at \(pane)")
    }
    layout.workspaceSplitDidLayOut(
      Self.wideFrame(workspace: beside, inspector: 500, end: 500), showsTask: true)
    Self.setPaneWidth(beside, panel, host)
    #expect(
      try await Self.settles(host) {
        Self.columnWidth(in: host) == beside && (Self.railLeading(in: host) ?? 0) >= beside
      })

    // The person narrows the inspector to 320 points: the pane now holds the
    // rail beside the full column, and the rail returns.
    let full = TodayPageMetrics.columnFullWidth
    layout.workspaceSplitDidLayOut(
      Self.wideFrame(workspace: 1_206, inspector: 320, end: 320), showsTask: true)
    Self.setPaneWidth(1_206, panel, host)
    #expect(
      try await Self.settles(host) {
        Self.columnWidth(in: host) == full && Self.railLeading(in: host) == full
      })

    // The person widens it again, until the pane is one point too narrow
    // for the full column and the rail: the rail leaves, and the column has
    // the whole pane. (AppKit's frames do not show the frames of SwiftUI's
    // animation between the two; `TodayPageLayoutTests` checks the rail's
    // width as it leaves.)
    let fits = full + TodayPageMetrics.railMinWidth
    layout.workspaceSplitDidLayOut(
      Self.wideFrame(workspace: fits, inspector: Self.wideSplit - 1 - fits, end: 320),
      showsTask: true)
    Self.setPaneWidth(fits, panel, host)
    #expect(
      try await Self.settles(host) {
        Self.columnWidth(in: host) == full && Self.railWidth(in: host) == TodayPageMetrics.railMinWidth
      })
    layout.workspaceSplitDidLayOut(
      Self.wideFrame(workspace: fits - 1, inspector: Self.wideSplit - fits, end: 320),
      showsTask: true)
    Self.setPaneWidth(fits - 1, panel, host)
    #expect(
      try await Self.settles(host) {
        Self.columnWidth(in: host) == fits - 1 && (Self.railLeading(in: host) ?? 0) >= fits - 1
      })
  }

  @Test(
    "Where the rail stays beside the inspector, it gives way as the inspector slides in and the column keeps its full width"
  )
  func railGivesWayWhereItStaysBesideTheInspector() async throws {
    let (store, layout, host, panel, cleanUp) = try await makePage()
    defer {
      panel.contentView = nil
      cleanUp()
    }
    Self.widenWindow(layout, panel, host)
    let full = TodayPageMetrics.columnFullWidth
    let railPlace = Self.wideSplit - TodayPageMetrics.railMaxWidth
    #expect(try await Self.settles(host) { Self.columnWidth(in: host) == railPlace })

    // A habit's inspector opens 320 points wide. Before it has moved, the
    // page stands as it stood.
    store.selectedHabitID = "a-habit"
    layout.inspectorDidChange(isOpen: true)
    host.layoutSubtreeIfNeeded()
    #expect(Self.columnWidth(in: host) == railPlace)
    // The rail keeps its width while the pane has room for it beside the
    // full column, and gives way from there.
    let opening: [(CGFloat, CGFloat)] = [(1_400, 940), (1_265, full), (1_230, full), (1_206, full)]
    for (pane, column) in opening {
      layout.workspaceSplitDidLayOut(
        Self.wideFrame(workspace: pane, inspector: Self.wideSplit - 1 - pane, end: 320),
        showsTask: false)
      Self.setPaneWidth(pane, panel, host)
      #expect(Self.columnWidth(in: host) == column, "opening, pane at \(pane)")
      #expect(Self.railLeading(in: host) == column, "opening, pane at \(pane)")
      #expect(Self.railWidth(in: host) == pane - column, "opening, pane at \(pane)")
    }

    // Closing, the rail takes its width back before the column widens: the
    // column is never narrower than its full width.
    store.dismissOpenInspector()
    layout.inspectorDidChange(isOpen: false)
    host.layoutSubtreeIfNeeded()
    #expect(Self.columnWidth(in: host) == full)
    for (pane, column) in [(1_230, full), (1_265, full), (1_400, 940)] as [(CGFloat, CGFloat)] {
      layout.workspaceSplitDidLayOut(
        Self.wideFrame(workspace: pane, inspector: Self.wideSplit - 1 - pane), showsTask: false)
      Self.setPaneWidth(pane, panel, host)
      #expect(Self.columnWidth(in: host) == column, "closing, pane at \(pane)")
      #expect(Self.railLeading(in: host) == column, "closing, pane at \(pane)")
      #expect(Self.railWidth(in: host) == pane - column, "closing, pane at \(pane)")
    }
    Self.setPaneWidth(Self.wideSplit, panel, host)
    layout.workspaceSplitDidLayOut(Self.wideFrame(workspace: Self.wideSplit), showsTask: false)
    #expect(try await Self.settles(host) { Self.columnWidth(in: host) == railPlace })
  }

  @Test("Where the widths of a slide are not known, the column follows its pane and the rail leaves the page")
  func columnFollowsItsPaneWhereTheWidthsAreNotKnown() async throws {
    let (store, layout, host, panel, cleanUp) = try await makePage()
    defer {
      panel.contentView = nil
      cleanUp()
    }
    // At 1200 points the window holds the
    // sidebar and the workspace and not the inspector as well.
    layout.windowWidth = 1_200
    let narrowRail = TodayPageMetrics.railMinWidth
    Self.setPaneWidth(967, panel, host)
    #expect(try await Self.settles(host) { Self.columnWidth(in: host) == 967 - narrowRail })

    let task = try #require(store.today.tasks.first { $0.status.isActionable })
    store.selectOnlyTodayTask(task.id)
    layout.inspectorDidChange(isOpen: true)
    // The rail gives its width to the column over the animation, and ends
    // past the page's trailing edge.
    let handOver = try await Self.columnWidths(in: host, until: 967)
    #expect(handOver.last == 967)
    if Self.animates { #expect(handOver.first != 967) }
    #expect(try await Self.settles(host) { (Self.railLeading(in: host) ?? 0) >= 967 })
    // The person widens the window, bringing the sidebar back beside the inspector.
    layout.windowWidth = 1_320
    for pane in [900, 800, 766] as [CGFloat] {
      Self.setPaneWidth(pane, panel, host)
      #expect(try await Self.settles(host) { Self.columnWidth(in: host) == pane })
    }
  }

  @Test("A schedule that fits the rail only since the window grew moves there once the inspector has slid out")
  func scheduleMovesToTheRailAfterTheInspectorHasClosed() async throws {
    // A window 1040 points wide leaves no room for the rail: the schedule
    // stands in the column from the page's first layout.
    let (store, layout, host, panel, cleanUp) = try await makePage(windowWidth: 1_040, split: 807)
    defer {
      panel.contentView = nil
      cleanUp()
    }
    func frame(split: CGFloat, workspace: CGFloat, inspector: CGFloat? = nil, end: CGFloat? = nil)
      -> MainWindowLayout.WorkspaceSplitLayout
    {
      MainWindowLayout.WorkspaceSplitLayout(
        width: split, dividerThickness: 1, workspaceWidth: workspace, inspectorWidth: inspector,
        inspectorEndWidth: end)
    }
    Self.setPaneWidth(807, panel, host)
    #expect(
      try await Self.settles(host) {
        Self.columnWidth(in: host) == 807 && Self.railLeading(in: host) == nil
      })

    // The person widens the window to 1320 points and leaves it there.
    let task = try #require(store.today.tasks.first { $0.status.isActionable })
    store.selectOnlyTodayTask(task.id)
    layout.inspectorDidChange(isOpen: true)
    layout.windowWidth = 1_320
    layout.workspaceSplitDidLayOut(
      frame(split: 1_087, workspace: 766, inspector: 320, end: 320), showsTask: true)
    Self.setPaneWidth(766, panel, host)
    #expect(try await Self.settles(host) { Self.columnWidth(in: host) == 766 })
    #expect(Self.railLeading(in: host) == nil)

    // While the inspector slides out the schedule stays in the column, which
    // has the pane's full width from the first frame.
    store.dismissOpenInspector()
    layout.inspectorDidChange(isOpen: false)
    #expect(try await Self.columnWidths(in: host, until: 1_087) == [1_087])
    for (pane, inspector) in [(817, 270), (1_000, 87)] as [(CGFloat, CGFloat)] {
      layout.workspaceSplitDidLayOut(
        frame(split: 1_087, workspace: pane, inspector: inspector), showsTask: false)
      Self.setPaneWidth(pane, panel, host)
      #expect(Self.columnWidth(in: host) == 1_087, "pane at \(pane)")
      #expect(Self.railLeading(in: host) == nil, "pane at \(pane)")
    }

    // With the inspector out of the way the page decides again: the window
    // now fits the rail, which takes its width from the column.
    layout.workspaceSplitDidLayOut(frame(split: 1_087, workspace: 1_087), showsTask: false)
    Self.setPaneWidth(1_087, panel, host)
    let beside = 1_087 - TodayPageMetrics.railMinWidth
    let handOver = try await Self.columnWidths(in: host, until: beside)
    #expect(handOver.last == beside)
    if Self.animates { #expect(handOver.first != beside) }
    #expect(try await Self.settles(host) { Self.railLeading(in: host) == beside })
  }

  @Test("A schedule the window moved into the column stays there when the inspector opens right after")
  func scheduleStaysInTheColumnWhenTheInspectorOpensRightAfter() async throws {
    let (store, layout, host, panel, cleanUp) = try await makePage()
    defer {
      panel.contentView = nil
      cleanUp()
    }
    func frame(split: CGFloat, workspace: CGFloat, inspector: CGFloat? = nil, end: CGFloat? = nil)
      -> MainWindowLayout.WorkspaceSplitLayout
    {
      MainWindowLayout.WorkspaceSplitLayout(
        width: split, dividerThickness: 1, workspaceWidth: workspace, inspectorWidth: inspector,
        inspectorEndWidth: end)
    }
    #expect(try await Self.settles(host) { Self.railLeading(in: host) != nil })

    // The window narrows to 1040 points, which leaves no room for the rail.
    // The page is laid out until it puts the schedule in the column, and the
    // inspector opens in the same main-actor turn, while the schedule's move
    // is still animating.
    layout.windowWidth = 1_040
    layout.workspaceSplitDidLayOut(frame(split: 807, workspace: 807), showsTask: false)
    Self.setPaneWidth(807, panel, host)
    var passes = 0
    while passes < 50, store.todaySchedulePlacement != .inColumn {
      host.layoutSubtreeIfNeeded()
      passes += 1
    }
    try #require(store.todaySchedulePlacement == .inColumn)
    let task = try #require(store.today.tasks.first { $0.status.isActionable })
    store.selectOnlyTodayTask(task.id)
    layout.inspectorDidChange(isOpen: true)
    layout.windowWidth = 1_320
    layout.workspaceSplitDidLayOut(
      frame(split: 1_087, workspace: 766, inspector: 320, end: 320), showsTask: true)
    Self.setPaneWidth(766, panel, host)

    // The rail leaves with the animation the narrowing started; a rail the
    // page kept would stay.
    #expect(
      try await Self.settles(host) {
        Self.columnWidth(in: host) == 766 && Self.railLeading(in: host) == nil
      })
  }

  @Test("The column has its full width from the closing's first frame to its last")
  func columnKeepsOneWidthWhileTheInspectorCloses() async throws {
    let (store, layout, host, panel, cleanUp) = try await makePage()
    defer {
      panel.contentView = nil
      cleanUp()
    }
    let task = try #require(store.today.tasks.first { $0.status.isActionable })
    store.selectOnlyTodayTask(task.id)
    layout.inspectorDidChange(isOpen: true)
    Self.setPaneWidth(Self.beside, panel, host)
    layout.workspaceSplitDidLayOut(
      Self.frame(workspace: Self.beside, inspector: 440, end: 440), showsTask: true)
    #expect(try await Self.settles(host) { Self.columnWidth(in: host) == Self.beside })

    store.dismissOpenInspector()
    layout.inspectorDidChange(isOpen: false)
    let full = Self.split - Self.rail
    let closing = try await Self.columnWidths(in: host, until: full)
    #expect(closing == [full])
    for (pane, inspector) in [(936, 270), (1_000, 206), (1_150, 56)] as [(CGFloat, CGFloat)] {
      layout.workspaceSplitDidLayOut(
        Self.frame(workspace: pane, inspector: inspector), showsTask: false)
      Self.setPaneWidth(pane, panel, host)
      #expect(host.frame.width == pane)
      #expect(Self.columnWidth(in: host) == full, "pane at \(pane)")
      // The rail returns where it stands beside the column.
      #expect(Self.railLeading(in: host) == full, "pane at \(pane)")
    }
    // The pane filling the split view ends the slide, and the page follows
    // its pane again.
    Self.setPaneWidth(Self.split, panel, host)
    layout.workspaceSplitDidLayOut(Self.frame(workspace: Self.split), showsTask: false)
    Self.setPaneWidth(1_300, panel, host)
    #expect(try await Self.settles(host) { Self.columnWidth(in: host) == 1_300 - Self.rail })
  }
}
