import Foundation
import GRDB
import LorvexDomain
import LorvexStore
import LorvexWorkflow

extension SwiftLorvexCoreService {
  /// Enrich a list of already-fetched `TaskRow`s (tags / depends_on /
  /// checklist / lateness / reminders) and map each enriched task object onto
  /// `LorvexTask` via `SwiftLorvexTaskDeserializers.task`.
  ///
  /// Routes through `TaskResponse.loadEnrichedTasksJSON(_:rows:)`, the batch
  /// primitive: one `computeEnrichments` pass and one batched reminder scan
  /// over all rows, equivalent to enriching each row's id
  /// individually but without the per-row re-`getTask`.
  static func enrich(_ db: Database, rows: [TaskRow]) throws -> [LorvexTask] {
    let enriched = try TaskResponse.loadEnrichedTasksJSON(db, rows: rows)
    return try enriched.map(SwiftLorvexTaskDeserializers.task)
  }

  static func reminderWithTask(_ row: TaskRepo.Reminders.ReminderRow) -> TaskReminderWithTask {
    TaskReminderWithTask(
      id: row.id,
      taskID: row.taskId,
      reminderAt: row.reminderAt.asString,
      dismissedAt: row.dismissedAt?.asString,
      cancelledAt: row.cancelledAt?.asString,
      deliveryState: row.deliveryState,
      taskTitle: row.taskTitle,
      taskStatus: row.taskStatus,
      taskDueDate: row.taskDueDate?.asString,
      taskPlannedDate: row.taskPlannedDate?.asString,
      taskPriority: row.taskPriority.map(Int.init),
      originalTz: row.originalTz,
      taskListID: row.taskListId)
  }

  static func pageResult(
    tasks: [LorvexTask], totalMatching: Int, limit: Int, offset: Int
  ) -> TaskPageResult {
    let meta = pagination(
      returned: tasks.count, totalMatching: totalMatching, limit: limit, offset: offset)
    return TaskPageResult(
      tasks: tasks,
      totalMatching: totalMatching,
      returned: meta.returned,
      limit: limit,
      offset: offset,
      nextOffset: meta.nextOffset,
      truncated: meta.truncated)
  }

  /// Map the wire `status` string onto the core list filter. Supported:
  /// `all`, `open`, `in_progress`, `actionable` (the `open` + `in_progress`
  /// working set), `completed`, `cancelled`, `someday`. Anything else defaults
  /// to `open`.
  static func statusListFilter(_ status: String) -> TaskRepo.TaskStatusListFilter {
    switch status {
    case "all": return .all
    case "in_progress": return .inProgress
    case LorvexTask.Status.actionableFilter: return .actionable
    case "completed": return .completed
    case "cancelled": return .cancelled
    case "someday": return .someday
    default: return .open
    }
  }

  /// Map the wire `status` string onto a search status filter array.
  /// `all` applies no status predicate (nil); `actionable` expands to the
  /// `open` + `in_progress` working set; anything unrecognized defaults to
  /// `open`.
  static func statusSearchFilter(_ status: String) -> [String]? {
    switch status {
    case "all": return nil
    case "in_progress": return ["in_progress"]
    case LorvexTask.Status.actionableFilter: return ["open", "in_progress"]
    case "completed": return ["completed"]
    case "cancelled": return ["cancelled"]
    case "someday": return ["someday"]
    default: return ["open"]
    }
  }

  /// A range over a stored day. A bound that is not a day is refused: compared as
  /// text it would match nothing, which reads as there being no such task.
  static func dayRange(from: String?, to: String?, of column: String) throws -> TaskRepo.TaskDateRange? {
    func day(_ value: String?, _ bound: String) throws -> String? {
      guard let value = value.trimmedNilIfEmpty else { return nil }
      guard case .success(let day) = IsoDate.parseIsoDate(value) else {
        throw LorvexCoreError.validation(
          field: "\(column)_\(bound)", message: "'\(value)' is not a day. Write it as YYYY-MM-DD.")
      }
      return day.canonicalString
    }
    let range = TaskRepo.TaskDateRange(from: try day(from, "from"), to: try day(to, "to"))
    return range == TaskRepo.TaskDateRange() ? nil : range
  }

  /// A range over a stored instant. A day is that whole day in the person's time
  /// zone, so what they finished late in the evening belongs to that day.
  static func instantRange(
    _ db: Database, from: String?, to: String?, of column: String
  ) throws -> TaskRepo.TaskDateRange? {
    func window(_ value: String) throws -> TrailingDayWindowUtcBounds? {
      guard case .success(let day) = IsoDate.parseIsoDate(value) else { return nil }
      return try WorkflowTimezone.dayWindowUtcBoundsForConn(db, endingOn: day.canonicalString, spanDays: 1)
    }
    func instant(_ value: String, _ bound: String) throws -> String {
      guard let instant = SyncTimestamp.parse(anyOffset: value) else {
        throw LorvexCoreError.validation(
          field: "\(column)_\(bound)",
          message: "'\(value)' is neither a day (YYYY-MM-DD) nor an RFC 3339 time with Z or an offset.")
      }
      return instant.asString
    }
    var range = TaskRepo.TaskDateRange()
    if let from = from.trimmedNilIfEmpty {
      range.from = try window(from)?.startUtc ?? instant(from, "from")
    }
    if let to = to.trimmedNilIfEmpty {
      if let day = try window(to) { range.before = day.endUtc } else { range.to = try instant(to, "to") }
    }
    return range == TaskRepo.TaskDateRange() ? nil : range
  }

  static func dateFilter(_ value: String?) -> TaskRepo.DateFilter {
    switch value.trimmedNilIfEmpty {
    case "present": return .present
    case "absent": return .absent
    default: return .any
    }
  }

  /// Map the MCP `availability` argument to the store's defer-until filter.
  /// Unknown / nil / `all` lowers to `.all` (no `available_from` predicate).
  static func availabilityFilter(_ value: String?) -> TaskRepo.TaskAvailabilityFilter {
    switch value.trimmedNilIfEmpty?.lowercased() {
    case "visible": return .visible
    case "hidden": return .hidden
    default: return .all
    }
  }

  /// Map the `delegation` list argument to the store's hand-off filter:
  /// `assistant` and `returned` select that state, `any` either state, and nil
  /// or anything else applies no filter.
  static func delegationFilter(_ value: String?) -> TaskRepo.DelegationFilter {
    switch value.trimmedNilIfEmpty?.lowercased() {
    case "any": return .delegated
    case "assistant": return .inState(.assistant)
    case "returned": return .inState(.returned)
    default: return .unconstrained
    }
  }

  static func taskListSortBy(_ value: String) -> TaskRepo.TaskListSortBy {
    switch value {
    case "due_date": return .dueDate
    case "planned_date": return .plannedDate
    case TaskListOrdering.Order.date.rawValue: return .listSchedule
    case "scheduled_date": return .scheduledDate
    case "updated_at": return .updatedAt
    case "created_at": return .createdAt
    case "title": return .title
    case TaskListQueryRequest.finishedOrder: return .finishedAt
    default: return .priorityDue
    }
  }

  static func sortDirection(_ value: String) -> TaskRepo.SortDirection {
    value == "desc" ? .desc : .asc
  }
}
