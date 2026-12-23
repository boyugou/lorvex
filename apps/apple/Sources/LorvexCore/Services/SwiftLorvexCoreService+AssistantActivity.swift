import LorvexStore

extension SwiftLorvexCoreService {
  public func loadAssistantActivity(limit: Int) async throws -> AssistantActivityPage {
    let limit = min(max(limit, 1), 1_000)
    let rows = try read { db in try AiChangelogQueryRepo.listActivity(db, limit: limit + 1) }
    return AssistantActivityPage(
      entries: rows.prefix(limit).compactMap(AssistantActivity.init), hasEarlier: rows.count > limit)
  }
}
