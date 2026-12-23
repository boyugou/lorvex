import Foundation
import LorvexDomain

/// A deletion result captured under the same SQLite writer transaction that
/// removed the row. MCP uses the pre-delete value for its rich response; a
/// post-commit read cannot reconstruct it safely once another process writes.
public struct McpDeletionReceipt<Entity: Sendable>: Sendable {
  public var previous: Entity?

  public init(previous: Entity?) {
    self.previous = previous
  }

  public var deleted: Bool { previous != nil }
}

/// The day's briefing after `set_daily_briefing`, with the text it replaced.
public struct McpDailyBriefingReceipt: Sendable, Equatable {
  public var date: String
  public var briefing: String?
  public var previous: String?

  public init(date: String, briefing: String?, previous: String?) {
    self.date = date
    self.briefing = briefing
    self.previous = previous
  }

  public var changed: Bool { briefing != previous }
}

/// A day's times after `save_daily_schedule`, read in the save's own write
/// transaction.
public struct McpDayTimesSaveReceipt: Sendable {
  /// The day, `yyyy-MM-dd`.
  public var date: String
  /// Every task with a time on the day, finished ones included, in start
  /// order.
  public var timedTasks: [LorvexTask]
  /// The unfinished tasks the save took a time from; they keep their planned
  /// date.
  public var clearedTasks: [LorvexTask]

  public init(date: String, timedTasks: [LorvexTask], clearedTasks: [LorvexTask]) {
    self.date = date
    self.timedTasks = timedTasks
    self.clearedTasks = clearedTasks
  }
}

public struct McpHabitBatchCompletionReceipt: Sendable {
  public var snapshot: HabitCatalogSnapshot
  public var completedIDs: [LorvexHabit.ID]
  public var notFoundIDs: [LorvexHabit.ID]
  public var alreadyCompleteIDs: [LorvexHabit.ID]
  /// Habits that exist but are archived, so no completion was written for them.
  public var archivedIDs: [LorvexHabit.ID]

  public init(
    snapshot: HabitCatalogSnapshot,
    completedIDs: [LorvexHabit.ID],
    notFoundIDs: [LorvexHabit.ID],
    alreadyCompleteIDs: [LorvexHabit.ID],
    archivedIDs: [LorvexHabit.ID] = []
  ) {
    self.snapshot = snapshot
    self.completedIDs = completedIDs
    self.notFoundIDs = notFoundIDs
    self.alreadyCompleteIDs = alreadyCompleteIDs
    self.archivedIDs = archivedIDs
  }
}

/// Per-row outcome of an MCP task-record batch create. Advice is derived from
/// the final batch state before the surrounding writer transaction commits, so
/// a concurrent delete/edit cannot turn a committed mutation into a response
/// failure or make the response describe a later database state.
public enum McpTaskRecordCreateOutcome: Sendable {
  /// `similar` holds the unfinished tasks from before the call whose titles say
  /// nearly the same.
  case created(task: LorvexTask, similar: [SimilarTask], advice: [TaskIntakeAdviceItem])
  case failed(reference: String, error: any Error)
}

/// One row of `batch_create_calendar_events`, parsed before the database call.
/// `reference` is response-only and is never persisted.
public struct McpCalendarEventCreateSpec: Sendable {
  public var reference: String
  public var draft: CalendarEventCreateDraft
  public var originalID: String?

  public init(reference: String, draft: CalendarEventCreateDraft, originalID: String?) {
    self.reference = reference
    self.draft = draft
    self.originalID = originalID
  }
}

public enum McpCalendarEventCreateOutcome: Sendable {
  case created(CalendarTimelineEvent)
  case failed(reference: String, error: any Error)
}

public struct McpTaskCalendarEventLinkReceipt: Sendable {
  public var calendarEventID: String
  public var changed: Bool

  public init(calendarEventID: String, changed: Bool) {
    self.calendarEventID = calendarEventID
    self.changed = changed
  }
}

/// MCP-only rich-return capability. Every method returns values captured under
/// the mutation's own `BEGIN IMMEDIATE`; the general app-facing service remains
/// free of wire-response concerns.
public protocol LorvexMcpMutationServicing: Sendable {
  func createListForMcpIfAbsent(_ list: ExportList) async throws -> LorvexList
  func createHabitForMcpIfAbsent(_ habit: ExportHabit) async throws -> LorvexHabit
  /// Create one event. A refused one throws out of its transaction, which also
  /// gives back a keyed call's idempotency claim.
  func createCalendarEventForMcp(_ spec: McpCalendarEventCreateSpec) async throws -> CalendarTimelineEvent
  func batchCreateCalendarEventsForMcp(
    _ specs: [McpCalendarEventCreateSpec]
  ) async throws -> [McpCalendarEventCreateOutcome]
  /// Create one task record (an id-preserving restore or a plain create, with its
  /// requested lifecycle transition, historical timestamps and checklist) in one
  /// `BEGIN IMMEDIATE` transaction. A refused record throws out of that
  /// transaction, so nothing of it lands and a keyed call's idempotency claim is
  /// given back with it: the same key works for a retry. `similar` is that of
  /// ``McpTaskRecordCreateOutcome/created(task:similar:advice:)``.
  func createTaskRecordForMcp(
    _ spec: TaskRecordCreateSpec
  ) async throws -> (task: LorvexTask, similar: [SimilarTask])
  func batchCreateTaskRecordsForMcp(
    _ specs: [TaskRecordCreateSpec], includeAdvice: Bool
  ) async throws -> [McpTaskRecordCreateOutcome]

  func deleteTaskForMcp(id: LorvexTask.ID) async throws -> McpDeletionReceipt<LorvexTask>
  func deleteListForMcp(id: LorvexList.ID) async throws -> McpDeletionReceipt<LorvexList>
  func deleteHabitForMcp(id: LorvexHabit.ID) async throws -> McpDeletionReceipt<LorvexHabit>
  func deleteMemoryForMcp(key: String) async throws -> McpDeletionReceipt<MemoryEntry>
  func deletePreferenceForMcp(key: String) async throws -> McpDeletionReceipt<String>

  func proposeTaskForMcp(
    draft: TaskCreateDraft, checklist: [String], reminders: [String], reason: String, reference: String,
    replacing: String?
  ) async throws -> String?

  func proposeDeadlineForMcp(
    taskID: String, expected: String?, proposed: String?, reason: String, reference: String, replacing: String?
  ) async throws -> String?
  func withdrawTaskProposalForMcp(reference: String, token: String) async throws -> Bool

  /// Set or clear the briefing for `date`: the assistant's short note on what
  /// matters that day. A `nil` or blank briefing clears it.
  func setDailyBriefingForMcp(date: String, briefing: String?) async throws
    -> McpDailyBriefingReceipt
  /// ``LorvexDayPlanningServicing/saveDayTimes(date:times:)`` with the tasks
  /// whose times the save cleared.
  func saveDayTimesForMcp(date: String, times: [LorvexTaskTime]) async throws
    -> McpDayTimesSaveReceipt

  func batchCompleteHabitsForMcp(
    ids: [LorvexHabit.ID], date: String
  ) async throws -> McpHabitBatchCompletionReceipt

  func linkTaskToCalendarEventForMcp(
    taskID: LorvexTask.ID, calendarEventID: CalendarTimelineEvent.ID
  ) async throws -> McpTaskCalendarEventLinkReceipt
  func unlinkTaskFromCalendarEventForMcp(
    taskID: LorvexTask.ID, calendarEventID: CalendarTimelineEvent.ID
  ) async throws -> McpTaskCalendarEventLinkReceipt
}
