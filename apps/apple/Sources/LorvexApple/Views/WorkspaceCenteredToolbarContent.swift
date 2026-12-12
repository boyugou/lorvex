import AppKit
import SwiftUI

/// Keep keyboard/focus semantics on the original control. Offset only its
/// hosted content and reserve room around it so the corrected control stays
/// inside the native toolbar item's hit-testing bounds.
struct WorkspaceCenteredToolbarContent<Content: View>: View {
  let layout: WorkspaceToolbarLayout?
  @ViewBuilder var content: Content

  var body: some View {
    content
      .fixedSize()
      .background(WorkspaceToolbarControlMarker(layout: layout))
      .offset(x: layout?.centerOffset ?? 0)
      .padding(.horizontal, layout?.interactionPadding ?? 0)
  }
}

/// A geometry witness inside the visual control, used by real-window tests.
struct WorkspaceToolbarControlMarker: NSViewRepresentable {
  let layout: WorkspaceToolbarLayout?

  func makeNSView(context: Context) -> MarkerView {
    let view = MarkerView()
    view.layoutState = layout
    return view
  }

  func updateNSView(_ view: MarkerView, context: Context) {
    view.layoutState = layout
    layout?.contentDidLayout?()
  }

  final class MarkerView: NSView {
    weak var layoutState: WorkspaceToolbarLayout?

    override func layout() {
      super.layout()
      layoutState?.contentDidLayout?()
    }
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
        } else if registry.activeLayout === model { registry.activeLayout = nil }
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
