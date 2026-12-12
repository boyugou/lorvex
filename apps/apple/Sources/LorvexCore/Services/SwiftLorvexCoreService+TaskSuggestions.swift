import Foundation
import LorvexDomain
import LorvexStore
import LorvexWorkflow

public typealias TaskSuggestion = TaskSuggestionRepo.Card

extension SwiftLorvexCoreService {
  public func proposeTaskForMcp(title: String, reason: String, reference: String) async throws -> Bool {
    try withWrite { db, _, deviceId in
      let now = Date()
      let window = try WorkflowTimezone.trailingDayWindowUtcBoundsForConn(db, now: now, spanDays: 1)
      guard let card = try TaskSuggestionRepo.offer(
        db, day: window.toDay, dayStartUTC: window.startUtc,
        cutoff: WorkflowTimezone.datePlusDaysYmdForConn(db, now: now, days: -29),
        title: title, reason: reason, reference: reference
      ) else { return false }
      try self.writeChangelogRow(
        db, ChangelogEntry(
          operation: SyncNaming.opUpsert, entityType: EntityName.deviceState, entityId: card.id,
          summary: "Suggested a task for Today"), deviceId: deviceId)
      return true
    }
  }

  public func resolveTaskSuggestion(id: String, addToToday: Bool) async throws -> LorvexTask? {
    try withWrite { db, hlc, deviceId in
      let day = try WorkflowTimezone.todayYmdForConn(db)
      guard let card = try TaskSuggestionRepo.resolve(db, id: id, day: day, accept: addToToday)
      else { return nil }
      guard let date = LorvexDateFormatters.utcMidnight(ofDayKey: day)
      else { throw StoreError.validation("Invalid logical day.") }
      return try self.createTaskInTx(
        db, hlc: hlc, deviceId: deviceId,
        draft: TaskCreateDraft(title: card.title, plannedDate: date))
    }
  }
}
