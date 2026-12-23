import AppKit

/// The extension that connects the Claude desktop app to Lorvex.
///
/// A chat app cannot act on the setup prompt: it does not edit its own
/// configuration. Claude installs an extension file instead, after asking, so
/// Lorvex carries one (`script/build_claude_extension.py`) and hands it over.
/// The file holds a launcher that finds the installed Lorvex by itself, so the
/// connection survives the app being moved or replaced.
enum ClaudeExtension {
  static let clientName = "Claude"
  static let clientBundleIdentifier = "com.anthropic.claudefordesktop"

  static var fileURL: URL? {
    LorvexL10n.bundle.url(forResource: "Lorvex", withExtension: "mcpb")
  }

  /// The installed Claude app, or nil when this Mac has none.
  @MainActor
  static func installedClient() -> URL? {
    NSWorkspace.shared.urlForApplication(withBundleIdentifier: clientBundleIdentifier)
  }

  /// Opens the extension in Claude, which shows what it is and asks before
  /// installing it.
  @MainActor
  static func open(in client: URL) async throws {
    guard let fileURL else { throw CocoaError(.fileNoSuchFile) }
    _ = try await NSWorkspace.shared.open(
      [fileURL], withApplicationAt: client, configuration: NSWorkspace.OpenConfiguration())
  }
}
