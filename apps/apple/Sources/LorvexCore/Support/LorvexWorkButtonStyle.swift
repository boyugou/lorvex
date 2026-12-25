import SwiftUI

/// A single, high-contrast action for work that can start right now.
/// The event link and the completion circle keep their own tap targets.
public struct LorvexWorkButtonStyle: ButtonStyle {
  @Environment(\.isEnabled) private var isEnabled

  @Environment(\.dynamicTypeSize) private var type

  public init() {}

  public func makeBody(configuration: Configuration) -> some View {
    // At accessibility sizes a multiline label needs the corners too.
    let shape =
      type.isAccessibilitySize
      ? AnyShape(RoundedRectangle(cornerRadius: LorvexDesign.Radius.card, style: .continuous)) : AnyShape(Capsule())
    return configuration.label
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
      .background(isEnabled ? Color.primary : LorvexDesign.Palette.insetFill, in: shape)
      .contentShape(shape)
      .opacity(isEnabled && configuration.isPressed ? 0.72 : 1)
  }
}
