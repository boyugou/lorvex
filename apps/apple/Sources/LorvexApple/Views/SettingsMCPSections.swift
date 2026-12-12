import AppKit
import LorvexCore
import SwiftUI

extension SettingsView {
  /// Build a connection, review changes and check recent client activity.
  var mcpSection: some View {
    Group {
      AssistantConnectionSettings()
      Section {
        Button { showingAssistantEdits = true } label: {
          Label(AssistantEditCopy.title, systemImage: "clock.arrow.circlepath")
        }
        .accessibilityIdentifier("settings.assistantEdits")
      }
      SettingsAssistantSessionsSection(loadSessions: store.core.loadAssistantSessions)
    }
  }
}

private extension AssistantAccess {
  var title: String {
    switch self {
    case .proposalsOnly:
      String(localized: "settings.mcp.drafts", defaultValue: "Suggest tasks",
        table: "Localizable", bundle: LorvexL10n.bundle)
    case .tasksAndProposals:
      String(localized: "settings.mcp.read", defaultValue: "Read tasks and suggest",
        table: "Localizable", bundle: LorvexL10n.bundle)
    case .standard:
      String(localized: "settings.mcp.full", defaultValue: "Full access",
        table: "Localizable", bundle: LorvexL10n.bundle)
    }
  }

  var explanation: String {
    switch self {
    case .proposalsOnly:
      String(localized: "settings.mcp.drafts_detail", defaultValue: "Sees local time, time zone and working hours. Can suggest new tasks without reading your tasks.",
        table: "Localizable", bundle: LorvexL10n.bundle)
    case .tasksAndProposals:
      String(localized: "settings.mcp.read_detail", defaultValue: "Can also read all tasks, including notes, to check for duplicates and suggest due dates. You approve changes.",
        table: "Localizable", bundle: LorvexL10n.bundle)
    case .standard:
      String(localized: "settings.mcp.full_detail", defaultValue: "Can read, change and delete data across Lorvex, including tasks, calendar, habits, reviews and memory.",
        table: "Localizable", bundle: LorvexL10n.bundle)
    }
  }
}

/// A draft configuration, never a switch for a running client.
struct AssistantConnectionSettings: View {
  @State var access: AssistantAccess = MCPClientSetup.defaultAccess

  var body: some View {
    let setup = MCPClientSetup.current(access: access)
    SettingsAssistantConnectSection(access: $access, setup: setup)
    SettingsMCPConnectionPanel(access: $access, setup: setup)
  }
}

/// How to point an external AI client at this app's MCP host: the setup prompt
/// the assistant applies to its own config, copied from the row's trailing
/// button, with what the helper does and whom to trust as the footer under it.
/// The JSON snippet and raw command path for manual setup are a group of their
/// own below the setup prompt (``SettingsMCPConnectionPanel``).
///
/// The group leads with the bundled helper's problem when its self-check finds
/// one, and says nothing about a working helper: the assistants listed below
/// it, with when each last used Lorvex, show that a connection works end to
/// end. The self-check hangs off the section, which always draws its controls,
/// so it runs even while no problem shows.
private struct SettingsAssistantConnectSection: View {
  @Binding var access: AssistantAccess
  let setup: MCPClientSetup
  @State private var helperStatus: MCPHelperProbeStatus = .ready
  @State private var copied = false

