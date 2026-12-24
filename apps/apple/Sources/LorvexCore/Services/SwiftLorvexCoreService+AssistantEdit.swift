import Foundation
import GRDB
import LorvexDomain
import LorvexStore
import LorvexWorkflow

extension LorvexSystemServicing {
  public func undoAssistantEdit(_ reviewed: AssistantEdit) async throws -> UndoAIChangeResult? {
    try await undoAssistantEdit(reviewed, fields: nil)
  }

  /// Where each of several recorded changes stands now. One that can no longer be read is left out.
  public func assistantEditStates(ids: [String]) async -> [String: AssistantEdit.State] {
    var states: [String: AssistantEdit.State] = [:]
    for id in ids where !Task.isCancelled { states[id] = try? await previewAssistantEdit(id: id).state }
    return states
  }

  /// Keep this an on-demand, bounded read. Load notes and other previous
  /// values only for the one row a person opens.
  public func recentAssistantTaskEdits(taskID: String) async throws -> [AIChangelogEntry] {
    var edits = [AIChangelogEntry]()
    for operation in ["update", "move", "defer"] {
      let page = try await loadAIChangelog(
        limit: 30, offset: nil, entityType: EntityName.task, operation: operation,
        entityID: taskID, since: nil)
      edits += page.entries.filter {
        $0.initiatedBy == SwiftLorvexCoreService.ChangelogInitiator.assistant
          && $0.hasBefore && $0.hasAfter && $0.entityTitle != nil
          && $0.entityId == taskID
      }
    }
    return Array(
      edits.sorted {
        ($0.timestamp ?? "", $0.id) > ($1.timestamp ?? "", $1.id)
      }.prefix(30))
  }
}

extension SwiftLorvexCoreService {
  public func previewAssistantEdit(id: String) async throws -> AssistantEdit {
    try read { db in
      try Self.preview(db, id: id, change: Self.recordedUpdate(db, changelogID: id))
    }
  }

  /// Recheck the exact preview under the write lock. A field that was
  /// protected at review time must not silently become eligible later.
  public func undoAssistantEdit(
    _ reviewed: AssistantEdit, fields: Set<String>?
  ) async throws -> UndoAIChangeResult? {
    let selection = fields ?? reviewed.restorable
    guard !selection.isEmpty, selection.isSubset(of: reviewed.restorable),
      !reviewed.isDeferral || selection == reviewed.restorable
    else { return nil }
    return try withWrite { db, hlc, deviceId in
      let change = try Self.recordedUpdate(db, changelogID: reviewed.id)
      guard reviewed.canUndo, try Self.preview(db, id: reviewed.id, change: change) == reviewed
      else { return nil }
      return try self.applyUndo(
        db, hlc: hlc, deviceId: deviceId, change: change, selecting: selection)
    }
  }

  private static func preview(
    _ db: Database, id: String, change: RecordedUpdate
  ) throws -> AssistantEdit {
    switch change.kind {
    case .calendarEvent: return try eventEdit(db, id: id, change: change)
    case .list, .habit, .memory: return try catalogEdit(db, id: id, change: change)
    case .task, .taskDeferral: break
    }
    let taskID = TaskId(trusted: change.entityID)
    guard let row = try TaskRepo.Read.getTask(db, taskId: taskID),
      case .object(let now) = try TaskResponse.loadEnrichedTaskJSON(db, taskId: taskID)
    else { throw StoreError.staleVersion(entity: EntityName.task, id: change.entityID) }
    let before = try SwiftLorvexTaskDeserializers.task(.object(change.before))
    let after = try SwiftLorvexTaskDeserializers.task(.object(change.after))
    let current = try SwiftLorvexTaskDeserializers.task(.object(now))
    guard before.id == change.entityID, after.id == change.entityID else {
      throw LorvexCoreError.malformedCoreData(path: "task.id", reason: "mismatched edit")
    }

    var fields = [String]()
    var protected = Set<String>()
    var undone = Set<String>()
    if change.kind == .taskDeferral {
      fields = ["planned_date"]
      if TaskDeferral.DeferralSnapshot(current) == TaskDeferral.DeferralSnapshot(before) {
        undone.insert("planned_date")
      }
      if before.status == .inProgress && after.status == .open {
        fields.append("status")
        if current.status == before.status { undone.insert("status") }
        if current.status == after.status,
          case .object(let detail)? = change.after[AiChangelogDeferHistory.deferDetailKey],
          detail[DeferChangelogDetail.pauseVersionKey] == .string(row.lifecycle.lifecycleVersion)
        {
          // Still the same pause. Dependency checks also run at write time.
        } else {
          protected.insert("status")
        }
      }
      for move in DeferralReminderMove.recorded(before: before, after: after, snapshot: change.after) {
        fields.append(move.field)
        let reminder = current.reminders.first { $0.id == move.id }
        if reminder?.reminderAt == move.before { undone.insert(move.field) }
        if reminder?.reminderAt != move.after || reminder?.dismissedAt != nil || reminder?.cancelledAt != nil
          || move.version == nil || (TaskReminderDateTime.instant(from: move.before) ?? .distantPast) <= Date()
        {
          protected.insert(move.field)
        }
      }
      if !current.status.isActionable
        || TaskDeferral.DeferralSnapshot(current) != TaskDeferral.DeferralSnapshot(after)
      {
        protected = Set(fields)
      }
      // Pause versions, dependencies and individual reminder delivery
      // guards are checked by the actual restore. Report any skips there.
    } else {
      for field in undoableTaskFields where field.moved(change.before, change.after) {
        fields.append(field.name)
        if !field.holds(now, matching: change.after) { protected.insert(field.name) }
        if field.holds(now, matching: change.before) { undone.insert(field.name) }
      }
    }
    var lists = [String: String]()
    if fields.contains("list_id") {
      if try earlierListIsGone(db, change) { protected.insert("list_id") }
      for id in Set([before.listID, after.listID, current.listID].compactMap({ $0 })) {
        if let list = try ListRepo.getList(db, id: ListId(trusted: id)) {
          lists[id] = SwiftLorvexListDeserializers.list(list).displayName
        }
      }
    }
    var titles = [String: String]()
    if fields.contains("depends_on") {
      // The store lets a task wait only on one that is neither cancelled nor archived, and lets a
      // cancelled one wait on nothing. That need not prevent restoring unrelated fields.
      var canWait = Set<String>()
      for dependency in Set(before.dependsOn + after.dependsOn + current.dependsOn) {
        guard let task = try TaskRepo.Read.getTask(db, taskId: TaskId(trusted: dependency)) else { continue }
        titles[dependency] = task.core.title
        if task.core.status != StatusName.cancelled && task.lifecycle.archivedAt == nil { canWait.insert(dependency) }
      }
      if !before.dependsOn.isEmpty, current.status == .cancelled || !canWait.isSuperset(of: before.dependsOn) {
        protected.insert("depends_on")
      }
    }
    if row.lifecycle.archivedAt != nil { protected = Set(fields) }
    return AssistantEdit(
      id: id, before: .task(before), after: .task(after), current: .task(current), fields: fields,
      protected: protected, version: row.core.version, dependencyTitles: titles,
      listNames: lists, isDeferral: change.kind == .taskDeferral, undone: undone)
  }
}
