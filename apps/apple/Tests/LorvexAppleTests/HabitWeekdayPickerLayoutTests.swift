import AppKit
import SwiftUI
import Testing

@testable import LorvexApple

/// The weekday pills hold one word each. In a form too narrow for seven
/// full-size names they shrink the names and never break one across two lines
/// ("Mo" over "n").
@MainActor
struct HabitWeekdayPickerLayoutTests {
  /// The height, in pixels, of the white ink the pills' names draw on a black
  /// page, which is one line's height when no name wraps.
  private func inkHeight(width: CGFloat) throws -> Int {
    _ = NSApplication.shared
    let host = NSHostingView(
      rootView: HabitWeekdayPicker(selection: .constant([0, 1, 2, 3, 4, 5, 6]), idPrefix: "layout")
        .padding(8).frame(width: width).background(Color.black).environment(\.colorScheme, .dark))
    host.frame = NSRect(x: 0, y: 0, width: width, height: 60)
    host.layoutSubtreeIfNeeded()
    let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
    host.cacheDisplay(in: host.bounds, to: bitmap)
    var top = Int.max
    var bottom = Int.min
    for y in 0..<bitmap.pixelsHigh {
      for x in 0..<bitmap.pixelsWide {
        guard let color = bitmap.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) else { continue }
        if color.redComponent > 0.85, color.greenComponent > 0.85, color.blueComponent > 0.85 {
          top = min(top, y)
          bottom = max(bottom, y)
        }
      }
    }
    return bottom >= top ? bottom - top + 1 : 0
  }

  @Test("No weekday name breaks across lines in a narrow form")
  func namesStayOnOneLine() throws {
    let roomy = try inkHeight(width: 400)
    #expect(roomy > 0)
    for width in [170.0, 200.0, 240.0] {
      let narrow = try inkHeight(width: width)
      // One line is as tall as the roomy layout's, never two.
      #expect(narrow <= roomy + 2, "width \(width): \(narrow) px against \(roomy) px")
    }
  }
}
