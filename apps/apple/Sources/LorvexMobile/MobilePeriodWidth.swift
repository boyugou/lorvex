import SwiftUI

extension View {
  /// One-character translations otherwise leave the native toolbar
  /// segments barely wider than their glyph. Keep room for a thumb
  /// while letting longer names use their natural width.
  func mobilePeriodWidth(_ periods: Int, maximum: CGFloat) -> some View {
    frame(minWidth: CGFloat(periods) * 56, maxWidth: maximum)
  }
}
