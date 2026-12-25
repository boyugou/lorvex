import LorvexCore
import SwiftUI

/// A task, habit, or event action. The leading verb starts the task or joins
/// the meeting. Secondary actions sit on a quiet fill, with the same 28 pt
/// minimum hit area.
/// Menu labels use the same face as buttons. The caller supplies a spoken
/// label for an icon-only action.
struct InspectorActionChip: View {
  /// The SF Symbol name.
  let systemImage: String
  /// The short title beside the symbol, or `nil` for the symbol alone.
  let title: String?
  /// Whether the chip draws the on state of a toggle.
  var isActive = false
  var isPrimary = false
  var wrapsTitle = false
  @State private var hovering = false
  @Environment(\.isEnabled) private var isEnabled
  @Environment(\.colorSchemeContrast) private var contrast

  var body: some View {
    HStack(spacing: LorvexDesign.Spacing.sm) {
      Image(systemName: systemImage)
        .font(LorvexDesign.Typography.secondaryText.weight(.semibold))
        .accessibilityHidden(title != nil)
      if let title {
        Text(title)
          .font(LorvexDesign.Typography.secondaryText.weight(.medium))
          .fixedSize(horizontal: !wrapsTitle, vertical: true)
      }
    }
    .foregroundStyle(isPrimary ? LorvexDesign.Palette.card : Color.primary)
    .padding(.horizontal, title == nil ? LorvexDesign.Spacing.sm : LorvexDesign.Spacing.m)
    .padding(.vertical, LorvexDesign.Spacing.xs)
    .frame(minWidth: 28, minHeight: 28, maxHeight: .infinity)
    .background {
      // In an inactive window the generic primary shape fill fades to
      // gray while the inverted label stays bright. Keep the pair legible.
      Capsule().fill(
        isPrimary
          ? Color(nsColor: .labelColor)
          : isActive
            ? LorvexDesign.Palette.selectionFill : LorvexDesign.Palette.insetFill)
      if hovering && isEnabled {
        Capsule().fill(LorvexDesign.Palette.hoverFill)
      }
    }
    .overlay {
      if isActive || contrast == .increased {
        Capsule().strokeBorder(isActive ? LorvexDesign.Palette.accent : Color.secondary)
      }
    }
    .contentShape(Capsule())
    .onHover { hovering = $0 }
  }
}
