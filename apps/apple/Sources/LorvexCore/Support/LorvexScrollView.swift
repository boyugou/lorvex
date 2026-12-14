import SwiftUI

#if os(macOS)
  import AppKit
#endif

/// A vertical `ScrollView` whose scroll bar lets the surface behind it show
/// through on the Mac. When the system shows scroll bars at all times (the
/// Appearance setting, or a mouse without a scroll ball), AppKit paints an
/// opaque track beside the content, a light strip across a tinted page; this
/// scroll view draws the knob alone (``LorvexScroller``). Elsewhere it is a
/// plain vertical `ScrollView`. Every `ScrollView` of the Mac app and of the
/// shared views is one of these.
public struct LorvexScrollView<Content: View>: View {
  private let content: Content

  public init(@ViewBuilder content: () -> Content) {
    self.content = content()
  }

  public var body: some View {
    ScrollView(.vertical) {
      #if os(macOS)
        content.background { LorvexScrollerAnchor.view }
      #else
        content
      #endif
    }
  }
}

#if os(macOS)
  /// A vertical scroll bar that AppKit draws in the overlay style, the one that
  /// appears while scrolling. In the style that is always shown it draws no
  /// track, so the surface behind the scroll view shows through, and draws its
  /// knob itself, because AppKit's own knob is blended for the track under it
  /// and turns dark gray without one. The knob has AppKit's width (8 points,
  /// 6 at the small and mini sizes) and, like AppKit's, starts on a whole
  /// point, so its sides are sharp at one pixel per point as well; it is
  /// drawn in `tertiaryLabelColor`, which follows light and dark mode.
  final class LorvexScroller: NSScroller {
    override class var isCompatibleWithOverlayScrollers: Bool { true }

    /// The always-shown knob's width for a control size, in points.
    static func knobWidth(for size: NSControl.ControlSize) -> CGFloat {
      switch size {
      case .small, .mini: 6
      default: 8
      }
    }

    override func drawKnobSlot(in slotRect: NSRect, highlight flag: Bool) {
      if scrollerStyle == .overlay {
        super.drawKnobSlot(in: slotRect, highlight: flag)
      }
    }

    override func drawKnob() {
      guard scrollerStyle == .legacy else {
        super.drawKnob()
        return
      }
      let area = rect(for: .knob)
      let width = min(Self.knobWidth(for: controlSize), area.width)
      let knob = NSRect(
        x: (area.midX - width / 2).rounded(.up), y: area.minY + 2, width: width, height: area.height - 4)
      guard knob.width > 0, knob.height > 0 else { return }
      NSColor.tertiaryLabelColor.setFill()
      NSBezierPath(roundedRect: knob, xRadius: width / 2, yRadius: width / 2).fill()
    }
  }

  /// Installs a ``LorvexScroller`` as the vertical scroll bar of the scroll
  /// view that holds it, once that scroll view is in a window, keeping the
  /// scroll bar's position, size and style. A scroll view that already has one
  /// is left alone, so any number of anchors may share it, and a row that
  /// SwiftUI restores partway down a list reaches its scroll view as well. Put
  /// ``view`` behind a row of a `List`, whose scroll view is not a
  /// ``LorvexScrollView``.
  public struct LorvexScrollerAnchor: NSViewRepresentable {
    /// The anchor as a background: no size, no hit testing, hidden from
    /// accessibility.
    public static var view: some View {
      LorvexScrollerAnchor()
        .frame(width: 0, height: 0)
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }

    public final class Anchor: NSView {
      override public func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard window != nil, let scroll = enclosingScrollView,
          let original = scroll.verticalScroller, !(original is LorvexScroller)
        else { return }

        let scroller = LorvexScroller(frame: original.frame)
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

    public func makeNSView(context: Context) -> Anchor { Anchor() }
    public func updateNSView(_ nsView: Anchor, context: Context) {}
  }
#endif
