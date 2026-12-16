import SwiftUI

/// A habit's identity color, independent of completion state.
///
/// The user's chosen `color` (a `#RRGGBB` hex) wins. A habit without one takes
/// a hue from ``LorvexDesign/Palette/identityHues`` picked by a stable hash of
/// its id, so it keeps the same color on every device and every launch; the
/// hash deliberately avoids `hashValue`, which Swift randomizes per process.
/// Views that show today's state swap in ``LorvexDesign/Palette/done`` once
/// the habit is finished; the identity color is everything else about it.
public enum LorvexHabitPalette {
  /// The fill must stand apart from the neutral track, even for a white
  /// habit on a light card or a black one on a dark card.
  public static func ringInk(_ tint: Color, scheme: ColorScheme) -> Color {
    var environment = EnvironmentValues()
    environment.colorScheme = scheme
    let color = tint.resolve(in: environment)
    let luminance = Double(color.linearRed * 0.2126 + color.linearGreen * 0.7152 + color.linearBlue * 0.0722)
    // Keep readable hues intact. Nudge only the lightest or darkest
    // strokes toward the label color, with the most help at the extremes.
    let amount = scheme == .dark ? (0.24 - luminance) / 0.24 : (luminance - 0.24) / 0.76
    guard amount > 0 else { return tint }
    return tint.mix(with: .primary, by: 0.56 * min(amount, 1))
  }

  public static func baseColor(for habit: LorvexHabit) -> Color {
    baseColor(id: habit.id, color: habit.color)
  }

  /// The identity color for a habit known only by its id and stored color, as
  /// a widget or watch snapshot carries it.
  public static func baseColor(id: String, color: String?) -> Color {
    if let custom = Color(lorvexHex: color) { return custom }
    let hash = id.unicodeScalars.reduce(0) { ($0 &* 31 &+ Int($1.value)) & 0x7fff_ffff }
    let hues = LorvexDesign.Palette.identityHues
    return hues[hash % hues.count]
  }
}
