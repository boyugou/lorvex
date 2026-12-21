import AppKit
import SwiftUI

/// Tells the main window's layout how the workspace's pane and the inspector
/// column beside it were laid out, after each frame that laid them out, and
/// reads the same for the layout whenever it asks.
///
/// It stands in the workspace's background and reads the widths from the
/// AppKit split view that holds the pane and the inspector, which gives what
/// SwiftUI's geometry does not: the split view's own width, its divider's,
/// the inspector column's width as far as it has slid in, and the width of
/// the view that column holds. On macOS 27, while the inspector slides in,
/// the split view widens the column frame by frame, and the view in it has
/// its final width from the first of those frames, so that view's width is
/// the width the column ends at.
struct InspectorSplitObserver: NSViewRepresentable {
  let layout: MainWindowLayout
  /// Whether the inspector shows a task, asked when the widths are read.
  let showsTask: @MainActor () -> Bool

  func makeNSView(context: Context) -> ObserverView {
    let view = ObserverView()
    view.layoutState = layout
    view.showsTask = showsTask
    return view
  }

  func updateNSView(_ view: ObserverView, context: Context) {
    view.layoutState = layout
    view.showsTask = showsTask
  }

  final class ObserverView: NSView {
    weak var layoutState: MainWindowLayout? {
      didSet {
        guard layoutState !== oldValue else { return }
        layoutState?.readWorkspaceSplit = { [weak self] in
          guard let self, let layout = self.splitLayout() else { return nil }
          return (layout, self.showsTask())
        }
        layoutState?.endEditingInInspector = { [weak self] in self?.endEditingInInspector() }
        // An event more than a second old is not the one being handled: an
        // activation that brings no event of its own, such as VoiceOver's,
        // finds the last one still current (`InspectorClickGate.now`).
        layoutState?.eventIsInAnotherWindow = { [weak self] in
          guard let window = self?.window, let event = NSApp.currentEvent,
            ProcessInfo.processInfo.systemUptime - event.timestamp < 1,
            let eventWindow = event.window
          else { return false }
          return eventWindow !== window
        }
      }
    }
    var showsTask: @MainActor () -> Bool = { false }
    private var isReportScheduled = false
    private weak var observedSplit: NSSplitView?
    // `nonisolated(unsafe)`: deinit is nonisolated under strict concurrency,
    // and NotificationCenter token removal is itself thread-safe.
    private nonisolated(unsafe) var splitObserver: NSObjectProtocol?

    // The view is as wide as the pane, so it is laid out whenever the pane's
    // width changes.
    override func layout() {
      super.layout()
      scheduleReport()
    }

    override func viewDidMoveToWindow() {
      super.viewDidMoveToWindow()
      if window != nil { scheduleReport() }
    }

    deinit {
      if let splitObserver { NotificationCenter.default.removeObserver(splitObserver) }
    }

    /// How the split view around this view is laid out now, or nil outside a
    /// split view.
    func splitLayout() -> MainWindowLayout.WorkspaceSplitLayout? {
      guard let split = enclosingSplit() else { return nil }
      let panes = split.arrangedSubviews
      let inspector = panes.count == 2 ? panes[1] : nil
      let isOpen = inspector.map { !split.isSubviewCollapsed($0) } ?? false
      return Self.workspaceLayout(
        splitWidth: split.bounds.width, dividerThickness: split.dividerThickness,
        paneWidth: panes[0].frame.width, contentWidth: bounds.width,
        inspectorWidth: isOpen ? inspector?.frame.width : nil,
        inspectorEndWidth: inspector.flatMap { Self.endWidth(ofInspectorIn: $0, of: split) })
    }

    /// AppKit can put the inspector over a full-window pane that also
    /// contains the sidebar. The observer fills just the workspace. In
    /// that configuration only its width plus the inspector belongs to
    /// the detail area, and the divider overlays the content. During the
    /// slide that sum can still exceed the available room until the
    /// workspace has resized. Let MainWindowLayout reject those frames.
    static func workspaceLayout(
      splitWidth: CGFloat, dividerThickness: CGFloat, paneWidth: CGFloat, contentWidth: CGFloat,
      inspectorWidth: CGFloat?, inspectorEndWidth: CGFloat?
    ) -> MainWindowLayout.WorkspaceSplitLayout {
      let overlay =
        paneWidth == splitWidth && contentWidth > 0
        && (contentWidth < paneWidth || inspectorWidth != nil)
      return MainWindowLayout.WorkspaceSplitLayout(
        width: overlay ? contentWidth + (inspectorWidth ?? 0) : splitWidth,
        dividerThickness: overlay ? 0 : dividerThickness,
        workspaceWidth: overlay ? contentWidth : paneWidth,
        inspectorWidth: inspectorWidth, inspectorEndWidth: inspectorEndWidth, isOverlay: overlay)
    }

    /// The widths are read once the frame is committed, outside the layout
    /// pass that is handing them out.
    private func scheduleReport() {
      guard !isReportScheduled else { return }
      isReportScheduled = true
      MainRunLoop.afterNextCommit { [weak self] in
        guard let self else { return }
        self.isReportScheduled = false
        self.report()
      }
    }

    private func report() {
      guard let layoutState, let split = enclosingSplit(), let layout = splitLayout() else { return }
      observe(split)
      layoutState.workspaceSplitDidLayOut(layout, showsTask: showsTask())
    }

    /// Reports the frames that resize the inspector's pane and leave this
    /// view's alone, as the last frame of a closing can.
    private func observe(_ split: NSSplitView) {
      guard split !== observedSplit else { return }
      if let splitObserver { NotificationCenter.default.removeObserver(splitObserver) }
      observedSplit = split
      splitObserver = NotificationCenter.default.addObserver(
        forName: NSSplitView.didResizeSubviewsNotification, object: split, queue: .main
      ) { [weak self] _ in
        MainActor.assumeIsolated { self?.scheduleReport() }
      }
    }

    /// The width of the view an open inspector's pane holds; nil while the
    /// inspector is closed or closing, and where the split view has no
    /// controller to ask.
    private static func endWidth(ofInspectorIn pane: NSView, of split: NSSplitView) -> CGFloat? {
      guard let controller = split.delegate as? NSSplitViewController,
        let item = controller.splitViewItems.first(where: {
          $0.viewController.view.isDescendant(of: pane)
        }), !item.isCollapsed
      else { return nil }
      return item.viewController.view.frame.width
    }

    /// Ends text editing in the inspector's pane: where the window's first
    /// responder is in that pane, such as the editor of a field being typed
    /// in, the window takes its place.
    func endEditingInInspector() {
      guard let window, let split = enclosingSplit(), split.arrangedSubviews.count == 2,
        let responder = window.firstResponder as? NSView,
        responder.isDescendant(of: split.arrangedSubviews[1])
      else { return }
      window.makeFirstResponder(nil)
    }

    /// The split view whose first pane holds this view: the workspace's pane
    /// and, beside it, the inspector's.
    private func enclosingSplit() -> NSSplitView? {
      var ancestor = superview
      while let view = ancestor {
        if let split = view as? NSSplitView, split.isVertical,
          let pane = split.arrangedSubviews.first, isDescendant(of: pane)
        {
          return split
        }
        ancestor = view.superview
      }
      return nil
    }
  }
}
