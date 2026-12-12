import LorvexCore
import MCP

extension ToolRegistry {
  func proposeTaskResult(arguments: [String: Value]) async throws -> CallTool.Result {
    guard let title = try StrictScalarArguments.optionalString(arguments["title"], field: "title"),
      let reason = try StrictScalarArguments.optionalString(arguments["reason"], field: "reason"),
      let reference = try StrictScalarArguments.optionalString(arguments["reference"], field: "reference")
    else {
      return Self.errorResult(
        code: "validation", message: "title, reason and reference are required.", toolName: "propose_task")
    }
    let offered = try await coreBridge.mcpMutations.proposeTaskForMcp(
      title: title, reason: reason, reference: reference)
    return successResult(
      text: offered ? "Suggested on this Mac. No task created." : "Skipped. Do not retry.",
      value: .object(["offered": .bool(offered)]))
  }
}
