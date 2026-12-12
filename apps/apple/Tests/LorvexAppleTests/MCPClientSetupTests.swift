import Foundation
import Testing

@testable import LorvexMCPHost
@testable import LorvexApple
@testable import LorvexCore

@Test
func mcpClientSetupSnippetOmitsEnvForManagedDatabase() throws {
  let setup = MCPClientSetup(
    serverName: "lorvex-apple",
    commandPath: "/Applications/Lorvex.app/Contents/Helpers/LorvexMCPHost"
  )

  let root = try JSONSerialization.jsonObject(with: Data(setup.jsonSnippet.utf8)) as? [String: Any]
  let entry = (root?["mcpServers"] as? [String: Any])?["lorvex-apple"] as? [String: Any]
  #expect(entry?["command"] as? String == "/Applications/Lorvex.app/Contents/Helpers/LorvexMCPHost")
  #expect(entry?["type"] as? String == "stdio")
  #expect((entry?["args"] as? [Any])?.isEmpty == true)
  // The managed App Group store needs no override, so the config never carries env.
  #expect(entry?["env"] == nil)

  #expect(setup.setupPrompt.contains("/Applications/Lorvex.app/Contents/Helpers/LorvexMCPHost"))
  #expect(setup.setupPrompt.contains("lorvex-apple"))
  #expect(!setup.setupPrompt.contains("LORVEX_APPLE_DB_PATH"))
  #expect(!setup.setupPrompt.contains("Copy Config"))
  #expect(setup.setupPrompt.contains("get_preference"))
  #expect(setup.setupPrompt.contains(#"{"key":"setup_completed"}"#))
  #expect(!setup.setupPrompt.contains("get_overview"))
}

@Test
func mcpClientSetupCurrentTargetsBundledHelperWithNoEnv() throws {
  let setup = MCPClientSetup.current()

  #expect(setup.serverName == LorvexProductMetadata.mcpServerName)
  #expect(setup.commandPath == MCPHelperProbe.helperURL().path)

  let root = try JSONSerialization.jsonObject(with: Data(setup.jsonSnippet.utf8)) as? [String: Any]
  let entry = (root?["mcpServers"] as? [String: Any])?[LorvexProductMetadata.mcpServerName]
    as? [String: Any]
  #expect(entry?["env"] == nil)
}

@Test
func mcpClientSetupRestrictedModesMatchHost() throws {
  for access in [AssistantAccess.proposalsOnly, .tasksAndProposals] {
    let setup = MCPClientSetup.current(access: access)
    let root = try JSONSerialization.jsonObject(with: Data(setup.jsonSnippet.utf8)) as? [String: Any]
    let servers = try #require(root?["mcpServers"] as? [String: [String: Any]])
    let entry = try #require(servers[setup.serverName])
    let args = try #require(entry["args"] as? [String])
    let env = try #require(entry["env"] as? [String: String])
    #expect(try MCPAccess(environment: env, arguments: args) == access)
    #expect(try MCPAccess(environment: env) == access)
    #expect(try MCPAccess(environment: [:], arguments: args) == access)
    #expect(setup.setupPrompt.contains(setup.jsonSnippet))
    #expect(!setup.setupPrompt.contains("get_preference"))
    #expect(setup.setupPrompt.contains(access.catalog.map(\.name).sorted().joined(separator: ", ")))
  }
}

@Test @MainActor
func freshAssistantSetupOffersAllToolsWithoutChangingClientApprovalRules() throws {
  let selection = AssistantConnectionSettings().access
  let setup = MCPClientSetup.current(access: selection)
  #expect(selection == .standard)
  #expect(setup == MCPClientSetup.current())
  #expect(setup.access.allowedTools == nil)
  #expect(setup.setupPrompt.contains("tool approvals and restrictions unchanged"))
  #expect(setup.setupPrompt.contains("ask before replacing"))
  #expect(!setup.jsonSnippet.contains("approval_mode"))
  #expect(!setup.jsonSnippet.contains("LORVEX_MCP_ACCESS"))
  #expect(MCPClientSetup.current(access: .tasksAndProposals).setupPrompt.contains("task reads and suggestions"))
}
