import LorvexCore
import SwiftUI
import Testing

/// Words drawn in a status color stay readable on the cards they sit on.
@Suite struct LorvexPaletteContrastTests {
  private static let statusColors: [(name: String, color: Color)] = [
    ("overdue", LorvexDesign.Palette.overdue), ("dueSoon", LorvexDesign.Palette.dueSoon),
    ("done", LorvexDesign.Palette.done), ("success", LorvexDesign.Palette.success),
    ("warning", LorvexDesign.Palette.warning), ("error", LorvexDesign.Palette.error),
  ]

  private func contrast(_ ink: Color, on ground: Color, _ scheme: ColorScheme) -> Double {
    var environment = EnvironmentValues()
    environment.colorScheme = scheme
    let luminance = { (color: Color) in
      let resolved = color.resolve(in: environment)
      return 0.2126 * Double(resolved.linearRed) + 0.7152 * Double(resolved.linearGreen)
        + 0.0722 * Double(resolved.linearBlue)
    }
    let (a, b) = (luminance(ink), luminance(ground))
    return (max(a, b) + 0.05) / (min(a, b) + 0.05)
  }

  @Test func statusWordsReadOnACard() {
    // A white card, and the lighter of the dark cards.
    let grounds: [(ColorScheme, Color)] = [(.light, .white), (.dark, Color(white: 0.17))]
    for (scheme, ground) in grounds {
      for (name, color) in Self.statusColors {
        let ratio = contrast(LorvexDesign.Palette.textTint(color), on: ground, scheme)
        #expect(ratio >= 4.5, "\(name) measures \(ratio) in \(scheme)")
        #expect(ratio > contrast(color, on: ground, scheme), "\(name) in \(scheme)")
      }
    }
  }
}
