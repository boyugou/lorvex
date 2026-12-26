import Foundation
import GRDB
import LorvexDomain
import LorvexStore

/// Single-day "evidence" read model backing the Review-surface day panel.
///
/// Composes the same window math, count queries, and row mappers
/// ``WeeklyReview`` / ``ReviewMetrics`` use, scoped to one local calendar day:
/// the day a task was completed/created (UTC-bounded via the single-day
/// ``WorkflowTimezone`` window), the still-open tasks that were due that day,
/// habit activity for the day, and calendar events overlapping it.
///
/// The caller owns the read transaction. Every clause reuses the conventions
/// encoded in ``WeeklyReview`` (UTC day bounds, `archived_at IS NULL`, the
/// canonical task ORDER BY, `value >= target_count` for habit "completed").
public enum DayReview {
  /// Upper bound on the completed-tasks row cap; validators reject caps
  /// outside `1...limitCap`. Matches the weekly-review section semantics.
  public static let limitCap: UInt32 = 50

  public struct TaskItem: Sendable, Equatable {
    public let id: String
    public let title: String
    public let status: String
    public let deferCount: Int64
    /// The day the task is planned for as `YYYY-MM-DD`, when it has one.
    public let plannedDate: String?
    public let dueDate: String?
    public let estimatedMinutes: Int?
    /// The priority tier 1 to 3, or `nil` for a task without one.
    public let priority: Int?
  }

  public struct DaySummary: Sendable, Equatable {
    public let date: String
    public let completedCount: Int64
    public let topCompleted: [TaskItem]
    public let createdCount: Int64
    public let dueOpenCount: Int64
    /// The first still-open tasks due that day, in the canonical task order;
    /// ``dueOpenCount`` is the total.
    public let dueOpenTasks: [TaskItem]
    /// Every actionable task planned for or due on this day, plus any
    /// actionable work on the Today list when reviewing today.
    public let unfinishedTasks: [TaskItem]
    public let habitsCompleted: Int64
    public let habitsTotal: Int64
    public let eventCount: Int64
  }

  // MARK: - SQL constants

  static let completedCountSQL = """
    SELECT COUNT(*) FROM tasks
         WHERE status = 'completed'
           AND tasks.archived_at IS NULL
           AND completed_at >= ?1
           AND completed_at < ?2
    """
  static let completedItemsSQL = """
    SELECT id, title, status, defer_count, planned_date, due_date, estimated_minutes, priority
         FROM tasks
         WHERE status = 'completed'
           AND tasks.archived_at IS NULL
           AND completed_at >= ?1
           AND completed_at < ?2
         ORDER BY \(TaskRepo.taskOrderBy)
         LIMIT ?3
    """
  static let createdCountSQL = """
    SELECT COUNT(*) FROM tasks
         WHERE tasks.archived_at IS NULL
           AND created_at >= ?1
           AND created_at < ?2
    """
  static let unfinishedItemsSQL = """
    SELECT id, title, status, defer_count, planned_date, due_date, estimated_minutes, priority
      FROM tasks
      WHERE status IN (\(StatusName.actionableStatusSqlList)) AND archived_at IS NULL
        AND (planned_date = :day OR due_date = :day
          OR (:includesToday AND \(TaskReadBuckets.todayListPredicate(taskAlias: "tasks", datePlaceholder: ":day"))))
      ORDER BY \(TaskRepo.taskOrderBy)
    """
  /// Use the same schedule for the day being read and for earlier backfills.
  /// SQLite counts Sunday as zero. Lorvex starts its week on Monday.
  private static func scheduledSQL(day: String) -> String {
    """
    (h.frequency_type NOT IN ('weekly', 'monthly', 'times_per_week')
     OR (h.frequency_type = 'weekly'
         AND (NOT EXISTS (SELECT 1 FROM habit_weekdays w WHERE w.habit_id = h.id)
              OR EXISTS (SELECT 1 FROM habit_weekdays w
                         WHERE w.habit_id = h.id AND w.weekday = (strftime('%w', \(day)) + 6) % 7)))
     OR (h.frequency_type = 'monthly'
         AND CAST(strftime('%d', \(day)) AS INTEGER) = MIN(MAX(COALESCE(h.day_of_month, 1), 1),
             CAST(strftime('%d', \(day), 'start of month', '+1 month', '-1 day') AS INTEGER))))
    """
  }

  /// A positive entry always belongs, including a partial or off-schedule
  /// check-in. Only scheduled backfills extend tracking to other dates.
  private static let reviewedHabitsSQL = """
    FROM habits h
    LEFT JOIN habit_completions c ON c.habit_id = h.id AND c.completed_date = ?1
    WHERE h.archived = 0 AND (
      c.value > 0 OR (
        \(scheduledSQL(day: "?1"))
        AND NOT EXISTS (SELECT 1 FROM habit_skips hs
                        WHERE hs.habit_id = h.id AND hs.skipped_date = ?1)
        AND (julianday(h.created_at) < julianday(?2)
             OR EXISTS (SELECT 1 FROM habit_completions prior
                        WHERE prior.habit_id = h.id AND prior.completed_date < ?1 AND prior.value > 0
                          AND \(scheduledSQL(day: "prior.completed_date"))))
      )
    )
    """

