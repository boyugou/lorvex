import LorvexDomain

/// The surfaces that show what a committed local write changed.
///
/// A write names the tables it changed. Each table holds one kind of entity,
/// and ``InboundReloadScope`` already names the surfaces that show each kind, so
/// a local write and a synced one reload the same surfaces.
public struct LocalChangeScope: Sendable, Equatable {
  public private(set) var domains: Set<InboundReloadDomain>
  /// Task rows supply the searchable title, due day and visibility.
  /// A checklist edit refreshes task views but leaves those fields alone.
  public private(set) var changesSearchedTasks: Bool
  /// Whether a list, a habit, a review or an event changed. The system's search
  /// index holds these beside the tasks.
  public private(set) var changesSearchedContent: Bool

  /// The scope of a change to `tables`, or nil when it can reach any surface: a
  /// preference, a merge, or a table this type does not know.
  public init?(changedTables tables: Set<String>) {
    var kinds: Set<EntityKind> = []
    for table in tables where !Self.isUnshown(table) {
      guard let kind = Self.kinds[table] else { return nil }
      kinds.insert(kind)
    }
    changesSearchedTasks = kinds.contains(.task)
    changesSearchedContent = !kinds.isDisjoint(with: Self.searchedKinds)
    if kinds.isEmpty {
      domains = []
    } else if let domains = InboundReloadScope.domains(for: kinds) {
      self.domains = domains
    } else {
      return nil
    }
  }

  public func merged(with other: Self) -> Self {
    var merged = self
    merged.domains.formUnion(other.domains)
    merged.changesSearchedTasks = changesSearchedTasks || other.changesSearchedTasks
    merged.changesSearchedContent = changesSearchedContent || other.changesSearchedContent
    return merged
  }

  private static let searchedKinds: Set<EntityKind> = [
    .list, .habit, .dailyReview, .calendarEvent, .calendarSeriesCutover,
  ]

  private static let kinds: [String: EntityKind] = [
    "tasks": .task,
    "task_recurrence_exceptions": .task,
    "task_checklist_items": .taskChecklistItem,
    "task_reminders": .taskReminder,
    "task_reminder_delivery_state": .taskReminder,
    "task_tags": .taskTag,
    "task_dependencies": .taskDependency,
    "task_delegations": .taskDelegation,
    "task_calendar_event_links": .taskCalendarEventLink,
    "task_provider_event_links": .taskCalendarEventLink,
    "lists": .list,
    "tags": .tag,
    "calendar_events": .calendarEvent,
    "calendar_series_cutovers": .calendarSeriesCutover,
    "provider_calendar_events": .calendarEvent,
    "provider_scope_runtime_state": .calendarEvent,
    "habits": .habit,
    "habit_weekdays": .habit,
    "habit_completions": .habitCompletion,
    "habit_skips": .habitSkip,
    "habit_reminder_policies": .habitReminderPolicy,
    "habit_reminder_delivery_state": .habitReminderPolicy,
    "daily_reviews": .dailyReview,
    "daily_review_task_links": .dailyReview,
    "daily_review_list_links": .dailyReview,
    "daily_briefings": .dailyBriefing,
    "memories": .memory,
    "ai_changelog": .aiChangelog,
    "ai_changelog_entities": .aiChangelog,
    "error_logs": .aiChangelog,
    "preferences": .preference,
    "device_state": .deviceState,
    "sync_entity_redirects": .entityRedirect,
  ]

  /// Bookkeeping no surface shows: counters, receipts, search tables, and the
  /// sync engine's own records.
  static func isUnshown(_ table: String) -> Bool {
    if kinds[table] != nil { return false }
    return ["local_", "sync_", "sqlite_", "tasks_fts", "calendar_events_fts"].contains { table.hasPrefix($0) }
      || table == "mcp_idempotency" || table == "schema_migrations"
  }
}
