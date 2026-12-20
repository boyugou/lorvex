import SwiftUI

/// The app's one determinate progress track: a soft capsule rail filled to a
/// fraction with the tint's gradient. Replaces the stock linear `ProgressView`
/// so checklist, habit, and list progress read as one family and pick up the
/// palette. Callers own the surrounding accessibility framing (label / hidden /
/// ignore) when they compose the bar into a larger element; on its own the bar
/// reports its percentage.
public struct LorvexProgressBar: View {
  /// Completion fraction, clamped to `0...1`.
  private let value: Double
  private let tint: Color
  private let height: CGFloat
  @Environment(\.colorScheme) private var colorScheme

  public init(value: Double, tint: Color = LorvexDesign.Palette.accent, height: CGFloat = 6) {
    self.value = value
    self.tint = tint
    self.height = height
  }

  private var fraction: Double { min(max(value, 0), 1) }

  public var body: some View {
    GeometryReader { proxy in
      ZStack(alignment: .leading) {
        Capsule()
          .fill(tint.opacity(LorvexDesign.Palette.trackOpacity(for: colorScheme)))
        Capsule()
          .fill(tint.gradient)
          .frame(width: proxy.size.width * fraction)
      }
    }
    .frame(height: height)
    .reduceMotionAnimation(LorvexDesign.Motion.progress, value: fraction)
    .accessibilityElement()
    .accessibilityValue(Text(fraction, format: .percent.precision(.fractionLength(0))))
  }
}
