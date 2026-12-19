import AppKit
import SwiftUI

/// AppKit positions the principal toolbar item with asymmetric insets. Keep
/// its size stable and place the control inside the reserved click area in
/// the same layout pass, before the window draws.
struct WorkspaceCenteredToolbarContent<Content: View>: View {
  let layout: WorkspaceToolbarLayout?
  @ViewBuilder var content: Content

  var body: some View {
    if let layout, layout.context != nil {
      ToolbarSlot(layout: layout, padding: layout.interactionPadding, content: content)
        .fixedSize()
    } else {
      content.fixedSize()
    }
  }
}

private struct ToolbarSlot<Content: View>: NSViewRepresentable {
  let layout: WorkspaceToolbarLayout
  let padding: CGFloat
  let content: Content

  func makeNSView(context: Context) -> WorkspaceToolbarControlMarker {
    WorkspaceToolbarControlMarker(layout: layout, content: AnyView(content))
  }

  func updateNSView(_ slot: WorkspaceToolbarControlMarker, context: Context) {
    slot.control.layoutState = layout
    slot.control.rootView = AnyView(content)
    slot.needsLayout = true
  }

  func sizeThatFits(_ proposal: ProposedViewSize, nsView: WorkspaceToolbarControlMarker, context: Context) -> CGSize? {
    let size = nsView.control.fittingSize
    return CGSize(width: size.width + 2 * padding, height: size.height)
  }
}

final class WorkspaceToolbarControlMarker: NSView {
  final class MarkerView: NSHostingView<AnyView> {
    weak var layoutState: WorkspaceToolbarLayout?
  }

  let control: MarkerView

  init(layout: WorkspaceToolbarLayout, content: AnyView) {
    control = MarkerView(rootView: content)
    control.layoutState = layout
    super.init(frame: .zero)
    control.sizingOptions = [.intrinsicContentSize]
    addSubview(control)
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) { fatalError() }

  // AppKit can translate the item container without laying out its
  // contents. Keep the visible control and its click target together
  // synchronously, without changing the size requested from the toolbar.
  override func viewDidMoveToWindow() {
    super.viewDidMoveToWindow()
    let center = NotificationCenter.default
    center.removeObserver(self, name: NSView.frameDidChangeNotification, object: nil)
    guard let window else { return }
    var ancestor = superview
    while let view = ancestor, view !== window.contentView?.superview {
      view.postsFrameChangedNotifications = true
      center.addObserver(
        self, selector: #selector(containerMoved(_:)), name: NSView.frameDidChangeNotification, object: view)
      ancestor = view.superview
    }
  }

  override func layout() {
    super.layout()
    align()
  }

  override func viewWillDraw() {
    align()
    super.viewWillDraw()
  }

  @objc private func containerMoved(_ notification: Notification) {
    align()
  }

  func align() {
    guard let model = control.layoutState, !model.isRetired else { return }
    let inset = model.interactionPadding
    var x = inset
    if let window, let toolbar = window.toolbar, let boundary = model.context?.boundary,
      boundary.window === window
    {
      let target = boundary.toolbarWorkspaceRect(toolbar).midX
      let scale = window.backingScaleFactor
      let delta = ((target - convert(bounds, to: nil).midX) * scale).rounded() / scale
      x += min(inset, max(-inset, delta))
    }
    let rect = CGRect(x: x, y: 0, width: max(0, bounds.width - 2 * inset), height: bounds.height)
    if control.frame != rect { control.frame = rect }
  }
}

/// Registers the content owner separately from the toolbar host, which AppKit
/// can keep alive while animating a workspace's outgoing toolbar items.
struct WorkspaceToolbarOwner: NSViewRepresentable {
  @Environment(WorkspaceToolbarContext.self) private var context: WorkspaceToolbarContext?
  let layout: WorkspaceToolbarLayout
  var isPresented = true

  func makeNSView(context: Context) -> OwnerView {
    let view = OwnerView()
    view.layoutState = layout
    view.isPresented = isPresented
    view.context = self.context
    return view
  }
  func updateNSView(_ view: OwnerView, context: Context) {
    if view.layoutState !== layout { view.layoutState?.ownerWindow = nil }
    view.layoutState = layout
    view.isPresented = isPresented
    view.context = self.context
    view.publishOwner()
  }

  final class OwnerView: NSView {
    weak var layoutState: WorkspaceToolbarLayout?
    var isPresented = true
    weak var context: WorkspaceToolbarContext?

    func publishOwner() {
      layoutState?.ownerWindow = isPresented && layoutState?.isRetired == false ? window : nil
      let model = layoutState
      let registry = context
      DispatchQueue.main.async { [weak self, weak model, weak registry] in
        guard let model, let registry else { return }
        if let self, self.layoutState === model, model.ownerWindow != nil, !model.isRetired {
          if registry.activeLayout !== model { registry.activeLayout = model }
        } else if registry.activeLayout === model {
          registry.activeLayout = nil
        }
      }
    }

    override func viewDidMoveToWindow() {
      super.viewDidMoveToWindow()
      publishOwner()
    }

    override func layout() {
      super.layout()
      // Detached Calendar and Review windows have no workspace boundary.
      // Their leading toolbar space starts after the standard window buttons.
      guard context == nil, isPresented, let model = layoutState, window != nil else { return }
      let width = max(0, bounds.width / 2 - 128).rounded(.down)
      guard model.navigationWidth != width else { return }
      DispatchQueue.main.async { [weak self, weak model] in
        guard let self, let model, self.layoutState === model, !model.isRetired else { return }
        model.navigationWidth = width
      }
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }
  }
}
