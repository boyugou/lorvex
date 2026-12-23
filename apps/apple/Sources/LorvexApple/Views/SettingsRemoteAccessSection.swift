import AppKit
import LorvexCloudSync
import LorvexCore
import SwiftUI

/// Remotes reuse the owner's own Mac and assistant. No credentials, profile
/// identifiers or access switches are persisted by Settings.
struct SettingsRemoteAccessSection: View {
  let report: CloudSyncStatusReport
  let queue: SyncStatusSnapshot?
  @State private var useSSH: Bool = {
    #if DEBUG
      LorvexUIPreview.isActive && CommandLine.arguments.contains("-uiPreviewRemoteSSH")
    #else
      false
    #endif
  }()
  @State private var alias = ""
  @State private var tunnelID = ""
  @State private var openForSync = false
  @State private var copied: String?
  @State private var expanded: Bool = {
    #if DEBUG
      LorvexUIPreview.isActive && CommandLine.arguments.contains("-uiPreviewRemoteSetup")
    #else
      false
    #endif
  }()

  private var setup: MCPRemoteSetup {
    MCPRemoteSetup(appURL: Bundle.main.bundleURL, openForSync: openForSync)
  }

  private var guide: String {
    LorvexWebLinks.assistantGuide()
  }

  var body: some View {
    Section {
      SettingsAdvancedDisclosureButton(
        isExpanded: $expanded,
        title: LocalizedStringResource(
          "settings.mcp.remote_title", defaultValue: "Remote Access", table: "Localizable", bundle: LorvexL10n.bundle),
        systemImage: "network",
        accessibilityIdentifier: "settings.mcp.remote")
      if expanded { remoteOptions }
    } footer: {
      FormFooter {
        if expanded {
          Text(
            String(
              localized: "settings.mcp.remote_warning",
              defaultValue:
                "Keep this Mac awake and Lorvex open for iCloud sync. Only connect trusted assistants. They can read, change and delete your data.",
              table: "Localizable", bundle: LorvexL10n.bundle)
          )
          .fixedSize(horizontal: false, vertical: true)
        }
      }
    }
  }

  @ViewBuilder private var remoteOptions: some View {
    let section = useSSH ? "#ssh-over-a-private-network" : "#openai-secure-mcp-tunnel"
    if let url = URL(string: guide + section), let phone = URL(string: guide + "#phone") {
      LabeledContent {
        Link(
          String(
            localized: "settings.mcp.remote_guide", defaultValue: "Setup Guide",
            table: "Localizable", bundle: LorvexL10n.bundle), destination: url)
      } label: {
        Link(
          String(
            localized: "settings.mcp.remote_phone", defaultValue: "Control from Your Phone",
            table: "Localizable", bundle: LorvexL10n.bundle), destination: phone)
      }
    }
    LabeledContent(CloudSyncMode.localizedSettingsStatusTitle, value: syncLabel)
    Toggle(
      String(
        localized: "settings.mcp.remote_start",
        defaultValue: "Open Lorvex in the background on connection",
        table: "Localizable", bundle: LorvexL10n.bundle), isOn: $openForSync)
    Picker(selection: $useSSH) {
      Text(verbatim: "OpenAI Tunnel").tag(false)
      Text(verbatim: "SSH · Tailscale").tag(true)
    } label: {
      Text(
        String(
          localized: "settings.mcp.remote_title", defaultValue: "Remote Access",
          table: "Localizable", bundle: LorvexL10n.bundle))
    }
    .labelsHidden()
    .pickerStyle(.segmented)
    .padding(.vertical, LorvexDesign.Spacing.xs)
    if useSSH {
      HStack {
        TextField(
          String(
            localized: "settings.mcp.remote_host", defaultValue: "SSH host alias",
            table: "Localizable", bundle: LorvexL10n.bundle), text: $alias,
          prompt: Text(verbatim: "lorvex-mac")
        )
        .accessibilityIdentifier("settings.mcp.sshAlias")
        copyButton(
          "config", setup.sshConfig(alias: alias),
          String(
            localized: "settings.mcp.copy_config", defaultValue: "Copy Config",
            table: "Localizable", bundle: LorvexL10n.bundle))
      }
      LabeledContent {
        copyButton("test", setup.sshTest(alias: alias), commandsLabel)
      } label: {
        Text(
          String(
            localized: "settings.mcp.remote_verify", defaultValue: "Test Connection",
            table: "Localizable", bundle: LorvexL10n.bundle))
      }
    } else {
      HStack {
        let title = String(
          localized: "settings.mcp.remote_tunnel", defaultValue: "Tunnel ID",
          table: "Localizable", bundle: LorvexL10n.bundle)
        if let platform = URL(string: "https://platform.openai.com/settings/organization/tunnels") {
          Link(destination: platform) {
            Label(title, systemImage: "arrow.up.forward.square")
          }
        }
        TextField(title, text: $tunnelID, prompt: Text(verbatim: "tunnel_…"))
          .labelsHidden()
          .accessibilityIdentifier("settings.mcp.tunnelID")
        copyButton("tunnel", setup.tunnelCommands(id: tunnelID), commandsLabel)
      }
    }
  }

  private var commandsLabel: String {
    String(
      localized: "settings.mcp.remote_commands", defaultValue: "Copy Commands",
      table: "Localizable", bundle: LorvexL10n.bundle)
  }

  private var syncLabel: String {
    if let problem = queue?.incomingChangeWarning ?? report.localizedSettingsSummary {
      return problem
    }
    switch report.activity(for: queue) {
    case .waiting:
      return String(
        localized: "settings.sync.status.waiting", defaultValue: "Waiting to sync",
        table: "Localizable", bundle: LorvexL10n.bundle)
    case .checking:
      return String(
        localized: "settings.sync.status.checking", defaultValue: "Checking…",
        table: "Localizable", bundle: LorvexL10n.bundle)
    case .syncing:
      return String(
        localized: "settings.sync.status.syncing", defaultValue: "Syncing…",
        table: "Localizable", bundle: LorvexL10n.bundle)
    case .upToDate, .disabled: return report.mode.localizedSettingsTitle
    }
  }

  private func copyButton(_ name: String, _ text: String?, _ title: String) -> some View {
    Button {
      guard let text else { return }
      NSPasteboard.general.clearContents()
      if NSPasteboard.general.setString(text, forType: .string) { copied = name }
    } label: {
      SettingsCopyButtonTitle(title: title, copied: copied == name)
    }
    .disabled(text == nil)
    .accessibilityIdentifier("settings.mcp.remote.\(name)")
    .task(id: copied) {
      guard copied == name else { return }
      try? await Task.sleep(for: .seconds(1.4))
      if !Task.isCancelled { copied = nil }
    }
  }
}
