import AppKit
import Testing

@testable import LorvexApple

@MainActor
@Test func attachingSidebarRowsPreservesTheScrolledPositionAndBothScrollbarStyles() throws {
    let scroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: 240, height: 300))
    scroll.hasVerticalScroller = true
    scroll.scrollerStyle = .legacy
    let document = NSView(frame: NSRect(x: 0, y: 0, width: 200, height: 1_200))
    scroll.documentView = document
    let window = NSWindow(contentRect: scroll.frame, styleMask: [], backing: .buffered, defer: false)
    window.contentView = scroll
    scroll.layoutSubtreeIfNeeded()
    scroll.contentView.scroll(to: NSPoint(x: 0, y: 200))
    scroll.reflectScrolledClipView(scroll.contentView)
    let standard = try #require(scroll.verticalScroller)
    let knob = standard.rect(for: .knob)
    let position = standard.doubleValue
    #expect(position > 0 && position < 1)
    #expect(standard.knobProportion > 0 && standard.knobProportion < 1)

    document.addSubview(SidebarScrollerAnchor.Anchor())
    let sidebar = try #require(scroll.verticalScroller as? SidebarScroller)
    #expect(sidebar.rect(for: .knob) == knob)
    #expect(sidebar.doubleValue == position)
    #expect(scroll.contentView.bounds.minY == 200)

    document.addSubview(SidebarScrollerAnchor.Anchor())
    #expect(scroll.verticalScroller === sidebar)
    for style: NSScroller.Style in [.overlay, .legacy] {
        scroll.scrollerStyle = style
        #expect(scroll.verticalScroller?.scrollerStyle == style)
    }
    withExtendedLifetime(window) {}
}
