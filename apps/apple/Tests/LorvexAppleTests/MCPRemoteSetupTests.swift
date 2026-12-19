import Foundation
import Testing

@testable import LorvexApple

@Suite("Remote assistant setup")
struct MCPRemoteSetupTests {
  let app = URL(fileURLWithPath: "/Applications/Planner's test/Lorvex.app")
  let tunnel = "tunnel_" + String(repeating: "a", count: 32)

  @Test("Copy commands only for valid identifiers. Never pass a key or overwrite a profile")
  func tunnelValidation() throws {
    let setup = MCPRemoteSetup(appURL: app, openForSync: false)
    for bad in ["", "tunnel_123", "tunnel_" + tunnel, tunnel + ";true", tunnel + "\n", "sk-sample"] {
      #expect(setup.tunnelCommands(id: bad) == nil)
    }
    #expect(MCPRemoteSetup.validTunnelID("tunnel_us01_" + String(repeating: "1", count: 32)))
    let script = try #require(setup.tunnelCommands(id: tunnel))
    #expect(script.contains("--sample sample_mcp_stdio_local"))
    #expect(script.contains("tunnel-client doctor --profile lorvex --explain &&"))
    #expect(!script.contains("--force") && !script.contains("API_KEY"))
    #expect(!script.contains("/usr/bin/open"))
    let start = MCPRemoteSetup(appURL: app, openForSync: true)
    #expect(start.tunnelCommands(id: tunnel)?.contains("/usr/bin/open -gj ") == true)
  }

  @Test("SSH uses the same arguments for diagnostics and connection, with an opt-in launch")
  func privateSSH() throws {
    let setup = MCPRemoteSetup(appURL: app, openForSync: true)
    for invalid in ["", "-V", "host name", "host;true", "$(whoami)", "abc\n", "host@server"] {
      #expect(setup.sshConfig(alias: invalid) == nil)
      #expect(setup.sshTest(alias: invalid) == nil)
    }
    let alias = "lorvex-mac.local"
    let args = try #require(setup.sshArguments(alias: alias))
    let config = try #require(setup.sshConfig(alias: alias))
    let json = try JSONSerialization.jsonObject(with: Data(config.utf8)) as? [String: Any]
    let servers = try #require(json?["mcpServers"] as? [String: [String: Any]])
    #expect(servers["lorvex"]?["args"] as? [String] == args)
    #expect(args.contains("StrictHostKeyChecking=yes") && args.contains("BatchMode=yes"))
    #expect(args.last?.contains("Planner'\\''s test") == true)
    #expect(args.last?.contains(" && exec ") == true)
    #expect(setup.sshTest(alias: alias)?.contains("get_sync_status") == true)
    #expect(
      MCPRemoteSetup(appURL: app, openForSync: false).sshArguments(alias: alias)?
        .last?.hasPrefix("exec ") == true)
  }
}
