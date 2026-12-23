import Foundation
import LorvexCore
import LorvexDomain
import MCP

extension CoreBridgeClient {
  /// The task a write returns, single or batch: what the task says after the
  /// write (``TaskValueOptions/said``). `get_task` reads every field.
  static func writtenTaskValue(_ task: LorvexTask) -> Value {
    taskValue(from: task, options: .said)
  }

  static func writtenTaskValues(_ tasks: [LorvexTask]) -> Value {
    .array(tasks.map(writtenTaskValue))
  }

  /// A task a create tool returns: the written shape, with the unfinished tasks
  /// that say nearly the same in `similar_tasks` when there are any.
  static func createdTaskValue(_ task: LorvexTask, similar: [SimilarTask]) -> Value {
    let value = writtenTaskValue(task)
    guard !similar.isEmpty, case .object(var fields) = value else { return value }
    fields["similar_tasks"] = .array(
      similar.map { task in
        .object([
          "id": .string(task.id), "title": .string(task.title), "status": .string(task.status),
          "list_id": .string(task.listID),
        ])
      })
    return .object(fields)
  }
}
