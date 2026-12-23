import LorvexCore
import MCP

extension CoreBridgeClient {
  /// `result` with a `list_name` beside every `list_id` in it, so an assistant
  /// reads which list a task is in without a `get_lists` call. A list that is
  /// gone, or a read that fails, leaves the id alone.
  func namingLists(in result: CallTool.Result) async -> CallTool.Result {
    guard let structured = result.structuredContent else { return result }
    let ids = Self.listIDs(in: structured)
    guard !ids.isEmpty else { return result }
    var names = Self.names(in: try? await service.loadLists())
    if !ids.isSubset(of: names.keys) {
      names.merge(Self.names(in: try? await service.loadArchivedLists())) { active, _ in active }
    }
    let named: Value? = Self.naming(structured, names: names)
    return CallTool.Result(
      content: result.content, structuredContent: named, isError: result.isError, _meta: result._meta)
  }

  private static func names(in catalog: ListCatalogSnapshot?) -> [String: String] {
    Dictionary((catalog?.lists ?? []).map { ($0.id, $0.name) }) { first, _ in first }
  }

  private static func listIDs(in value: Value) -> Set<String> {
    switch value {
    case .object(let fields):
      var ids = fields.values.reduce(into: Set<String>()) { $0.formUnion(listIDs(in: $1)) }
      if case .string(let id)? = fields["list_id"] { ids.insert(id) }
      return ids
    case .array(let values):
      return values.reduce(into: []) { $0.formUnion(listIDs(in: $1)) }
    default:
      return []
    }
  }

  private static func naming(_ value: Value, names: [String: String]) -> Value {
    switch value {
    case .object(let fields):
      var named = fields.mapValues { naming($0, names: names) }
      if case .string(let id)? = fields["list_id"], let name = names[id] {
        named["list_name"] = .string(SecurityFencing.fence(name))
      }
      return .object(named)
    case .array(let values):
      return .array(values.map { naming($0, names: names) })
    default:
      return value
    }
  }
}
