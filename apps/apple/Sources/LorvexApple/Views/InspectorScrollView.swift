import AppKit
import LorvexCore
import SwiftUI

/// The scrolling column of the task, habit, and event inspectors: an
/// ``InspectorColumn`` in a vertical scroll view that carries the window's
/// toolbar inset inside its content.
///
/// An inspector reaches up under the window's toolbar, so its content has to
/// start below the toolbar's height (the top safe area). Left to the scroll
/// view, that height becomes a content inset. AppKit counts the inset when it
/// decides whether the always-visible scroll bar is needed; SwiftUI compares
/// the document's height with the view's height alone. A document whose height
/// falls between the two measures is laid out for the pane's full width, and
/// the scroll bar that then appears covers its right edge, cutting short every
/// card and control that reaches it. Padding the document by the safe area
/// itself makes both measures agree, so the content always takes the width the
/// scroll bar leaves. The scroll bar keeps the same top margin, so its track
/// still starts below the toolbar instead of running under it.
struct InspectorScrollView<Content: View>: View {
  @ViewBuilder let content: () -> Content

  // In Always mode a short inspector still needs the width it will have
  // after the first checklist step makes it scroll. Otherwise the title can
  // rewrap and move the field under the insertion point. Overlay bars use
  // the full width. AppKit can switch styles when a mouse is connected.
  @State private var scrollerStyle = NSScroller.preferredScrollerStyle

  private var gutter: CGFloat {
    scrollerStyle == .legacy ? NSScroller.scrollerWidth(for: .regular, scrollerStyle: .legacy) : 0
  }

  var body: some View {
    GeometryReader { proxy in
      LorvexScrollView {
        InspectorColumn(content: content)
          // A maximum still lets SwiftUI renegotiate the width when the
          // scroll view proposes a different size after an insertion.
          .frame(width: max(0, proxy.size.width - gutter), alignment: .leading)
          .frame(maxWidth: .infinity, alignment: .leading)
          .padding(.top, proxy.safeAreaInsets.top)
      }
      .contentMargins(.top, proxy.safeAreaInsets.top, for: .scrollIndicators)
      .ignoresSafeArea(.container, edges: .top)
      .onReceive(NotificationCenter.default.publisher(for: NSScroller.preferredScrollerStyleDidChangeNotification)) {
        _ in
        scrollerStyle = NSScroller.preferredScrollerStyle
      }
    }
  }
}