  var body: some View {
    Section {
      if let problem = SettingsMCPHelperProblemRow(status: helperStatus) {
        problem
      }
      VStack(alignment: .leading, spacing: LorvexDesign.Spacing.s) {
        Text(verbatim: access.title).fontWeight(.medium)
        Text(verbatim: access.explanation)
          .foregroundStyle(.secondary)
          .fixedSize(horizontal: false, vertical: true)
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      LabeledContent {
        Button {
          copy(setup.setupPrompt)
        } label: {
          SettingsCopyButtonTitle(copied: copied)
        }
        .buttonStyle(.borderedProminent)
        .accessibilityLabel(String(localized: "settings.mcp.copy_prompt", defaultValue: "Copy Setup Prompt", table: "Localizable", bundle: LorvexL10n.bundle))
        .accessibilityIdentifier("settings.mcp.copyPrompt")
      } label: {
        Label(
          String(localized: "settings.mcp.setup_prompt", defaultValue: "Setup Prompt", table: "Localizable", bundle: LorvexL10n.bundle),
          systemImage: "sparkles")
      }
    } header: {
      Text(String(
        localized: "settings.mcp.connect_section", defaultValue: "Connect an Assistant",
        table: "Localizable",
        bundle: LorvexL10n.bundle))
    } footer: {
      Text(LocalizedStringResource(
        "settings.mcp.connect_blurb",
        defaultValue:
          "Paste only into a trusted assistant. This changes the setup text only. To change or stop access, edit or remove the connection in your assistant and restart it.",
        table: "Localizable",
        bundle: LorvexL10n.bundle
      ))
    }
    .onChange(of: access) { copied = false }
    .task {
      let status = await Self.currentStatus()
      lorvexAnimated(LorvexDesign.Motion.quick) { helperStatus = status }
    }
  }

  /// The bundled helper's status. A DEBUG `--ui-preview` run is a bare binary
  /// with no app bundle to probe, so it shows an installed app's ready state.
  private static func currentStatus() async -> MCPHelperProbeStatus {
    #if DEBUG
      if LorvexUIPreview.isActive { return .ready }
    #endif
    return await MCPHelperProbe.probe()
  }

  private func copy(_ value: String) {
    NSPasteboard.general.clearContents()
    NSPasteboard.general.setString(value, forType: .string)
    copied = true
    Task { @MainActor in
      try? await Task.sleep(for: .seconds(1.4))
      copied = false
    }
  }
}

/// Which assistants have actually used Lorvex here, so the user can confirm a
/// connection works end to end rather than only that the helper can run. One
/// row per MCP client and observed access mode, most recently active first, with when it last used
/// Lorvex. The helper records a client when it connects and again while it
/// keeps calling tools; the list is device-local and never synced. The tooltip
/// carries the raw client name and version for troubleshooting.
struct SettingsAssistantSessionsSection: View {
  let loadSessions: @Sendable () async throws -> [AssistantSessionRecord]
  @State private var sessions: [AssistantSessionRecord]?
  @State private var loadError: String?
  @State private var refreshRevision = 0

  var body: some View {
    // The load hangs off the section, which always draws its header: rows only
    // exist once the load has finished.
    Section(String(
      localized: "settings.mcp.sessions_section", defaultValue: "Assistants on This Mac",
      table: "Localizable", bundle: LorvexL10n.bundle)) {
      if let loadError {
        LabeledContent {
          Button(String(localized: "common.try_again", defaultValue: "Try Again",
            table: "Localizable", bundle: LorvexL10n.bundle)) { refreshRevision += 1 }
        } label: {
          Text(verbatim: loadError)
        }
        .accessibilityIdentifier("settings.mcp.sessionsError")
      }
      if let sessions, sessions.isEmpty, loadError == nil {
        Text(LocalizedStringResource(
          "settings.mcp.sessions_empty",
          defaultValue: "No assistant has used Lorvex on this Mac yet.",
          table: "Localizable", bundle: LorvexL10n.bundle))
          .font(LorvexDesign.Typography.tertiaryText)
          .foregroundStyle(.secondary)
          .accessibilityIdentifier("settings.mcp.sessionsEmpty")
      } else if let sessions {
        ForEach(sessions) { session in
          LabeledContent(session.displayName) {
            VStack(alignment: .trailing) {
              if let access = session.access {
                Text(verbatim: access.title)
              }
              Text(lastUsed(session))
                .foregroundStyle(.secondary)
            }
          }
          .help(Text(verbatim: [session.clientName, session.clientVersion].compactMap { $0 }
            .joined(separator: " ")))
          .accessibilityElement(children: .ignore)
          .accessibilityLabel(Text(verbatim: session.displayName))
          .accessibilityValue(Text(verbatim: [session.access?.title, lastUsed(session)].compactMap { $0 }.joined(separator: ", ")))
          .accessibilityIdentifier("settings.mcp.session")
        }
      }
    }
    .task(id: refreshRevision) {
      await AssistantSessionChanges.observe {
        do {
          let records = try await loadSessions()
          guard !Task.isCancelled else { return }
          sessions = records
          loadError = nil
        } catch {
          guard !Task.isCancelled else { return }
          loadError = UserFacingError.message(for: UserFacingError.classify(error), copy: .standard)
        }
      }
    }
    .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
      refreshRevision += 1
    }
  }

