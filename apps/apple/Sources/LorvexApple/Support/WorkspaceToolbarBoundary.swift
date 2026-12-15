import AppKit
import LorvexCore
import SwiftUI

/// SwiftUI installs the sidebar separator, but omits the inspector separator
/// when that inspector has no toolbar of its own. Keep the native separator
/// after *all* workspace items, including the window-owned search item.
/// AppKit owns tracking and search-field compression. Its centered group has
/// asymmetric native insets, so the hosted mode control gets a measured visual
/// correction with reserved hit-testing room in its toolbar item.
struct WorkspaceToolbarBoundary: NSViewRepresentable {
  let layout: MainWindowLayout
  let selection: SidebarSelection
  let toolbarContext: WorkspaceToolbarContext
  private var searchWidths: WorkspaceSearchWidthKeeper { toolbarContext.searchWidths }
  /// The workspace the window shows, read live.
  let currentSelection: () -> SidebarSelection?

  func makeNSView(context: Context) -> BoundaryView {
    let view = BoundaryView()
    view.layoutState = layout
    view.selection = selection
    view.toolbarContext = toolbarContext
    view.searchWidths = searchWidths
    searchWidths.currentSelection = currentSelection
    // Built with its workspace: a search field that stays in the toolbar
    // takes this workspace's width before the frame is drawn.
    searchWidths.workspaceDidChange(to: selection)
    return view
  }
  func updateNSView(_ view: BoundaryView, context: Context) {
    view.selection = selection
    view.toolbarContext = toolbarContext
    view.searchWidths = searchWidths
    searchWidths.currentSelection = currentSelection
    view.scheduleUpdate()
  }

  final class BoundaryView: NSView {
    weak var layoutState: MainWindowLayout?
    weak var toolbarContext: WorkspaceToolbarContext?
    private var observers: [Task<Void, Never>] = []
    var selection: SidebarSelection = .today
    private var updateScheduled = false
    private var settledUpdateScheduled = false
    private var resizeRereadScheduled = false
    private var toolbarViewIDs: Set<ObjectIdentifier> = []
    weak var searchWidths: WorkspaceSearchWidthKeeper?

    override func viewDidMoveToWindow() {
      super.viewDidMoveToWindow()
      observers.forEach { $0.cancel() }
      observers = []
      guard let window else { return }
      if let toolbar = window.toolbar { searchWidths?.watch(toolbar) }
      for name in [NSToolbar.willAddItemNotification, NSToolbar.didRemoveItemNotification] {
        observers.append(Task { @MainActor [weak self, weak window] in
          for await notification in NotificationCenter.default.notifications(named: name) {
            guard let self, let toolbar = notification.object as? NSToolbar,
              toolbar === window?.toolbar else { continue }
            self.scheduleUpdate()
          }
        })
      }
      for name in [NSWindow.didResizeNotification, NSSplitView.didResizeSubviewsNotification, NSView.frameDidChangeNotification] {
        observers.append(Task { @MainActor [weak self, weak window] in
          for await notification in NotificationCenter.default.notifications(named: name) {
            guard let self else { return }
            let sourceWindow = (notification.object as? NSWindow) ?? (notification.object as? NSView)?.window
            guard sourceWindow === window else { continue }
            if name == NSView.frameDidChangeNotification {
              guard let source = notification.object as? NSView,
                self.toolbarViewIDs.contains(ObjectIdentifier(source)) else { continue }
            }
            self.scheduleUpdate()
          }
        })
      }
      scheduleUpdate()
    }

    override func layout() {
      super.layout()
      scheduleUpdate()
    }

    func scheduleUpdate() {
      guard !updateScheduled else { return }
      updateScheduled = true
      // Leave SwiftUI/AppKit's current item reconciliation before reading or
      // changing the toolbar. Do not force a nested window layout here.
      DispatchQueue.main.async { [weak self] in
        guard let self else { return }
        self.updateScheduled = false
        self.updateToolbar()
      }
      guard !settledUpdateScheduled else { return }
      settledUpdateScheduled = true
      // AppKit can allocate a temporary slot before laying out the newly
      // sized navigation and search items. Re-read the settled native frame
      // even when it moved inside a toolbar container that did not notify us.
      DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(120)) { [weak self] in
        guard let self else { return }
        self.settledUpdateScheduled = false
        self.updateToolbar()
      }
    }

