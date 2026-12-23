import LorvexCore
import SwiftUI

/// A list's row on the Tasks home: its tile, name, and description, with the
/// open-task count at the trailing edge while the list has open tasks, as the
/// Mac sidebar badges a list. The name and the description each wrap onto a
/// second line rather than truncating, so a large text size still shows which
/// list a row is.
struct MobileListCatalogRow: View {
  let list: LorvexList
  var searchQuery = ""

  private var tileTint: Color { Color(lorvexHex: list.color) ?? LorvexDesign.Palette.accent }

  var body: some View {
    HStack(spacing: LorvexDesign.Spacing.m) {
      MobileIconTile(
        icon: list.icon, fallback: MobileIconTile.fallbackSymbol(for: list), tint: tileTint, size: 30)
      VStack(alignment: .leading, spacing: LorvexDesign.Spacing.xxs) {
        Text(userContent: list.displayName, matching: searchQuery)
          .font(.body)
          .lineLimitUnlessAccessibilitySize(2)
        if let description = list.description, !description.isEmpty {
          Text(userContent: description, matching: searchQuery)
            .font(.footnote)
            .foregroundStyle(LorvexDesign.Palette.taskMetadata)
            .lineLimitUnlessAccessibilitySize(2)
        }
      }
      Spacer(minLength: LorvexDesign.Spacing.s)
      if list.openCount > 0 {
        Text("\(list.openCount)")
          .font(.subheadline.monospacedDigit())
          .fixedSize()
          .foregroundStyle(LorvexDesign.Palette.taskMetadata)
          .accessibilityLabel(
            String(
              localized: "today.metrics.open_tasks.a11y",
              defaultValue: "\(list.openCount) open tasks",
              table: "Localizable", bundle: MobileL10n.bundle))
      }
    }
    .padding(.vertical, LorvexDesign.Spacing.xs)
    .accessibilityElement(children: .combine)
  }
}
