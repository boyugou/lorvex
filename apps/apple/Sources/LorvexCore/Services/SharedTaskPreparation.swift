#if DEBUG
  import Foundation
  import GRDB
  import LorvexDomain
  import LorvexStore
  import LorvexSync
  import LorvexWorkflow

  /// Projection for development of cross-device review. Do not encode a
  /// TaskCreateDraft or a ledger row here. In particular there is no raw
  /// capture text, match, evidence, assistant reference or replacement token.
  public struct SharedTaskDraft: Codable, Equatable, Sendable {
    let title: String
    let notes: String
    let listID: String
    let priority: LorvexTask.Priority
    let minutes: Int?
    let dueDay: String?
    let plannedDay: String?
    let start: Int?
    let end: Int?
    let availableDay: String?
    let tags: [String]?
    let dependencies: [String]?
    let recurrence: TaskRecurrenceRule?
    let checklist: [String]
    let reminders: [String]

    public init(_ proposal: TaskProposal) throws {
      let draft = proposal.draft
      guard let list = draft.listID, !list.isEmpty else { throw SharedTaskError.missingList }
      title = draft.title
      notes = draft.notes
      listID = list
      priority = draft.priority
      minutes = draft.estimatedMinutes
      let formatter = SwiftLorvexTaskDeserializers.plannedDateFormatter
      dueDay = draft.dueDate.map { formatter.string(from: $0) }
      plannedDay = draft.plannedDate.map { formatter.string(from: $0) }
      start = draft.plannedTime?.lowerBound
      end = draft.plannedTime?.upperBound
      availableDay = draft.availableFrom.map { formatter.string(from: $0) }
      tags = draft.tags
      dependencies = draft.dependsOn
      recurrence = draft.recurrence
      checklist = proposal.checklist
      reminders = proposal.reminders.map(SyncTimestampFormat.formatSyncTimestamp)
    }

    public func proposal() throws -> TaskProposal {
      func date(_ key: String?) throws -> Date? {
        guard let key else { return nil }
        guard let day = LorvexDateFormatters.utcMidnight(ofDayKey: key),
          SwiftLorvexTaskDeserializers.plannedDateFormatter.string(from: day) == key
        else { throw SharedTaskError.invalidDraft }
        return day
      }
      let time: Range<Int>?
      switch (start, end) {
      case (nil, nil): time = nil
      case let (.some(a), .some(b)) where plannedDay != nil && 0 <= a && a < b && b <= 1440: time = a..<b
      default: throw SharedTaskError.invalidDraft
      }
      guard !listID.isEmpty, recurrence == nil || dueDay != nil else { throw SharedTaskError.invalidDraft }
      let draft = try TaskCreateDraft(
        title: title, notes: notes, listID: listID, priority: priority, estimatedMinutes: minutes,
        dueDate: date(dueDay), plannedDate: date(plannedDay), plannedTime: time,
        availableFrom: date(availableDay), tags: tags, dependsOn: dependencies, recurrence: recurrence)
      let instants = try reminders.map { raw -> Date in
        guard let instant = SyncTimestamp.parse(raw) else { throw SharedTaskError.invalidDraft }
        return instant.date
      }
      return TaskProposal(draft: draft, checklist: checklist, reminders: instants)
    }
  }

  public enum SharedTaskError: Error, Equatable {
    case missingList, invalidDraft, incompleteBatch, unsupportedEffect, expiredReminder
  }

  extension SwiftLorvexCoreService {
    /// Reserve HLC stamps in the normal write lane, but roll back every
    /// tentative entity, audit row and outbox effect. No network call holds
    /// the writer. Only the envelopes from the winning server commit will
    /// ever be applied, through the normal inbound merge.
    public func prepareSharedTask(
      _ draft: SharedTaskDraft, offeredAt: Date, confirming match: TaskSuggestionMatch? = nil
    ) throws -> [SyncEnvelope] {
      let proposal = try draft.proposal()
      guard proposal.reminders.allSatisfy({ $0 > Date() }) else { throw SharedTaskError.expiredReminder }
      return try withWrite { db, hlc, deviceID in
        var envelopes: [SyncEnvelope] = []
        try db.inSavepoint {
          let cursor = try Int64.fetchOne(db, sql: "SELECT IFNULL(MAX(id), 0) FROM sync_outbox") ?? 0
          let prepared = try TaskCreatePrepared.prepareTaskInsert(
            db, hlc: hlc, id: EntityID.newEntityIDString(), now: SyncTimestampFormat.syncTimestampNow(),
            input: Self.taskCreateInput(proposal.draft, reminders: draft.reminders))
          guard prepared.listId == draft.listID else { throw SharedTaskError.missingList }
          let candidate = TaskSuggestionRepo.Candidate(
            title: prepared.title, listID: prepared.listId, occurrence: prepared.dueDate ?? prepared.plannedDate,
            timing: .init(due: prepared.dueDate, planned: prepared.plannedDate,
              time: prepared.plannedTime, recurrence: prepared.recurrence))
          if let current = try TaskSuggestionRepo.matchForSharedOffer(
            db, candidate: candidate, since: SyncTimestampFormat.formatSyncTimestamp(offeredAt)
          ), current != match { throw current }

          let task = try self.createTaskInTx(
            db, hlc: hlc, deviceId: deviceID, draft: proposal.draft, reminders: draft.reminders)
          _ = try self.finishTaskChecklist(
            db, hlc: hlc, deviceId: deviceID, task: task, texts: proposal.checklist)
          let rows = try Outbox.getPending(db, afterOutboxId: cursor)
          let count = try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM sync_outbox WHERE id > ?", arguments: [cursor])
          envelopes = rows.map(\.envelope)
          guard count == envelopes.count,
            envelopes.filter({ $0.entityType == .task }).map(\.entityId) == [task.id],
            envelopes.filter({ $0.entityType == .taskChecklistItem }).count == draft.checklist.count,
            envelopes.filter({ $0.entityType == .taskReminder }).count == draft.reminders.count
          else { throw SharedTaskError.incompleteBatch }
          // Do not turn changes to existing entities (e.g. a tag) into
          // blind inserts. Those require their own server change tags.
          let supported: Set<EntityKind> = [.task, .taskChecklistItem, .taskReminder, .taskDependency, .taskTag]
          guard envelopes.allSatisfy({ supported.contains($0.entityType) && $0.operation == .upsert })
          else { throw SharedTaskError.unsupportedEffect }
          return .rollback
        }
        return envelopes
      }
    }
  }
#endif
