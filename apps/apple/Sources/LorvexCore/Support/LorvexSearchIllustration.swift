import SwiftUI

/// Look through the lines of a list to the landscape from Today.
public struct LorvexSearchIllustration: View {
  @Environment(\.colorScheme) private var scheme

  public init() {}

  public var body: some View {
    let ink = scheme == .dark ? LorvexDesign.Palette.Sky.mist : LorvexDesign.Palette.Sky.ridge
    ZStack {
      VStack(alignment: .leading, spacing: LorvexDesign.Spacing.s) {
        ForEach([78, 96, 64], id: \.self) { width in
          HStack(spacing: LorvexDesign.Spacing.sm) {
            Circle().frame(width: 4, height: 4)
            Capsule().frame(width: CGFloat(width), height: 3)
          }
        }
      }
      .foregroundStyle(ink.opacity(0.24))
      Capsule().fill(ink)
        .frame(width: 6, height: 26)
        .rotationEffect(.degrees(-45))
        .offset(x: 24, y: 24)
      LorvexDayLandscape(minutes: 720)
        .frame(width: 100, height: 40)
        .frame(width: 46, height: 46)
        .background(LorvexDesign.Palette.card)
        .clipShape(Circle())
        .overlay(Circle().stroke(ink, lineWidth: 3))
    }
    .frame(height: 58)
    .padding(.bottom, LorvexDesign.Spacing.s)
    .accessibilityHidden(true)
  }
}
