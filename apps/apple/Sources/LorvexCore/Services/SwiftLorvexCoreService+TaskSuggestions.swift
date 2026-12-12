import Foundation
import GRDB
import LorvexDomain
import LorvexStore
import LorvexWorkflow

public struct TaskProposal: Codable, Equatable, Sendable {
  public var draft: TaskCreateDraft
  public var checklist: [String]
  public var reminders: [Date]
}

public struct TaskSuggestion: Equatable, Sendable, Identifiable {
  public let id: String
  public let reason: String
  public let offeredOn: String?
  public let revisedOn: String?
  public let proposal: TaskProposal
  public let dependencyTitles: [String]
  public var title: String { proposal.draft.title }
}

public enum TaskSuggestionDecision: Equatable, Sendable {
  case dismiss
  case accept
  case edited(TaskProposal)
}

extension SwiftLorvexCoreService {
  public func proposeTaskForMcp(
    draft: TaskCreateDraft, checklist: [String] = [], reminders: [String] = [],
    reason: String, reference: String, replacing: String? = nil
  ) async throws -> String? {
    try withWrite { db, hlc, deviceId in
      let now = Date()
      let window = try WorkflowTimezone.trailingDayWindowUtcBoundsForConn(db, now: now, spanDays: 1)
      var task = draft
      task.rawInput = nil
      // Never let the recurrence engine infer an occurrence from the day
      // the user happens to review the proposal.
      if task.recurrence != nil {
        guard let start = task.dueDate ?? task.plannedDate else {
          throw StoreError.validation("Supply the first occurrence as due_date or planned_date.")
        }
        task.dueDate = start
        if let rule = task.recurrence, rule.freq == .weekly, let days = rule.byDay, !days.isEmpty {
          var calendar = Calendar(identifier: .gregorian)
          calendar.timeZone = .gmt
          let weekday = ["SU", "MO", "TU", "WE", "TH", "FR", "SA"][calendar.component(.weekday, from: start) - 1]
          guard days.map({ $0.uppercased() }).contains(weekday) else {
            throw StoreError.validation("The first occurrence must match recurrence.byday.")
          }
        }
      }
      let instants = try reminders.map { raw -> Date in
        guard let instant = try SyncTimestamp.parse(ReminderTimeInput.canonicalInstant(db, raw: raw)),
          instant.date > now else { throw StoreError.validation("Propose only future reminders.") }
        return instant.date
      }
      let prepared = try TaskCreatePrepared.prepareTaskInsert(
        db, hlc: hlc, id: EntityID.newEntityIDString(), now: SyncTimestampFormat.formatSyncTimestamp(now),
        input: Self.taskCreateInput(task, reminders: reminders))
      task.listID = prepared.listId
      task.notes = prepared.body ?? ""
      task.tags = prepared.tags
      let proposal = TaskProposal(draft: task, checklist: checklist, reminders: instants)
      // The opaque receipt is independent of both the public audit ID
      // and the stable, potentially guessable reference. Rotate on every revision.
      let token = UUID().uuidString.lowercased()
      let result = try TaskSuggestionRepo.offer(
        db, day: window.toDay, dayStartUTC: window.startUtc,
        cutoff: WorkflowTimezone.datePlusDaysYmdForConn(db, now: now, days: -29),
        title: task.title, reason: reason, reference: reference, payload: JSONEncoder().encode(proposal),
        listID: task.listID, occurrence: prepared.dueDate ?? prepared.plannedDate,
        revisionToken: token, replacing: replacing)
      switch result {
      case .skipped: return nil
      case .retired(let id):
        try self.recordWithdrawal(db, id: id, deviceId: deviceId)
        return nil
      case .offered(let card):
        try self.writeChangelogRow(
          db, ChangelogEntry(
            operation: SyncNaming.opUpsert, entityType: EntityName.deviceState, entityId: card.id,
            summary: replacing == nil ? "Suggested a task" : "Revised a task suggestion"), deviceId: deviceId)
        return token
      }
    }
  }

  public func withdrawTaskProposalForMcp(reference: String, token: String) async throws -> Bool {
    try withWrite { db, _, deviceId in
      let cutoff = try WorkflowTimezone.datePlusDaysYmdForConn(db, now: Date(), days: -29)
      guard let id = try TaskSuggestionRepo.withdraw(db, cutoff: cutoff, reference: reference, token: token)
      else { return false }
      try self.recordWithdrawal(db, id: id, deviceId: deviceId)
      return true
    }
  }

  private func recordWithdrawal(_ db: Database, id: String, deviceId: String) throws {
    try writeChangelogRow(
      db, ChangelogEntry(
        operation: SyncNaming.opDelete, entityType: EntityName.deviceState, entityId: id,
        summary: "Withdrew a task suggestion"), deviceId: deviceId)
  }

  private static func proposal(from card: TaskSuggestionRepo.Card) throws -> TaskProposal {
    guard let payload = card.payload else {
      // Legacy cards promised Add to Today. Keep their original day.
      return TaskProposal(
        draft: TaskCreateDraft(title: card.title, plannedDate: card.offeredOn.flatMap(LorvexDateFormatters.utcMidnight)),
        checklist: [], reminders: [])
    }
    var proposal = try JSONDecoder().decode(TaskProposal.self, from: payload)
    proposal.draft.title = card.title
    return proposal
  }

  static func pendingTaskSuggestions(_ db: Database, day: String) throws -> [TaskSuggestion] {
    let cutoff = LorvexDateFormatters.ymdUTCAddingDays(day, days: -29) ?? day
    let cards = try TaskSuggestionRepo.pending(db, cutoff: cutoff)
    let drafts = cards.compactMap { card -> (TaskSuggestionRepo.Card, TaskProposal)? in
      guard let value = try? proposal(from: card) else { return nil }
      return (card, value)
    }
    let dependencies = try TaskRepo.Read.getTasksByIds(
      db, ids: drafts.flatMap { $0.1.draft.dependsOn ?? [] })
    return drafts.map { card, proposal in
      let names = (proposal.draft.dependsOn ?? []).map { dependencies[$0]?.core.title ?? "—" }
      return TaskSuggestion(
        id: card.id, reason: card.reason, offeredOn: card.offeredOn, revisedOn: card.revisedOn,
        proposal: proposal, dependencyTitles: names)
    }
  }

  public func resolveTaskSuggestion(id: String, decision: TaskSuggestionDecision) async throws -> LorvexTask? {
    try withWrite { db, hlc, deviceId in
      let day = try WorkflowTimezone.todayYmdForConn(db)
      let cutoff = LorvexDateFormatters.ymdUTCAddingDays(day, days: -29) ?? day
      guard let card = try TaskSuggestionRepo.resolve(
        db, id: id, day: day, cutoff: cutoff, accept: decision != .dismiss)
      else { return nil }
      let proposal: TaskProposal
      if case .edited(let edit) = decision {
        proposal = edit
      } else {
        proposal = try Self.proposal(from: card)
      }
      guard proposal.reminders.allSatisfy({ $0 > Date() }) else {
        throw StoreError.validation("Remove past reminders before adding this task.")
      }
      let task = try self.createTaskInTx(
        db, hlc: hlc, deviceId: deviceId, draft: proposal.draft,
        reminders: proposal.reminders.map(SyncTimestampFormat.formatSyncTimestamp))
      guard !proposal.checklist.isEmpty else { return task }
      return try self.finishTaskChecklist(
        db, hlc: hlc, deviceId: deviceId, task: task, texts: proposal.checklist)
    }
  }
}
