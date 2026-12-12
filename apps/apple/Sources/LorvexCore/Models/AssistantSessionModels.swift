import Foundation

/// Launch policy of a single local MCP helper. The setup prompt and the
/// host share this list so verification and dispatch cannot drift apart.
public enum AssistantAccess: String, Sendable, CaseIterable {
  case proposalsOnly = "proposals-only"
  case tasksAndProposals = "tasks-and-proposals"
  case standard

  public var allowedTools: [String]? {
    let offers = ["get_session_context", "propose_task", "withdraw_task_proposal"]
    switch self {
    case .proposalsOnly: return offers
    case .tasksAndProposals:
      return offers + ["get_task", "list_tasks", "search_tasks", "propose_task_deadline"]
    case .standard: return nil
    }
  }
}

/// An MCP client that has used this Mac's Lorvex helper, as Settings shows it.
///
/// The helper records the identity each client sends in its `initialize`
/// request and refreshes the time while the client works, so this answers
/// "is my assistant actually connected?" rather than only "can the helper run?".
public struct AssistantSessionRecord: Equatable, Sendable, Identifiable {
  /// `clientInfo.name`, the client's stable identifier, such as `claude-code`.
  public var clientName: String
  /// `clientInfo.title`, when the client sends one.
  public var clientTitle: String?
  /// `clientInfo.version`, when known.
  public var clientVersion: String?
  /// When the client last started a session or called a tool.
  public var lastActiveAt: Date

  public let access: AssistantAccess?
  public var id: String { (access?.rawValue ?? "") + ":" + clientName }

  public init(clientName: String, clientTitle: String?, clientVersion: String?, lastActiveAt: Date,
    access: AssistantAccess? = nil
  ) {
    self.access = access
    self.clientName = clientName
    self.clientTitle = clientTitle
    self.clientVersion = clientVersion
    self.lastActiveAt = lastActiveAt
  }

  /// The product name to show: a curated name for common clients (Claude
  /// Desktop identifies itself only as `claude-ai`), otherwise the client's own
  /// title, otherwise its identifier.
  public var displayName: String {
    Self.knownClientNames[clientName] ?? clientTitle ?? clientName
  }

  /// Display names for clients whose identifier is not a product name.
  static let knownClientNames: [String: String] = [
    "claude-ai": "Claude Desktop",
    "claude-code": "Claude Code",
    "codex-mcp-client": "Codex",
    "cursor-vscode": "Cursor",
  ]
}
