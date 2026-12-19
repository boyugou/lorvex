import Foundation
import GRDB
import LorvexDomain
import LorvexStore
import LorvexWorkflow

/// A local review of one recorded edit. The log itself (including raw JSON
/// and any assistant context) is never exported or sent to a client here.
public struct AssistantTaskEdit: Equatable, Sendable {
  public let id: String
  public let before: LorvexTask
  public let after: LorvexTask
  public let current: LorvexTask
  public let fields: [String]
  public let protected: Set<String>
  public let dependencyTitles: [String: String]
  fileprivate let version: String
  public let listNames: [String: String]

  public let isDeferral: Bool

  public var restorable: Set<String> { Set(fields).subtracting(protected) }
  public var canUndo: Bool { !restorable.isEmpty }
  public var allowsSelection: Bool { !isDeferral && restorable.count > 1 }
}

extension LorvexSystemServicing {
  public func undoAssistantEdit(_ reviewed: AssistantTaskEdit) async throws -> UndoAIChangeResult? {
    try await undoAssistantEdit(reviewed, fields: nil)
  }

  /// Keep this an on-demand, bounded read. Load notes and other previous
  /// values only for the one row a person opens.
  public func recentAssistantTaskEdits(taskID: String?) async throws -> [AIChangelogEntry] {
    var edits = [AIChangelogEntry]()
    for operation in ["update", "defer"] {
      let page = try await loadAIChangelog(
        limit: 30, offset: nil, entityType: EntityName.task, operation: operation,
        entityID: taskID, since: nil)
      edits += page.entries.filter {
        $0.initiatedBy == SwiftLorvexCoreService.ChangelogInitiator.assistant
          && $0.hasBefore && $0.hasAfter && $0.entityTitle != nil
          && (taskID == nil || taskID == $0.entityId)
      }
    }
    return Array(
      edits.sorted {
        ($0.timestamp ?? "", $0.id) > ($1.timestamp ?? "", $1.id)
      }.prefix(30))
  }
}

extension SwiftLorvexCoreService {
  public func previewAssistantEdit(id: String) async throws -> AssistantTaskEdit {
    try read { db in
      try Self.preview(db, id: id, change: Self.recordedUpdate(db, changelogID: id))
    }
  }

  /// Recheck the exact preview under the write lock. A field that was
  /// protected at review time must not silently become eligible later.
  public func undoAssistantEdit(
    _ reviewed: AssistantTaskEdit, fields: Set<String>?
  ) async throws -> UndoAIChangeResult? {
    let selection = fields ?? reviewed.restorable
    guard !selection.isEmpty, selection.isSubset(of: reviewed.restorable),
      !reviewed.isDeferral || selection == reviewed.restorable
    else { return nil }
    return try withWrite { db, hlc, deviceId in
      let change = try Self.recordedUpdate(db, changelogID: reviewed.id)
      guard reviewed.canUndo, try Self.preview(db, id: reviewed.id, change: change) == reviewed
      else { return nil }
      if change.kind == .task {
        return try self.undoTaskUpdate(
          db, hlc: hlc, deviceId: deviceId, change: change, selecting: selection)
      }
      return try self.applyUndo(db, hlc: hlc, deviceId: deviceId, change: change)
    }
  }

  private static func preview(
    _ db: Database, id: String, change: RecordedUpdate
  ) throws -> AssistantTaskEdit {
    let taskID = TaskId(trusted: change.entityID)
    guard change.kind != .calendarEvent,
      let row = try TaskRepo.Read.getTask(db, taskId: taskID),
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
    if change.kind == .taskDeferral {
      fields = ["planned_date"]
      if before.status == .inProgress && after.status == .open {
        fields.append("status")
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
      }
    }
    var lists = [String: String]()
    if before.listID != after.listID {
      fields.append("list")
      protected.insert("list")
      for id in Set([before.listID, after.listID, current.listID].compactMap({ $0 })) {
        if let list = try ListRepo.getList(db, id: ListId(trusted: id)) {
          lists[id] = SwiftLorvexListDeserializers.list(list).displayName
        }
      }
    }
    var titles = [String: String]()
    if fields.contains("depends_on") {
      for dependency in Set(before.dependsOn + after.dependsOn + current.dependsOn) {
        titles[dependency] = try TaskRepo.Read.getTask(db, taskId: TaskId(trusted: dependency))?.core.title
      }
      if before.dependsOn.contains(where: { titles[$0] == nil }) {
        // An unavailable dependency need not prevent restoring unrelated fields.
        protected.insert("depends_on")
      }
    }
    if row.lifecycle.archivedAt != nil { protected = Set(fields) }
    return AssistantTaskEdit(
      id: id, before: before, after: after, current: current, fields: fields,
      protected: protected, dependencyTitles: titles, version: row.core.version,
      listNames: lists, isDeferral: change.kind == .taskDeferral)
  }
}
