import GRDB
import LorvexDomain
import LorvexStore

/// The unfinished tasks whose titles say nearly the same as a new task's
/// (``TaskTitleSimilarity``), for an assistant that has just written it down.
public struct SimilarTasks {
  public static let limit = 3

  private let candidates: [(task: SimilarTask, words: [String])]

  /// Reads every unfinished task once, so a batch compares all its rows with
  /// one read. `created` holds the ids of the tasks the call created.
  public init(_ db: Database, excluding created: Set<String>) throws {
    let rows = try Row.fetchAll(
      db,
      sql: """
        SELECT id, title, status, list_id
        FROM tasks
        WHERE archived_at IS NULL AND status IN (\(StatusName.activeStatusSqlList))
        ORDER BY created_at DESC, id ASC
        """)
    candidates = rows.compactMap { row in
      let task = SimilarTask(id: row[0], title: row[1], status: row[2], listID: row[3])
      return created.contains(task.id) ? nil : (task, TaskTitleSimilarity.words(task.title))
    }
  }

  /// At most ``limit`` tasks, the newest first.
  public func matches(_ title: String) -> [SimilarTask] {
    let words = TaskTitleSimilarity.words(title)
    return Array(
      candidates.lazy.filter { TaskTitleSimilarity.matches(words, $0.words) }.map(\.task)
        .prefix(Self.limit))
  }
}
