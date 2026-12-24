import CoreGraphics
import Testing

@testable import LorvexMobile

/// A page scrolled to 100 that shows 100 to 500 above the keyboard.
@Suite("The page follows what is written")
struct MobileCaretFollowingTests {
  private func offset(field: ClosedRange<CGFloat>, caret: ClosedRange<CGFloat>) -> CGFloat {
    MobileCaretFollowing.offset(from: 100, visible: 100...500, field: field, caret: caret, margin: 16)
  }

  @Test("A field that shows whole leaves the page where it is")
  func shown() {
    #expect(offset(field: 200...400, caret: 380...400) == 100)
  }

  @Test("A field that grew behind the keyboard is brought above it whole")
  func below() {
    #expect(offset(field: 300...520, caret: 310...330) == 136)
  }

  @Test("A field above the page's top edge is brought back")
  func above() {
    #expect(offset(field: 60...200, caret: 180...200) == 44)
  }

  @Test("Of a field taller than the room the caret's line counts")
  func tall() {
    #expect(offset(field: 120...900, caret: 700...720) == 336)
    #expect(offset(field: 120...900, caret: 300...320) == 100)
    #expect(offset(field: 0...900, caret: 40...60) == 24)
  }

  @Test("Without room for a line the page stays")
  func noRoom() {
    #expect(
      MobileCaretFollowing.offset(from: 100, visible: 100...100, field: 90...300, caret: 200...220, margin: 16) == 100)
  }
}
