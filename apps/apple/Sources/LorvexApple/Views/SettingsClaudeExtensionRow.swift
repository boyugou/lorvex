import LorvexCore
import SwiftUI

/// Adds Lorvex to the Claude desktop app in one step: the button hands Claude
/// the extension Lorvex carries, and Claude asks before installing it. The
/// section shows the row only on a Mac that has the app, and looks for it: a
/// row that draws nothing never appears, so it could not look for itself.
struct SettingsClaudeExtensionRow: View {
  let client: URL
  @State private var failure: String?

  var body: some View {
    LabeledContent {
      Button(
        String(
          localized: "settings.mcp.add_client", defaultValue: "Add…", table: "Localizable",
          bundle: LorvexL10n.bundle)
      ) {
        Task { await add() }
      }
      .accessibilityLabel(
        String(
          format: String(
            localized: "settings.mcp.add_client_label", defaultValue: "Add Lorvex to %@",
            table: "Localizable", bundle: LorvexL10n.bundle),
          ClaudeExtension.clientName)
      )
      .accessibilityIdentifier("settings.mcp.addToClaude")
    } label: {
      Label {
        VStack(alignment: .leading, spacing: LorvexDesign.Spacing.xxs) {
          Text(verbatim: ClaudeExtension.clientName)
          if let failure {
            Text(verbatim: failure)
              .font(LorvexDesign.Typography.tertiaryText)
              .foregroundStyle(.secondary)
          }
        }
      } icon: {
        Image(systemName: "puzzlepiece.extension")
      }
    }
  }

  private func add() async {
    do {
      try await ClaudeExtension.open(in: client)
      failure = nil
    } catch {
      failure = error.localizedDescription
    }
  }
}
