import SwiftUI

/// A single, high-contrast action for work that can start right now.
/// The event link and the completion circle keep their own tap targets.
public struct LorvexWorkButtonStyle: ButtonStyle {
  @Environment(\.isEnabled) private var isEnabled

  public init() {}

  public func makeBody(configuration: Configuration) -> some View {
    configuration.label
      .labelStyle(.titleAndIcon)
      .imageScale(.small)
      .font(LorvexDesign.Typography.primaryEmphasis)
      .foregroundStyle(isEnabled ? LorvexDesign.Palette.card : Color.secondary)
      .padding(.horizontal, LorvexDesign.Spacing.cardPadding)
      .padding(.vertical, LorvexDesign.Spacing.xs)
      #if os(macOS)
        .frame(minHeight: 30)
      #else
        .frame(minHeight: 44)
      #endif
      .background(isEnabled ? Color.primary : LorvexDesign.Palette.insetFill, in: Capsule())
      .contentShape(Capsule())
      .opacity(isEnabled && configuration.isPressed ? 0.72 : 1)
  }
}