  private func lastUsed(_ session: AssistantSessionRecord) -> String {
    // A preview run pins its clock, so the seeded sessions read the same in
    // every capture.
    let now = LorvexPreviewClock.now(in: Calendar.current)
    let relative = LorvexDateFormatters.relative(session.lastActiveAt, to: now)
    return String(
      format: String(
        localized: "settings.mcp.session_last_used", defaultValue: "Last used %@",
        table: "Localizable", bundle: LorvexL10n.bundle),
      relative)
  }
}

/// Manual setup for clients that take a JSON config or a command path, folded
/// behind "Advanced" in a group at the end of the Assistant pane: the snippet,
/// selectable, with its two copy buttons at the trailing edge of the line
/// above it.
private struct SettingsMCPConnectionPanel: View {
  @Binding var access: AssistantAccess
  let setup: MCPClientSetup
  @State private var advancedExpanded = false
  @State private var copiedKind: String?

  var body: some View {
    Section {
      SettingsAdvancedDisclosureButton(
        isExpanded: $advancedExpanded,
        accessibilityIdentifier: "settings.mcp.advancedToggle")

      if advancedExpanded {
        ViewThatFits(in: .horizontal) {
          accessPicker.pickerStyle(.segmented).fixedSize(horizontal: true, vertical: false)
          // A radio group emits one view per option. Keep the fallback
          // together so ViewThatFits cannot choose only its last row.
          VStack { accessPicker.pickerStyle(.radioGroup) }
        }

        LabeledContent {
          HStack(spacing: LorvexDesign.Spacing.s) {
            if setup.access == .standard {
              Button {
                copy(setup.commandPath, kind: "command")
              } label: {
                SettingsCopyButtonTitle(
                  title: String(localized: "settings.mcp.copy_command", defaultValue: "Copy Command Path", table: "Localizable", bundle: LorvexL10n.bundle),
                  copied: copiedKind == "command")
              }
              .accessibilityIdentifier("settings.mcp.copyCommand")
            }

            Button {
              copy(setup.jsonSnippet, kind: "config")
            } label: {
              SettingsCopyButtonTitle(
                title: String(localized: "settings.mcp.copy_config", defaultValue: "Copy Config", table: "Localizable", bundle: LorvexL10n.bundle),
                copied: copiedKind == "config")
            }
            .accessibilityIdentifier("settings.mcp.copyConfig")
          }
        } label: {
          Text(LocalizedStringResource("settings.mcp.manual_label", defaultValue: "Manual Setup", table: "Localizable", bundle: LorvexL10n.bundle))
        }

        Text(setup.jsonSnippet)
          .font(LorvexDesign.Typography.tertiaryText.monospaced())
          .textSelection(.enabled)
          .foregroundStyle(.secondary)
          .frame(maxWidth: .infinity, alignment: .leading)
          .padding(.horizontal, LorvexDesign.Spacing.s)
          .padding(.vertical, LorvexDesign.Spacing.xs)
          .background(LorvexDesign.Palette.insetFill, in: RoundedRectangle(cornerRadius: LorvexDesign.Radius.s))
          .accessibilityIdentifier("settings.mcp.configSnippet")
      }
    }
    .onChange(of: setup.access) { copiedKind = nil }
  }

