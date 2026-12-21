import AppKit
import Testing

@testable import LorvexApple

/// The observer in the workspace's pane reads the split view around it and
/// tells the window's layout what it reads.
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct InspectorSplitObserverTests {
  private static let width: CGFloat = 1_200

  /// A split view like the main window's inner one, off screen: a pane that
  /// holds the observer and, beside it, an inspector that starts closed.
  private func makeSplit() -> (
    split: NSSplitView, inspector: NSSplitViewItem,
    observer: InspectorSplitObserver.ObserverView, window: NSWindow
  ) {
    let content = NSViewController()
    content.view = NSView(frame: NSRect(x: 0, y: 0, width: Self.width, height: 600))
    let observer = InspectorSplitObserver.ObserverView(frame: content.view.bounds)
    observer.autoresizingMask = [.width, .height]
    content.view.addSubview(observer)
    let side = NSViewController()
    side.view = NSView(frame: NSRect(x: 0, y: 0, width: 320, height: 600))

    let controller = NSSplitViewController()
    controller.addSplitViewItem(NSSplitViewItem(viewController: content))
    let inspector = NSSplitViewItem(inspectorWithViewController: side)
    inspector.minimumThickness = 300
    inspector.maximumThickness = 380
    inspector.isCollapsed = true
    controller.addSplitViewItem(inspector)

    let window = NSWindow(
      contentRect: NSRect(x: 0, y: 0, width: Self.width, height: 600), styleMask: [.borderless],
      backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.contentViewController = controller
    window.setContentSize(NSSize(width: Self.width, height: 600))
    controller.view.layoutSubtreeIfNeeded()
    return (controller.splitView, inspector, observer, window)
  }

  /// Polls for up to three seconds.
  private func waitUntil(_ condition: () -> Bool) async throws -> Bool {
    for _ in 0..<150 {
      if condition() { return true }
      try await Task.sleep(for: .milliseconds(20))
    }
    return false
  }

  /// The width a layout has for the pane without the inspector, which it has
  /// once a frame has been reported to it.
  private func paneWidth(_ layout: MainWindowLayout) -> CGFloat? {
    layout.inspectorSlideWidths(inspectorOpen: true, showsTask: false)?.withoutInspector
  }

  /// Resumes in the run loop turn after the next commit, by which a report
  /// scheduled before the call has been made.
  private func turnAfterCommit() async {
    await withCheckedContinuation { continuation in
      MainRunLoop.afterNextCommit { continuation.resume() }
    }
  }

  @Test("Beside a closed inspector the pane is the split view's width, and no inspector is read")
  func readsAClosedInspector() throws {
    let (split, _, observer, window) = makeSplit()
    defer { window.close() }
    let read = try #require(observer.splitLayout())
    #expect(read.width == split.bounds.width)
    #expect(read.workspaceWidth == split.bounds.width)
    #expect(read.inspectorWidth == nil)
    #expect(read.inspectorEndWidth == nil)
  }

  @Test("An open inspector is read with its column's width and its view's, which are one width at rest")
  func readsAnOpenInspector() throws {
    let (split, inspector, observer, window) = makeSplit()
    defer { window.close() }
    inspector.isCollapsed = false
    split.layoutSubtreeIfNeeded()
    let read = try #require(observer.splitLayout())
    let inspectorWidth = try #require(read.inspectorWidth)
    #expect(inspectorWidth >= 300)
    #expect(inspectorWidth <= 380)
    #expect(read.inspectorEndWidth == inspectorWidth)
    #expect(read.width == split.bounds.width)
    #expect(read.workspaceWidth == split.arrangedSubviews[0].frame.width)
    #expect(read.workspaceWidth < read.width)
  }

  @Test("A full-window overlay releases the next click as soon as the inspector settles")
  func fullWindowOverlay() throws {
    let layout = MainWindowLayout()
    layout.windowWidth = 1_440
    layout.sidebarWidth = 180
    layout.windowDidAppear(inspectorOpen: false)

    // Frames from a 1440 pt window. The split's first pane includes the
    // sidebar and grows with the inspector until the workspace resizes.
    func report(_ split: CGFloat, content: CGFloat, inspector: CGFloat?, end: CGFloat? = nil) {
      let frame = InspectorSplitObserver.ObserverView.workspaceLayout(
        splitWidth: split, dividerThickness: 1, paneWidth: split, contentWidth: content,
        inspectorWidth: inspector, inspectorEndWidth: end)
      layout.workspaceSplitDidLayOut(frame, showsTask: true)
    }

    report(1_440, content: 1_260, inspector: nil)
    for _ in 0..<2 {
      layout.inspectorDidChange(isOpen: true)
      let opening = try #require(layout.inspectorSlideWidths(inspectorOpen: true, showsTask: true))
      #expect(opening.withoutInspector == 1_260)
      #expect(opening.settled == 768)
      report(1_932, content: 1_260, inspector: 492, end: 492)
      #expect(layout.inspectorIsOpening)
      #expect(layout.inspectorSlideWidths(inspectorOpen: true, showsTask: true) == opening)
      report(1_440, content: 768, inspector: 492, end: 492)
      #expect(layout.inspectorStandsOpen)

      layout.inspectorDidChange(isOpen: false)
      report(1_440, content: 1_260, inspector: 320)
      let closing = try #require(layout.inspectorSlideWidths(inspectorOpen: false, showsTask: true))
      #expect(closing.settled == 1_260)
      #expect(closing.besideInspector == 768)
      #expect(!layout.presentsInspector(wanted: true))
      report(1_440, content: 1_260, inspector: nil)
      #expect(layout.inspectorRestsClosed)
      #expect(layout.presentsInspector(wanted: true))
    }
  }

  @Test("A narrow overlay trades places with the sidebar without exposing the whole window")
  func overlayBorrowsSidebar() throws {
    let layout = MainWindowLayout()
    layout.windowWidth = 1_080
    layout.sidebarWidth = 232
    layout.windowDidAppear(inspectorOpen: false)
    func report(content: CGFloat, inspector: CGFloat?) {
      let frame = InspectorSplitObserver.ObserverView.workspaceLayout(
        splitWidth: 1_080, dividerThickness: 1, paneWidth: 1_080, contentWidth: content,
        inspectorWidth: inspector, inspectorEndWidth: inspector == nil ? nil : 320)
      layout.workspaceSplitDidLayOut(frame, showsTask: true)
    }

    report(content: 848, inspector: nil)
    let opening = try #require(layout.inspectorSlideWidths(inspectorOpen: true, showsTask: true))
    #expect(opening.withoutInspector == 848)
    #expect(opening.settled == 760)
    layout.inspectorDidChange(isOpen: true)
    #expect(!layout.isSidebarVisible)
    _ = layout.sidebarVisibilityDidChange(inspectorOpen: true)
    report(content: 1_080, inspector: 80)
    #expect(layout.inspectorSlideWidths(inspectorOpen: true, showsTask: true) == opening)
    report(content: 760, inspector: 320)
    #expect(layout.inspectorStandsOpen)

    layout.inspectorDidChange(isOpen: false)
    #expect(layout.isSidebarVisible)
    let closing = try #require(layout.inspectorSlideWidths(inspectorOpen: false, showsTask: true))
    #expect(closing.settled == 848)
    #expect(closing.besideInspector == 760)
    report(content: 848, inspector: nil)
    #expect(layout.inspectorRestsClosed)
  }

  @Test("Hiding the sidebar keeps an overlay at the week grid's placement threshold")
  func overlayWithHiddenSidebar() throws {
    let layout = MainWindowLayout()
    layout.windowWidth = 1_440
    layout.sidebarWidth = 232
    layout.windowDidAppear(inspectorOpen: false)
    for width: CGFloat in [1_208, 1_440] {
      let frame = InspectorSplitObserver.ObserverView.workspaceLayout(
        splitWidth: 1_440, dividerThickness: 1, paneWidth: 1_440, contentWidth: width,
        inspectorWidth: nil, inspectorEndWidth: nil)
      layout.workspaceSplitDidLayOut(frame, showsTask: true)
      // The next click may precede the first split report after hiding the sidebar.
      layout.columnVisibility = .detailOnly
      let opening = try #require(layout.inspectorSlideWidths(inspectorOpen: true, showsTask: true))
      #expect(opening.settled == 940)
      let size = CGSize(width: opening.settled, height: 760)
      #expect(CalendarPlanPlacement.resolve(in: size, mode: .week) == .trailing)
    }
  }

  @Test("A side-by-side split keeps its divider and ignores the observer's transient width")
  func nonOverlaySplit() {
    let frame = InspectorSplitObserver.ObserverView.workspaceLayout(
      splitWidth: 1_260, dividerThickness: 1, paneWidth: 767, contentWidth: 1_260,
      inspectorWidth: 492, inspectorEndWidth: 492)
    #expect(frame.width == 1_260)
    #expect(frame.dividerThickness == 1)
    #expect(frame.workspaceWidth == 767)
  }

  @Test("A view outside a split view reads nothing")
  func readsNothingOutsideASplitView() {
    #expect(InspectorSplitObserver.ObserverView().splitLayout() == nil)
  }

  @Test(
    "The layout reads the split view and the inspector's subject through the observer, and does not keep the observer alive"
  )
  func readsForTheLayout() throws {
    let layout = MainWindowLayout()
    #expect(layout.readWorkspaceSplit == nil)
    weak var released: InspectorSplitObserver.ObserverView?
    try autoreleasepool {
      let (split, inspector, observer, window) = makeSplit()
      defer { window.close() }
      released = observer
      observer.showsTask = { true }
      observer.layoutState = layout
      let read = try #require(layout.readWorkspaceSplit)
      #expect(read()?.layout.inspectorWidth == nil)
      #expect(read()?.showsTask == true)
      inspector.isCollapsed = false
      split.layoutSubtreeIfNeeded()
      #expect(read()?.layout.inspectorWidth == observer.splitLayout()?.inspectorWidth)
      #expect(read()?.layout.inspectorWidth != nil)
      // Outside a split view there is nothing to read.
      observer.removeFromSuperview()
      #expect(read() == nil)
    }
    #expect(released == nil)
    #expect(layout.readWorkspaceSplit?() == nil)
  }

  @Test(
    "The layout is told after a frame that lays the pane out, and after one in which the split view resizes its panes")
  func reportsToTheLayout() async throws {
    let (split, _, observer, window) = makeSplit()
    defer { window.close() }
    // What attaching to the window scheduled has run before a layout listens.
    await turnAfterCommit()

    let first = MainWindowLayout()
    observer.layoutState = first
    window.setContentSize(NSSize(width: 1_100, height: 600))
    window.contentView?.layoutSubtreeIfNeeded()
    #expect(split.bounds.width == 1_100)
    #expect(try await waitUntil { paneWidth(first) == 1_100 })
    await turnAfterCommit()

    // The split view resizing its panes is reported though this view's own
    // frame is as it was.
    let second = MainWindowLayout()
    observer.layoutState = second
    #expect(paneWidth(second) == nil)
    NotificationCenter.default.post(name: NSSplitView.didResizeSubviewsNotification, object: split)
    #expect(try await waitUntil { paneWidth(second) == 1_100 })
  }
}
