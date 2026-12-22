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
    /// A notification can describe only one simple, undated Inbox task.
    /// Any hidden consequence or ambiguous title requires the full editor.
    public func canQuickAdd(_ proposal: TaskProposal, offeredAt: Date) throws -> Bool {
      let draft = proposal.draft
      guard draft.listID == LorvexListNaming.inboxID, !draft.title.isEmpty, draft.title.count <= 35,
        draft.title.utf8.count <= 140, draft.title.rangeOfCharacter(from: .controlCharacters) == nil,
        draft.title.rangeOfCharacter(from: .newlines) == nil,
        draft.title.trimmingCharacters(in: .whitespacesAndNewlines) == draft.title,
        draft.notes.isEmpty, draft.priority == .p2, draft.estimatedMinutes == nil, draft.recurrence == nil,
        draft.dueDate == nil, draft.plannedDate == nil, draft.plannedTime == nil, draft.availableFrom == nil,
        draft.tags?.isEmpty != false, draft.dependsOn?.isEmpty != false, proposal.checklist.isEmpty,
        proposal.reminders.isEmpty, draft.rawInput == nil
      else { return false }
      return try read { db in
        guard let list = try ListRepo.getList(db, id: ListId(trusted: LorvexListNaming.inboxID)),
          list.archivedAt == nil, LorvexListNaming.isSeededInbox(id: list.id, name: list.name)
        else { return false }
        return try TaskSuggestionRepo.matchForSharedOffer(
          db,
          candidate: .init(title: draft.title, listID: list.id, occurrence: nil, timing: nil),
          since: SyncTimestampFormat.formatSyncTimestamp(offeredAt)) == nil
      }
    }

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
            timing: .init(
              due: prepared.dueDate, planned: prepared.plannedDate,
              time: prepared.plannedTime, recurrence: prepared.recurrence))
          if let current = try TaskSuggestionRepo.matchForSharedOffer(
            db, candidate: candidate, since: SyncTimestampFormat.formatSyncTimestamp(offeredAt)
          ), current != match {
            throw current
          }

          let task = try self.createTaskInTx(
            db, hlc: hlc, deviceId: deviceID, draft: proposal.draft, reminders: draft.reminders)
          _ = try self.addTaskChecklistItemsInTx(
            db, hlc: hlc, deviceId: deviceID, taskID: task.id, texts: proposal.checklist)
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
