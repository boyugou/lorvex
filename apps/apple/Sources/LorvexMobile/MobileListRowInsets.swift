import SwiftUI

extension View {
  /// Align standalone headings with the surrounding content.
  @ViewBuilder
  func mobileFlushHorizontalRowInsets() -> some View {
    if #available(iOS 26, macOS 26, *) {
      listRowInsets(.horizontal, 0)
    } else {
      listRowInsets(EdgeInsets())
    }
  }
}
