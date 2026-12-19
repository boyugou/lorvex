import Foundation

/// Generate only. The app never starts SSH, changes login settings, opens a
/// listener or sees a tunnel credential. The owner runs these outside the app.
struct MCPRemoteSetup {
  let appURL: URL
  let openForSync: Bool

  private var executable: String { MCPHelperProbe.helperURL(bundleURL: appURL).path }

  /// OpenSSH passes the remote command to the user's shell. The tunnel CLI
  /// parses a command string too, before launching it without a shell.
  private func quoted(_ value: String) -> String {
    "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
  }

  private var launch: String {
    openForSync ? "/usr/bin/open -gj " + quoted(appURL.path) + " && " : ""
  }

  static func validAlias(_ value: String) -> Bool {
    value.wholeMatch(of: /[A-Za-z0-9][A-Za-z0-9._-]{0,252}/) != nil
  }

  static func validTunnelID(_ value: String) -> Bool {
    value.wholeMatch(of: /tunnel_([a-z0-9]{4}_)?[a-z0-9]{32}/) != nil
  }

  func sshArguments(alias: String) -> [String]? {
    guard Self.validAlias(alias) else { return nil }
    return [
      "-T", "-o", "BatchMode=yes", "-o", "StrictHostKeyChecking=yes",
      "-o", "ClearAllForwardings=yes", "-o", "ForwardAgent=no", "-o", "ConnectTimeout=10",
      alias, launch + "exec " + quoted(executable),
    ]
  }

  func sshConfig(alias: String) -> String? {
    guard let args = sshArguments(alias: alias) else { return nil }
    let config = [
      "mcpServers": [
        "lorvex": [
          "type": "stdio", "command": "/usr/bin/ssh", "args": args,
        ] as [String: Any]
      ]
    ]
    guard
      let bytes = try? JSONSerialization.data(
        withJSONObject: config, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
    else { return nil }
    return String(decoding: bytes, as: UTF8.self)
  }

  /// Copy a read-only protocol check for the client machine. Never interpret
  /// the server output as shell input.
  func sshTest(alias: String) -> String? {
    guard let args = sshArguments(alias: alias) else { return nil }
    return """
      /usr/bin/ssh \(args.map(quoted).joined(separator: " ")) <<'LORVEX_CHECK'
      {"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-11-25","capabilities":{},"clientInfo":{"name":"Lorvex check","version":"1"}}}
      {"jsonrpc":"2.0","method":"notifications/initialized"}
      {"jsonrpc":"2.0","id":2,"method":"tools/call","params":{"name":"get_sync_status","arguments":{}}}
      LORVEX_CHECK
      """
  }

  /// Do not overwrite an existing profile or start serving after a failed
  /// setup. The operator supplies CONTROL_PLANE_API_KEY outside Lorvex.
  func tunnelCommands(id: String) -> String? {
    guard Self.validTunnelID(id) else { return nil }
    // Keep the launch in the saved profile so a later run also honors the
    // option. Paths are positional arguments, never interpolated shell code.
    let command =
      openForSync
      ? ["/bin/sh", "-c", #"/usr/bin/open -gj "$1" && exec "$2""#, "lorvex", appURL.path, executable]
        .map(quoted).joined(separator: " ")
      : quoted(executable)
    return """
      tunnel-client init --sample sample_mcp_stdio_local --profile lorvex --tunnel-id \(id) --mcp-command \(quoted(command)) &&
      tunnel-client doctor --profile lorvex --explain &&
      tunnel-client run --profile lorvex
      """
  }
}
