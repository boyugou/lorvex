import CoreGraphics
import Testing

@testable import LorvexMobile

// A tile grows with the body text from its design size and stops at 48 points.
@Test(arguments: [
  (design: CGFloat(30), scaled: CGFloat(24), side: CGFloat(30)),
  (design: CGFloat(30), scaled: CGFloat(30), side: CGFloat(30)),
  (design: CGFloat(30), scaled: CGFloat(37), side: CGFloat(37)),
  (design: CGFloat(30), scaled: CGFloat(80), side: CGFloat(48)),
  (design: CGFloat(56), scaled: CGFloat(70), side: CGFloat(56)),
])
func mobileIconTileSideTracksTheTextWithinItsBounds(design: CGFloat, scaled: CGFloat, side: CGFloat) {
  #expect(MobileIconTile.side(designSize: design, scaled: scaled) == side)
}
