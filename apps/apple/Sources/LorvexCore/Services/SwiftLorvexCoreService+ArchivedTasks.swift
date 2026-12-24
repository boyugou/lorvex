import Foundation
import GRDB
import LorvexDomain

/// A task in the Trash. An assistant put it there, and no list of tasks shows it.
struct LorvexArchivedTask: Identifiable, Equatable, Sendable {
  let id: LorvexTask.ID
  let title: String
  let archivedAt: Date?
}

extension SwiftLorvexCoreService {
  func archivedTasks() async throws -> [LorvexArchivedTask] {
    try read { db in
      try Row.fetchAll(
        db,
        sql: """
          SELECT id, title, archived_at FROM tasks WHERE archived_at IS NOT NULL
          ORDER BY archived_at DESC, id
          """
      ).map { row in
        LorvexArchivedTask(
          id: row["id"], title: row["title"],
          archivedAt: TaskReminderDateTime.instant(from: row["archived_at"] as String))
      }
    }
  }
}
