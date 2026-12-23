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

  /// What the review of an edit compares (`previewAssistantEdit(id:)`).
  private static let comparedChanges: [EntityKind: AiChangelogComparison] = [
    .task: .init(keys: undoableTaskFields.flatMap(\.keys) + ["list_id"]),
    .calendarEvent: .init(keys: reviewedEventFields.flatMap(\.keys), empty: seriesKeys),
  ]
}
