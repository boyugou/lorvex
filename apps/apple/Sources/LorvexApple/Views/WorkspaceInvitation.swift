import LorvexCore
import SwiftUI

/// An unused workspace has room to explain its first action. Filtered,
/// failed and loading states keep their own recovery controls.
struct WorkspaceInvitation: View {
  let minutes: Int
  let context: String
  let line: String
  let actionTitle: String
  let symbol: String
  let identifier: String
  let action: () -> Void

  var body: some View {
    VStack(spacing: LorvexDesign.Spacing.l) {
      LorvexDayLandscape(minutes: minutes)
        .frame(width: 162, height: 62)
        .accessibilityHidden(true)
      VStack(spacing: LorvexDesign.Spacing.s) {
        Text(context)
          .font(LorvexDesign.Typography.secondaryText.weight(.medium))
          .foregroundStyle(.secondary)
        Text(line, serifVoice: .pageSentence)
          .fixedSize(horizontal: false, vertical: true)
          .accessibilityAddTraits(.isHeader)
      }
      Button(action: action) {
        Label(actionTitle, systemImage: symbol)
      }
      .buttonStyle(LorvexWorkButtonStyle())
      .accessibilityIdentifier(identifier)
    }
    .multilineTextAlignment(.center)
    .frame(maxWidth: 460)
    .padding(LorvexDesign.Spacing.xl)
    .frame(maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
    .accessibilityElement(children: .contain)
    .accessibilityIdentifier("lorvex.emptyState.panel")
  }
}