  private var accessPicker: some View {
    Picker(String(localized: "settings.mcp.setup_prompt", defaultValue: "Setup Prompt",
      table: "Localizable", bundle: LorvexL10n.bundle), selection: $access) {
      Text(verbatim: AssistantAccess.standard.title).tag(AssistantAccess.standard)
      Text(verbatim: AssistantAccess.proposalsOnly.title).tag(AssistantAccess.proposalsOnly)
      Text(verbatim: AssistantAccess.tasksAndProposals.title).tag(AssistantAccess.tasksAndProposals)
    }
    .labelsHidden()
    .accessibilityIdentifier("settings.mcp.access")
  }

  private func copy(_ value: String, kind: String) {
    NSPasteboard.general.clearContents()
    NSPasteboard.general.setString(value, forType: .string)
    copiedKind = kind
    Task { @MainActor in
      try? await Task.sleep(for: .seconds(1.4))
      if copiedKind == kind {
        copiedKind = nil
      }
    }
  }
}

/// What is wrong with the bundled MCP helper and how to recover, in a warning
/// row. It exists only for a failed self-check: `init(status:)` returns nil for
/// a ready helper, since a working connection needs no row of its own.
private struct SettingsMCPHelperProblemRow: View {
  let title: LocalizedStringResource
  let detail: LocalizedStringResource

  init?(status: MCPHelperProbeStatus) {
    switch status {
    case .ready:
      return nil
    case .helperMissing:
      title = LocalizedStringResource("settings.mcp.helper_missing_title", defaultValue: "Assistant helper missing", table: "Localizable", bundle: LorvexL10n.bundle)
      detail = LocalizedStringResource(
        "settings.mcp.helper_missing_detail",
        defaultValue:
          "Lorvex can’t find its built-in MCP helper. Reinstall Lorvex from the original download to restore it.",
        table: "Localizable",
        bundle: LorvexL10n.bundle
      )
    case .helperNotExecutable:
      title = LocalizedStringResource("settings.mcp.helper_blocked_title", defaultValue: "Assistant helper can’t run", table: "Localizable", bundle: LorvexL10n.bundle)
      detail = LocalizedStringResource(
        "settings.mcp.helper_blocked_detail",
        defaultValue:
          "Lorvex’s built-in MCP helper isn’t executable. Reinstall Lorvex from the original download, or remove it from quarantine, to restore the connection.",
        table: "Localizable",
        bundle: LorvexL10n.bundle
      )
    case .runtimeFailed:
      title = LocalizedStringResource("settings.mcp.helper_runtime_failed_title", defaultValue: "Assistant helper self-check failed", table: "Localizable", bundle: LorvexL10n.bundle)
      detail = LocalizedStringResource(
        "settings.mcp.helper_runtime_failed_detail",
        defaultValue:
          "Lorvex found the helper, but it could not start with the current storage settings. Reconnect Lorvex in Settings > Assistant or reinstall the app.",
        table: "Localizable",
        bundle: LorvexL10n.bundle
      )
    }
  }

  // The warning color marks the icon only, so the title reads as a statement
  // rather than as a link.
  var body: some View {
    Label {
      VStack(alignment: .leading, spacing: LorvexDesign.Spacing.xxs) {
        Text(title)
          .font(LorvexDesign.Typography.primaryEmphasis)
        Text(detail)
          .font(LorvexDesign.Typography.tertiaryText)
          .foregroundStyle(.secondary)
          .fixedSize(horizontal: false, vertical: true)
      }
    } icon: {
      Image(systemName: "exclamationmark.triangle.fill")
        .symbolRenderingMode(.hierarchical)
        .foregroundStyle(LorvexDesign.Palette.warning)
    }
    .accessibilityElement(children: .combine)
    .accessibilityIdentifier("settings.mcp.helperProblem")
  }
}
