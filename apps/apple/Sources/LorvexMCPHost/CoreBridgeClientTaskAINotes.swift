import MCP
import LorvexCore

extension CoreBridgeClient {
  func setTaskAINotes(taskID: String, notes: String) async throws -> Value {
    Self.writtenTaskValue(try await service.setTaskAINotes(taskID: taskID, notes: notes))
  }
}
