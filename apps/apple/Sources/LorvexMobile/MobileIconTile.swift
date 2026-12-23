import LorvexCore
import SwiftUI

/// A colored, rounded-square icon tile — the single highest-leverage atom for a
/// "designed, not bare" look. A tinted fill behind a hierarchical SF Symbol, used
/// as the leading element of catalog rows, Settings/More rows, and section
/// leaders. This is the texture mature task apps have; achieved natively.
///
/// `size` is the tile's side at the default text size. The tile grows with the
/// body text from there up to ``largestScaledSize``, so a row's leading tile
/// keeps in proportion with the row's text at large sizes, and it never
/// shrinks below `size`. A tile designed at ``largestScaledSize`` or larger (a
/// page's header tile, a picker's preview) keeps its size.
struct MobileIconTile: View {
  /// The largest side a tile grows to with the text.
  nonisolated static let largestScaledSize: CGFloat = 48

  /// The side of a tile designed at `designSize` when `scaled` is that size
  /// scaled to the current text size: it grows with the text, never shrinks
  /// below `designSize`, and stops at ``largestScaledSize`` (a tile designed
  /// larger keeps its size).
  nonisolated static func side(designSize: CGFloat, scaled: CGFloat) -> CGFloat {
    min(max(scaled, designSize), max(designSize, largestScaledSize))
  }

  let symbol: String
  let tint: Color
  let size: CGFloat
  @ScaledMetric private var scaledSize: CGFloat

  /// Builds a tile from a raw icon string. Lists/habits can store an SF Symbol
  /// name OR an emoji; for a cohesive, designed look every tile renders a tinted
  /// SF Symbol, so an emoji or any non-symbol value resolves to `fallback` (e.g.
  /// the canonical Inbox's "📥" → a clean tray) rather than mixing emoji into the
  /// tinted tiles or rendering the "?" missing-glyph box.
  init(icon: String?, fallback: String, tint: Color = LorvexDesign.Palette.accent, size: CGFloat = 30) {
    self.init(symbol: LorvexSymbol.name(for: icon, fallback: fallback), tint: tint, size: size)
  }

  /// The tile of a list that names no symbol of its own: Inbox keeps its
  /// tray, and any other list is a folder, as on the Mac.
  static func fallbackSymbol(for list: LorvexList?) -> String {
    list?.isInbox ?? true ? "tray.fill" : "folder.fill"
  }

  init(symbol: String, tint: Color = LorvexDesign.Palette.accent, size: CGFloat = 30) {
    self.symbol = symbol
    self.tint = tint
    self.size = size
    _scaledSize = ScaledMetric(wrappedValue: size, relativeTo: .body)
  }

  /// The tile's side at the current text size.
  private var side: CGFloat {
    Self.side(designSize: size, scaled: scaledSize)
  }

  var body: some View {
    RoundedRectangle(cornerRadius: side * 0.28, style: .continuous)
      .fill(tint.opacity(0.16))
      .frame(width: side, height: side)
      .overlay {
        Image(systemName: symbol.isEmpty ? "circle.fill" : symbol)
          .font(.system(size: side * 0.5, weight: .semibold))
          .foregroundStyle(tint)
      }
      .accessibilityHidden(true)
  }
}
