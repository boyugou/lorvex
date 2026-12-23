import LorvexCore
import SwiftUI

/// One detail read out of a capture line, as the Mac draws it wherever a line
/// is typed: the command palette, Quick Capture, the quick-add rows, and the
/// menu bar. Every chip in a group has the same height, shape, and type; it
/// leads with the symbol its detail has in the task's own fields, and its color
/// follows the detail's role. One that opens an editor adds a small chevron.
///
/// In a ``LorvexFlowLayout``, a chip wider than the line shortens inside it.
struct CaptureChip: View {
  /// The height every chip shares, and the least height of text beside one.
  static let height: CGFloat = 22

  private let label: String
  private let symbol: String?
  private let tint: Color
  private let opensEditor: Bool

  init(_ label: String, symbol: String?, tint: Color, opensEditor: Bool = false) {
    self.label = label
    self.symbol = symbol
    self.tint = tint
    self.opensEditor = opensEditor
  }

  init(_ word: LorvexCapturePreview.Word, opensEditor: Bool = false) {
    self.init(word.label, symbol: Self.symbol(for: word.id), tint: word.tint, opensEditor: opensEditor)
  }

  /// The symbol of a recognized detail: the calendar for the planned day and the
  /// flag for the deadline, as in a task row. A tag's label brings its own mark.
  static func symbol(for wordID: String) -> String? {
    switch wordID {
    case "when": "calendar"
    case "time": "clock"
    case "length": "hourglass"
    case "repeats": "repeat"
    case "due": "flag"
    case "list": "folder"
    case "priority": "exclamationmark.circle"
    default: nil
    }
  }

  var body: some View {
    let shape = RoundedRectangle(cornerRadius: LorvexDesign.Radius.s, style: .continuous)
    HStack(spacing: LorvexDesign.Spacing.xs) {
      if let symbol { Image(systemName: symbol).imageScale(.small).accessibilityHidden(true) }
      Text(userContent: label)
        .lineLimitUnlessAccessibilitySize(1)
        .truncationMode(.middle)
      if opensEditor {
        Image(systemName: "chevron.down").imageScale(.small).opacity(0.7).accessibilityHidden(true)
      }
    }
    .font(LorvexDesign.Typography.secondaryText.weight(.medium))
    .foregroundStyle(LorvexDesign.Palette.textTint(tint))
    .padding(.horizontal, LorvexDesign.Spacing.sm)
    .frame(minHeight: Self.height)
    .background(tint.opacity(0.1), in: shape)
    .contentShape(shape)
  }
}
