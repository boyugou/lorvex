import AppKit
import SwiftUI

/// Let the sidebar material show through the always-visible scroll bar. AppKit
/// still draws and tracks the thumb, and owns the entire auto-hiding style.
final class SidebarScroller: NSScroller {
    override class var isCompatibleWithOverlayScrollers: Bool { true }

    override func drawKnobSlot(in slotRect: NSRect, highlight flag: Bool) {
        if scrollerStyle == .overlay {
            super.drawKnobSlot(in: slotRect, highlight: flag)
        }
    }
}

/// A visible list row can reach its own scroll view even when SwiftUI restores
/// the sidebar halfway down the list. Each scroll view is configured once.
struct SidebarScrollerAnchor: NSViewRepresentable {
    final class Anchor: NSView {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard window != nil, let scroll = enclosingScrollView,
                  let original = scroll.verticalScroller, !(original is SidebarScroller)
            else { return }

            let scroller = SidebarScroller(frame: original.frame)
            scroller.controlSize = original.controlSize
            scroller.knobStyle = original.knobStyle
            let proportion = original.knobProportion
            let position = original.doubleValue
            scroll.verticalScroller = scroller
            scroller.knobProportion = proportion
            scroller.doubleValue = position
            scroll.reflectScrolledClipView(scroll.contentView)
        }
    }

    func makeNSView(context: Context) -> Anchor { Anchor() }
    func updateNSView(_ nsView: Anchor, context: Context) {}
}
