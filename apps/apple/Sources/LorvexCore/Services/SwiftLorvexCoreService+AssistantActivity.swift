import Foundation
import GRDB
import LorvexDomain
import LorvexStore

extension SwiftLorvexCoreService {
  public func loadAssistantActivity(limit: Int) async throws -> AssistantActivityPage {
    let limit = max(limit, 1)
    let rows = try read { db in
      try AiChangelogQueryRepo.listActivity(db, limit: limit + 1, comparing: Self.comparedChanges)
    }
    return AssistantActivityPage(
      entries: rows.prefix(limit).compactMap(AssistantActivity.init), hasEarlier: rows.count > limit)
  }

  public func tasksBeforeAssistantFinished(_ finishIDs: [String]) async throws -> [LorvexTask] {
    try read { db in
      try String.fetchAll(
        db,
        sql: """
          SELECT ac.before_json FROM ai_changelog ac JOIN tasks t ON t.id = ac.entity_id
          WHERE ac.id IN (SELECT value FROM json_each(?)) AND ac.entity_type = ?
            AND ac.initiated_by = ? AND ac.operation IN ('complete', 'cancel')
            AND ac.before_json IS NOT NULL AND json_extract(ac.before_json, '$._lorvex_truncated') IS NULL
            AND t.status = json_extract(ac.after_json, '$.status')
            AND t.completed_at IS json_extract(ac.after_json, '$.completed_at')
          """,
        arguments: [
          String(decoding: try JSONEncoder().encode(finishIDs), as: UTF8.self), EntityName.task,
          ChangelogInitiator.assistant,
        ]
      ).compactMap(JSONValue.parse).map(SwiftLorvexTaskDeserializers.task)
    }
  }

  /// What the review of an edit compares (`previewAssistantEdit(id:)`).
  private static let comparedChanges: [EntityKind: AiChangelogComparison] = [
    .task: .init(keys: undoableTaskFields.flatMap(\.keys)),
    .calendarEvent: .init(
      keys: reviewedEventFields.flatMap(\.keys), empty: partOfSeriesKeys,
      fixed: .init(having: "recurrence", keys: seriesGridKeys)),
    .list: .init(keys: undoableListFields.flatMap(\.keys)),
    .habit: .init(keys: undoableHabitFields.flatMap(\.keys)),
    .memory: .init(keys: undoableMemoryFields.flatMap(\.keys)),
  ]
}