  /// The caller projects the matching rows in catalog order in this same read.
  public static func reviewedHabitIDs(_ db: Database, on date: String) throws -> Set<String> {
    let window = try WorkflowTimezone.dayWindowUtcBoundsForConn(db, endingOn: date, spanDays: 1)
    return try Set(
      String.fetchAll(db, sql: "SELECT h.id " + reviewedHabitsSQL, arguments: [window.toDay, window.endUtc]))
  }

  /// Provider mirrors remain a stored-span count. Canonical events use the
  /// timeline engine below so recurring occurrences and three-state occurrence
  /// decisions have exactly the same visibility as the calendar surface.
  static let providerEventCountSQL = """
    SELECT COUNT(*) FROM provider_calendar_events
      WHERE start_date <= ?1 AND COALESCE(end_date, start_date) >= ?1
    """

  // MARK: - Validation

  static func validateLimit(_ name: String, _ value: UInt32) throws {
    if value == 0 || value > limitCap {
      throw StoreError.validation("\(name) must be between 1 and \(limitCap)")
    }
  }

  // MARK: - Entry point

  private static func item(_ row: Row) -> TaskItem {
    TaskItem(
      id: row[0], title: row[1], status: row[2], deferCount: row[3],
      plannedDate: row[4], dueDate: row[5], estimatedMinutes: row[6], priority: row[7])
  }

  /// The finished rows behind the day summary's disclosure, in preview order.
  public static func allCompletedTasks(_ db: Database, on date: String) throws -> [TaskItem] {
    let window = try WorkflowTimezone.dayWindowUtcBoundsForConn(db, endingOn: date, spanDays: 1)
    return try Row.fetchAll(db, sql: completedItemsSQL, arguments: [window.startUtc, window.endUtc, -1]).map(item)
  }

  /// Day-summary read model for the local calendar day `date` (`YYYY-MM-DD`),
  /// interpreted in the user's configured timezone. `completedLimit` caps
  /// ``DaySummary/topCompleted`` and `dueOpenLimit` caps
  /// ``DaySummary/dueOpenTasks``; both must be in `1...limitCap`.
  public static func loadDaySummary(
    _ db: Database, date: String, completedLimit: UInt32, dueOpenLimit: UInt32
  ) throws -> DaySummary {
    try validateLimit("completed_limit", completedLimit)
    try validateLimit("due_open_limit", dueOpenLimit)

    let window = try WorkflowTimezone.dayWindowUtcBoundsForConn(
      db, endingOn: date, spanDays: 1)
    let day = window.toDay

    let completedCount =
      try Int64.fetchOne(db, sql: completedCountSQL, arguments: [window.startUtc, window.endUtc])
      ?? 0
    let topCompleted = try Row.fetchAll(
      db, sql: completedItemsSQL,
      arguments: [window.startUtc, window.endUtc, completedLimit]
    ).map(item)
    let createdCount =
      try Int64.fetchOne(db, sql: createdCountSQL, arguments: [window.startUtc, window.endUtc]) ?? 0
    let isToday = try WorkflowTimezone.todayYmdForConn(db) == day
    let unfinished = try Row.fetchAll(
      db, sql: unfinishedItemsSQL,
      arguments: ["day": day, "includesToday": isToday]
    ).map(item)
    let due = unfinished.filter { $0.dueDate == day }

    let habitRow = try Row.fetchOne(
      db, sql: "SELECT COUNT(*), COUNT(CASE WHEN c.value >= h.target_count THEN 1 END) " + reviewedHabitsSQL,
      arguments: [window.toDay, window.endUtc])
    let habitsTotal = (habitRow?[0] as Int64?) ?? 0
    let habitsCompleted = (habitRow?[1] as Int64?) ?? 0

    let anchorTimezone = try WorkflowTimezone.anchoredTimezoneName(db)
    let canonicalEventCount = try CalendarTimelineQueries.getCalendarTimeline(
      db, from: day, to: day, accessMode: .off, anchorTimezone: anchorTimezone
    ).count
    let providerEventCount =
      try Int.fetchOne(db, sql: providerEventCountSQL, arguments: [day]) ?? 0
    let eventCount = Int64(canonicalEventCount) + Int64(providerEventCount)

    return DaySummary(
      date: day, completedCount: completedCount, topCompleted: topCompleted,
      createdCount: createdCount, dueOpenCount: Int64(due.count),
      dueOpenTasks: Array(due.prefix(Int(dueOpenLimit))), unfinishedTasks: unfinished,
      habitsCompleted: habitsCompleted, habitsTotal: habitsTotal, eventCount: eventCount)
  }
}