    /// Changing the reserved padding or the navigation width resizes toolbar
    /// items, and AppKit moves the mode control's item only when it next lays
    /// out. The reads already scheduled can all come before that layout: a
    /// boundary built with its workspace schedules them before it joins the
    /// window, and they run back to back once the workspace has been built.
    /// Read once more after the layout the change causes. Both values settle
    /// within a pass or two, so this does not repeat without end.
    private func scheduleRereadAfterResize() {
      guard !resizeRereadScheduled else { return }
      resizeRereadScheduled = true
      DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(120)) { [weak self] in
        guard let self else { return }
        self.resizeRereadScheduled = false
        self.updateToolbar()
      }
    }

    private func updateToolbar() {
      installSeparator()
      centerModeControl()
      fitSearchBesideModeControl()
    }

    private func installSeparator() {
      guard let toolbar = window?.toolbar else { return }
      let identifier = NSToolbarItem.Identifier.inspectorTrackingSeparator
      if let index = toolbar.items.firstIndex(where: { $0.itemIdentifier == identifier }),
        index != toolbar.items.count - 1 {
        toolbar.removeItem(at: index)
      }
      if !toolbar.items.contains(where: { $0.itemIdentifier == identifier }) {
        toolbar.insertItem(withItemIdentifier: identifier, at: toolbar.items.count)
      }
      // SwiftUI can replace its native inspector split while keeping the
      // toolbar alive. Automatic discovery runs only when the item is made;
      // explicitly rebind to this workspace's current enclosing split.
      guard let separator = toolbar.items.last as? NSTrackingSeparatorToolbarItem else { return }
      var ancestor = superview
      while let view = ancestor {
        if let split = view as? NSSplitView, split.isVertical, split.arrangedSubviews.count == 2,
          isDescendant(of: split.arrangedSubviews[0]) {
          if separator.splitView !== split { separator.splitView = split }
          return
        }
        ancestor = view.superview
      }
    }

    /// A hidden sidebar gives its content width back, but window controls and
    /// the sidebar toggle still occupy the toolbar's leading region.
    private func toolbarWorkspaceRect(_ toolbar: NSToolbar) -> CGRect {
      var rect = convert(bounds, to: nil)
      if let divider = toolbar.items.firstIndex(where: {
        $0 is NSTrackingSeparatorToolbarItem && $0.itemIdentifier != .inspectorTrackingSeparator
      }) {
        let chromeRight = toolbar.items[..<divider].compactMap { item -> CGFloat? in
          guard let view = item.view, view.window === window else { return nil }
          return view.convert(view.bounds, to: nil).maxX
        }.max() ?? rect.minX
        let left = max(rect.minX, chromeRight + LorvexDesign.Spacing.s)
        rect.size.width = max(0, rect.maxX - left)
        rect.origin.x = left
      }
      return rect
    }

    private func activeMode(in toolbar: NSToolbar)
      -> (item: NSView, content: WorkspaceToolbarControlMarker.MarkerView, model: WorkspaceToolbarLayout)? {
      guard let window,
        let item = toolbar.visibleItems?.first(where: { toolbar.centeredItemIdentifiers.contains($0.itemIdentifier) }),
        let view = item.view, view.window === window else { return nil }
      func marker(in view: NSView) -> WorkspaceToolbarControlMarker.MarkerView? {
        if let marker = view as? WorkspaceToolbarControlMarker.MarkerView { return marker }
        return view.subviews.lazy.compactMap { marker(in: $0) }.first
      }
      guard let content = marker(in: view), let model = content.layoutState,
        model.workspace == selection, !model.isRetired, model.ownerWindow === window else { return nil }
      return (view, content, model)
    }

    private func centerModeControl() {
      guard let window, let toolbar = window.toolbar, let windowLayout = layoutState else { return }
      let workspace = toolbarWorkspaceRect(toolbar)
      // The hidden sidebar leaves the traffic lights before the workspace.
      // In a narrow split, padding for half that strip can push the entire
      // picker into overflow. Keep room for the collapsed search and overflow
      // buttons. Once the picker is gone only its owner can resize it.
      let paddingLimit = max(64, (workspace.width - 280) / 2)
      guard let (view, content, model) = activeMode(in: toolbar) else {
        if let model = toolbarContext?.layout(for: selection), model.interactionPadding > paddingLimit {
          model.interactionPadding = paddingLimit
          model.navigationWidth = 0
          scheduleRereadAfterResize()
        }
        return
      }
      model.contentDidLayout = { [weak self] in self?.scheduleUpdate() }
      // Item viewers can move a hosted control without laying out its own
      // content. Observe only the toolbar item's local ancestors, never the
      // window's frame or the workspace's split hierarchy.
      toolbarViewIDs = []
      var tracked: NSView? = view
      for _ in 0..<3 {
        guard let current = tracked, current !== window.contentView?.superview else { break }
        current.postsFrameChangedNotifications = true
        toolbarViewIDs.insert(ObjectIdentifier(current))
        tracked = current.superview
      }
      let native = view.convert(view.bounds, to: nil)
      // Reserve the leading chrome's half-width independently of the visual
      // correction. Deriving padding from that correction feeds toolbar
      // compression back into its own item size. Keep the largest chrome
      // reading during a sidebar transition, then reset when it is visible.
      // A padding taken over from an earlier visit is measured again, not kept.
      let chromePadding = max(0, workspace.minX - convert(bounds, to: nil).minX) / 2
        + LorvexDesign.Spacing.s
      let heldPadding = model.holdsAdoptedGeometry ? 0 : model.interactionPadding
      model.holdsAdoptedGeometry = false
      let interactionPadding = windowLayout.isSidebarVisible
        ? LorvexDesign.Spacing.s : min(paddingLimit, max(heldPadding, chromePadding))
      var resized = false
      if model.interactionPadding != interactionPadding {
        model.interactionPadding = interactionPadding
        resized = true
      }
      // Budget against the mode control's visual width and the intended
      // insets, before AppKit reallocates the native item. When the sidebar
      // disappears, the titlebar controls still consume leading space while
      // AppKit recenters the item. Give that transition the same reserve as
      // the mode control's hit-testing padding so neither item enters overflow.
      let leadingChromeReserve = windowLayout.isSidebarVisible
        ? 0 : interactionPadding - LorvexDesign.Spacing.s
      let navigationWidth = max(0, workspace.width / 2 - content.bounds.width / 2
        - interactionPadding - leadingChromeReserve - LorvexDesign.Spacing.m).rounded(.down)
      if model.navigationWidth != navigationWidth {
        model.navigationWidth = navigationWidth
        resized = true
      }
      if resized { scheduleRereadAfterResize() }
      let scale = window.backingScaleFactor
      let roundedOffset = ((workspace.midX - native.midX) * scale).rounded() / scale
      // Provisional slots can be far from center. Keep the visual control
      // inside its native hit area while AppKit is moving the item.
      let hitRoom = max(0, (native.width - content.bounds.width) / 2)
      let correction = min(hitRoom, max(-hitRoom, roundedOffset))
      if model.centerOffset != correction {
        model.centerOffset = correction
      }
      if windowLayout.inspectorRestsClosed { model.arrivalGeometry = model.geometry }
    }

    /// Reserve the centered control and the trailing actions before letting
    /// search expand. Native search collapses on its own when this cap is small;
    /// its focused width uses the same budget, so Find cannot displace the mode.
    private func fitSearchBesideModeControl() {
      guard let toolbar = window?.toolbar, let searchWidths,
        let search = toolbar.items.compactMap({ $0 as? NSSearchToolbarItem }).first else { return }
      searchWidths.watch(toolbar)
      let ownWidth = searchWidths.ownWidth(of: search)
      let actionIDs: Set<String> = ["calendar.planRail.toggle", "calendar.create"]
      let actions = toolbar.items.filter { actionIDs.contains($0.itemIdentifier.rawValue) }
      let mode = toolbar.items.first { toolbar.centeredItemIdentifiers.contains($0.itemIdentifier) }
      let protectedItems = actions + [mode].compactMap { $0 }
      for item in protectedItems where item.visibilityPriority != .high {
        item.visibilityPriority = .high
      }
      guard let modeView = mode?.view else {
        searchWidths.fit(search, to: ownWidth, for: nil)
        return
      }
      let workspace = toolbarWorkspaceRect(toolbar)
      let spacing = LorvexDesign.Spacing.s
      let reserved = actions.reduce(CGFloat.zero) { $0 + ($1.view?.fittingSize.width ?? 0) } + spacing * CGFloat(actions.count + 2)
      let modeWidth = activeMode(in: toolbar)?.item.bounds.width ?? modeView.fittingSize.width
      let available = workspace.width / 2 - modeWidth / 2 - reserved
      let width = min(ownWidth, max(search.searchField.bounds.height, available.rounded(.down)))
      searchWidths.fit(
        search, to: width, for: layoutState?.inspectorRestsClosed == true ? selection : nil)
    }

    deinit {
      observers.forEach { $0.cancel() }
    }
  }
}
