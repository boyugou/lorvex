import LorvexCore
import SwiftUI

/// The explanation under a group of a grouped form. The newer systems draw a
/// section's footer as a small gray paragraph that starts where the rows'
/// labels start. macOS 15 draws it in the body font and the label color
/// against the form's trailing edge, so there the footer brings the same look
/// itself.
struct FormFooter<Content: View>: View {
  /// How far macOS 15 insets the rows of a grouped form.
  private static var rowInset: CGFloat { 10 }

  @ViewBuilder let content: Content

  var body: some View {
    if #available(macOS 26, *) {
      content
    } else {
      content
        .font(LorvexDesign.Typography.tertiaryText)
        .foregroundStyle(.secondary)
        .multilineTextAlignment(.leading)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, Self.rowInset)
    }
  }
}
