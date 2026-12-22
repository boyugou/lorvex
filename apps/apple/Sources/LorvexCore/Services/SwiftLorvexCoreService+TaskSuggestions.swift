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

public typealias TaskSuggestionMatch = TaskSuggestionRepo.Match
public typealias TaskDeadlineChange = TaskSuggestionRepo.Deadline

public struct TaskSuggestion: Equatable, Sendable, Identifiable {
  public let id: String
  /// Stable over replacements. Never use this as a decision or a revision token.
  public let reviewID: String
  public let reason: String
  public let offeredOn: String?
  public let revisedOn: String?
  public enum Action: Equatable, Sendable {
    case create(TaskProposal)
    case deadline(TaskSuggestionRepo.Deadline)
  }
  public let action: Action
  public fileprivate(set) var dependencyTitles: [String]
  public let title: String
  public let listID: String?
  public let match: TaskSuggestionMatch?
  public var proposal: TaskProposal? {
    if case .create(let draft) = action { return draft }
    return nil
  }
}

public enum TaskSuggestionDecision: Equatable, Sendable {
  case dismiss
  case accept
  case edited(TaskProposal)
  case addSeparately(TaskProposal?, confirming: TaskSuggestionMatch)
  case applyDeadline
}

extension SwiftLorvexCoreService {
  private static func suggestionTiming(_ task: PreparedTaskInsert) -> TaskSuggestionRepo.Timing {
    .init(due: task.dueDate, planned: task.plannedDate, time: task.plannedTime, recurrence: task.recurrence)
  }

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
          instant.date > now
        else { throw StoreError.validation("Propose only future reminders.") }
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
        timing: Self.suggestionTiming(prepared),
        revisionToken: token, replacing: replacing)
      switch result {
      case .skipped: return nil
      case .retired(let id):
        try self.recordWithdrawal(db, id: id, deviceId: deviceId)
        return nil
      case .offered(let card):
        #if DEBUG
          if replacing == nil, let binding = try TaskSuggestionRepo.sharing(db) {
            let last = try WorkflowTimezone.datePlusDaysYmdForConn(db, now: now, days: 29)
            let limit = try WorkflowTimezone.dayWindowUtcBoundsForConn(db, endingOn: last, spanDays: 1)
            guard let expires = SyncTimestamp.parse(limit.endUtc)?.date else { throw SharedTaskError.invalidDraft }
            try TaskSuggestionRepo.routeNewOffer(
              db, card: card, sharing: binding, created: now,
              expires: min(expires, now.addingTimeInterval(30 * 86400)))
          }
        #endif
        try self.writeChangelogRow(
          db,
          ChangelogEntry(
            operation: SyncNaming.opUpsert, entityType: EntityName.deviceState, entityId: card.id,
            summary: replacing == nil ? "Suggested a task" : "Revised a task suggestion"), deviceId: deviceId)
        return token
      }
    }
  }

  public func proposeDeadlineForMcp(
    taskID: String, expected: String?, proposed: String?, reason: String, reference: String,
    replacing: String? = nil
  ) async throws -> String? {
    try TaskUpdatePreparation.validateTaskIdShape(taskID, fieldName: "task_id")
    func date(_ raw: String) throws -> LorvexDate {
      guard case .success(let value) = LorvexDate.parse(raw) else {
        throw StoreError.validation("Expected a valid YYYY-MM-DD date.")
      }
      return value
    }
    let before = try expected.map(date)
    let after = try proposed.map(date)
    guard before != after else { throw StoreError.validation("Supply a different deadline.") }
    return try withWrite { db, _, deviceID in
      guard let task = try TaskRepo.Read.getTasksByIds(db, ids: [taskID])[taskID],
        task.scheduling.dueDate == before,
        let change = TaskSuggestionRepo.Deadline(task: task, after: after)
      else { return nil }
      let now = Date()
      let window = try WorkflowTimezone.trailingDayWindowUtcBoundsForConn(db, now: now, spanDays: 1)
      let token = UUID().uuidString.lowercased()
      let result = try TaskSuggestionRepo.offer(
        db, day: window.toDay, dayStartUTC: window.startUtc,
        cutoff: WorkflowTimezone.datePlusDaysYmdForConn(db, now: now, days: -29),
        title: task.core.title, reason: reason, reference: reference, listID: task.core.listId,
        revisionToken: token, replacing: replacing, deadline: change)
      switch result {
      case .skipped: return nil
      case .retired(let id):
        try self.recordWithdrawal(db, id: id, deviceId: deviceID)
        return nil
      case .offered(let card):
        try self.writeChangelogRow(
          db,
          ChangelogEntry(
            operation: SyncNaming.opUpsert, entityType: EntityName.deviceState, entityId: card.id,
            summary: "Suggested a deadline change"), deviceId: deviceID)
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
      db,
      ChangelogEntry(
        operation: SyncNaming.opDelete, entityType: EntityName.deviceState, entityId: id,
        summary: "Withdrew a task suggestion"), deviceId: deviceId)
  }

  static func proposal(from card: TaskSuggestionRepo.Card) throws -> TaskProposal {
    guard let payload = card.payload else {
      // Legacy cards promised Add to Today. Keep their original day.
      return TaskProposal(
        draft: TaskCreateDraft(
          title: card.title, plannedDate: card.offeredOn.flatMap(LorvexDateFormatters.utcMidnight)),
        checklist: [], reminders: [])
    }
    var proposal = try JSONDecoder().decode(TaskProposal.self, from: payload)
    proposal.draft.title = card.title
    return proposal
  }

  #if DEBUG
    /// Resolve dependency names from the receiving workspace. The source
    /// ledger, assistant reference and revision receipt never travel here.
    public func sharedReviewCard(
      id: UUID, revision: UUID, reason: String, draft: SharedTaskDraft, savedCopy: Bool = false
    ) throws -> TaskSuggestion {
      let proposal = try draft.proposal()
      let ids = proposal.draft.dependsOn ?? []
      let titles: [String] =
        try ids.isEmpty
        ? []
        : read { db in
          let rows = try TaskRepo.Read.getTasksByIds(db, ids: ids)
          return ids.map { rows[$0]?.core.title ?? "—" }
        }
      let token = savedCopy ? "copy-" + id.uuidString.lowercased() : revision.uuidString.lowercased()
      return TaskSuggestion(
        id: token, reviewID: id.uuidString.lowercased(),
        reason: reason, offeredOn: nil, revisedOn: nil, action: .create(proposal), dependencyTitles: titles,
        title: proposal.draft.title, listID: proposal.draft.listID, match: nil)
    }
  #endif

  static func pendingTaskSuggestions(_ db: Database, day: String) throws -> [TaskSuggestion] {
    let cutoff = LorvexDateFormatters.ymdUTCAddingDays(day, days: -29) ?? day
    let cards = try TaskSuggestionRepo.review(db, cutoff: cutoff)
    let drafts = cards.compactMap { card, match -> TaskSuggestion? in
      let action: TaskSuggestion.Action
      if card.targetID != nil {
        guard let edit = card.deadline else { return nil }
        action = .deadline(edit)
      } else {
        guard let value = try? proposal(from: card) else { return nil }
        action = .create(value)
      }
      return TaskSuggestion(
        id: card.id, reviewID: card.reviewID, reason: card.reason, offeredOn: card.offeredOn, revisedOn: card.revisedOn,
        action: action, dependencyTitles: [], title: card.title, listID: card.listID, match: match)
    }
    let dependencies = try TaskRepo.Read.getTasksByIds(
      db, ids: drafts.flatMap { $0.proposal?.draft.dependsOn ?? [] })
    return drafts.map { card in
      guard let ids = card.proposal?.draft.dependsOn, !ids.isEmpty else { return card }
      var result = card
      result.dependencyTitles = ids.map { dependencies[$0]?.core.title ?? "—" }
      return result
    }
  }

  public func dismissTaskSuggestions(ids: Set<String>) async throws {
    guard !ids.isEmpty else { return }
    try withWrite { db, _, _ in
      let day = try WorkflowTimezone.todayYmdForConn(db)
      let cutoff = LorvexDateFormatters.ymdUTCAddingDays(day, days: -29) ?? day
      // The queue holds at most twelve offers. Reuse the single-decision
      // checks and suppression window inside one transaction. An assistant
      // replacement gets a new id, even when the title stays the same.
      for id in ids {
        _ = try TaskSuggestionRepo.resolve(db, id: id, day: day, cutoff: cutoff, accept: false)
      }
    }
  }

  public func resolveTaskSuggestion(id: String, decision: TaskSuggestionDecision) async throws -> LorvexTask? {
    try withWrite { db, hlc, deviceId in
      let day = try WorkflowTimezone.todayYmdForConn(db)
      let cutoff = LorvexDateFormatters.ymdUTCAddingDays(day, days: -29) ?? day
      let edited: TaskProposal?
      let confirmed: TaskSuggestionMatch?
      switch decision {
      case .edited(let draft): (edited, confirmed) = (draft, nil)
      case .addSeparately(let draft, let match): (edited, confirmed) = (draft, match)
      default: (edited, confirmed) = (nil, nil)
      }
      let pending = try TaskSuggestionRepo.resolve(
        db, id: id, day: day, cutoff: cutoff, accept: decision != .dismiss, confirmed: confirmed
      ) {
        guard let edited else { return nil }
        // Use the same list resolution and canonical recurrence as creation.
        let prepared = try TaskCreatePrepared.prepareTaskInsert(
          db, hlc: hlc, id: EntityID.newEntityIDString(), now: SyncTimestampFormat.formatSyncTimestamp(Date()),
          input: Self.taskCreateInput(edited.draft, reminders: []))
        return TaskSuggestionRepo.Candidate(
          title: prepared.title, listID: prepared.listId, occurrence: prepared.dueDate ?? prepared.plannedDate,
          timing: Self.suggestionTiming(prepared))
      }
      guard let card = pending else { return nil }
      if card.targetID != nil {
        guard decision == .applyDeadline, let change = card.deadline else {
          throw StoreError.validation("Review the deadline before applying it.")
        }
        // resolve rechecks the registers inside this same transaction.
        let patch = TaskUpdateInput(id: change.taskID, dueDate: change.after.map { .set($0.asString) } ?? .clear)
        return try self.performTaskUpdate(db, hlc: hlc, deviceId: deviceId, input: patch)
      }
      guard decision != .applyDeadline else { throw StoreError.validation("Expected a deadline change.") }
      let proposal: TaskProposal
      if let edited {
        proposal = edited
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
      return try self.addTaskChecklistItemsInTx(
        db, hlc: hlc, deviceId: deviceId, taskID: task.id, texts: proposal.checklist)
    }
  }
}
