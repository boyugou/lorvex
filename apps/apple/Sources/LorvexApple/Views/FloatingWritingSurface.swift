import LorvexCore
import SwiftUI

extension View {
  /// The surface of a panel typed into over other content: the command palette
  /// and Quick Capture. It is opaque, so the text stays readable over whatever
  /// is behind, and the clear margin around it holds its shadow.
  func floatingWritingSurface() -> some View {
    let shape = RoundedRectangle(cornerRadius: FloatingWritingMetrics.cornerRadius, style: .continuous)
    return clipShape(shape)
      .background {
        shape.fill(LorvexDesign.Palette.card)
          .shadow(color: .black.opacity(0.16), radius: 10, y: 4)
      }
      .overlay { shape.strokeBorder(LorvexDesign.Palette.separator, lineWidth: 1).allowsHitTesting(false) }
      .padding(FloatingWritingMetrics.shadowMargin)
  }
}

enum FloatingWritingMetrics {
  static let cornerRadius: CGFloat = LorvexDesign.Radius.m * 2
  /// Transparent room around the surface for its shadow.
  static let shadowMargin: CGFloat = LorvexDesign.Spacing.l
}
