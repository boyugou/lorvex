import AppKit
import Testing

@testable import LorvexApple
@testable import LorvexCore

@MainActor
@Test func attachingAnchorsPreservesTheScrolledPositionAndBothScrollbarStyles() throws {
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

    document.addSubview(LorvexScrollerAnchor.Anchor())
    let installed = try #require(scroll.verticalScroller as? LorvexScroller)
    #expect(installed.rect(for: .knob) == knob)
    #expect(installed.doubleValue == position)
    #expect(scroll.contentView.bounds.minY == 200)

    document.addSubview(LorvexScrollerAnchor.Anchor())
    #expect(scroll.verticalScroller === installed)
    for style: NSScroller.Style in [.overlay, .legacy] {
        scroll.scrollerStyle = style
        #expect(scroll.verticalScroller?.scrollerStyle == style)
    }
    withExtendedLifetime(window) {}
}

@MainActor
@Test(arguments: [NSAppearance.Name.aqua, .darkAqua], [1, 2])
func anAlwaysShownScrollBarDrawsAQuietKnobOverNoTrack(_ appearance: NSAppearance.Name, pixelsPerPoint scale: Int) throws {
    let look = try #require(NSAppearance(named: appearance))
    let scroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: 240, height: 300))
    scroll.appearance = look
    scroll.hasVerticalScroller = true
    scroll.scrollerStyle = .legacy
    scroll.verticalScroller = LorvexScroller()
    scroll.documentView = NSView(frame: NSRect(x: 0, y: 0, width: 200, height: 1_200))
    let window = NSWindow(contentRect: scroll.frame, styleMask: [], backing: .buffered, defer: false)
    window.contentView = scroll
    scroll.layoutSubtreeIfNeeded()
    scroll.reflectScrolledClipView(scroll.contentView)
    let scroller = try #require(scroll.verticalScroller)
    #expect(scroller.scrollerStyle == .legacy)
    let knob = scroller.rect(for: .knob)
    try #require(knob.height > 0 && knob.height < scroller.bounds.height / 2)

    // A scroller that overrides its drawing draws through `draw(_:)`, which
    // `cacheDisplay` records; AppKit's stock scroller draws in layers it does
    // not. The bitmap has its own pixel density, whatever the display's.
    let bitmap = try #require(NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: Int(scroller.bounds.width) * scale,
        pixelsHigh: Int(scroller.bounds.height) * scale, bitsPerSample: 8, samplesPerPixel: 4,
        hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
    bitmap.size = scroller.bounds.size
    scroller.cacheDisplay(in: scroller.bounds, to: bitmap)
    let scale = CGFloat(scale)
    func alpha(atPixel x: Int, y: CGFloat) -> CGFloat {
        let row = scroller.isFlipped ? y : scroller.bounds.height - y
        return bitmap.colorAt(x: x, y: Int(row * scale))?.alphaComponent ?? 0
    }
    func alpha(at point: NSPoint) -> CGFloat { alpha(atPixel: Int(point.x * scale), y: point.y) }

    var quiet: CGFloat = 0
    look.performAsCurrentDrawingAppearance {
        quiet = NSColor.tertiaryLabelColor.usingColorSpace(.deviceRGB)?.alphaComponent ?? 0
    }
    #expect(abs(alpha(at: NSPoint(x: knob.midX, y: knob.midY)) - quiet) < 0.05, "The knob is tertiaryLabelColor")
    let painted = (0..<bitmap.pixelsWide).filter { alpha(atPixel: $0, y: knob.midY) > 0.05 }
    #expect(CGFloat(painted.count) / scale == LorvexScroller.knobWidth(for: scroller.controlSize))

    let besideTheKnob = stride(from: 4, to: scroller.bounds.maxY - 4, by: 20).filter {
        $0 < knob.minY - 8 || $0 > knob.maxY + 8
    }
    #expect(besideTheKnob.count >= 8)
    for y in besideTheKnob {
        #expect(alpha(at: NSPoint(x: scroller.bounds.midX, y: y)) == 0, "No track beside the knob")
        #expect(alpha(at: NSPoint(x: 1, y: y)) == 0, "No track edge")
    }
    withExtendedLifetime(window) {}
}
