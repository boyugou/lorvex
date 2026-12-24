import LorvexCore
import SwiftUI

/// A memory note in the catalog: the note's name and the first two lines of
/// its content (the matching passage during search), with no leading tile, since every note is the same kind and a
/// tile would only repeat the screen's title on each row. The name wraps onto a second line rather
/// than truncating, so a large text size still shows which note a row is.
struct MobileMemoryCatalogRow: View {
  let entry: MemoryEntry
  let query: String

  var body: some View {
    let match = entry.contentMatch(for: query)
    HStack(spacing: LorvexDesign.Spacing.m) {
      VStack(alignment: .leading, spacing: LorvexDesign.Spacing.xxs) {
        Text(userContent: entry.displayTitle)
          .font(LorvexDesign.Typography.primaryText)
          .lineLimit(2)
        (match.map { Text($0.attributedExcerpt) } ?? Text(userContent: entry.content))
          .font(LorvexDesign.Typography.tertiaryText)
          .foregroundStyle(LorvexDesign.Palette.taskMetadata)
          .lineLimit(2)
      }

      Spacer(minLength: LorvexDesign.Spacing.s)
    }
    .padding(.vertical, LorvexDesign.Spacing.s)
    .accessibilityElement(children: .combine)
    .accessibilityLabel(match.map { "\(entry.displayTitle): \($0.text)" } ?? memoryEntryAccessibilityLabel(entry))
    .accessibilityIdentifier("mobileMemory.catalogRow.\(entry.key)")
  }
}
