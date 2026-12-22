import Foundation
import GRDB
import LorvexDomain
import LorvexStore

extension SwiftLorvexCoreService {
  /// Captures the complete selected export in one GRDB read transaction. Every
  /// category, aggregate child, and native task root is therefore projected
  /// from the same SQLite snapshot even while another app process writes the
  /// shared store.
  public func loadSnapshotForDataExport(
    entities: [String], includeNativeTaskGraph: Bool
  ) async throws -> LorvexDataExportSnapshot {
    let all = entities.isEmpty || entities.contains("all")
    let selected = Set(entities)
    let habitDate = LorvexDateFormatters.ymd.string(from: Date())
    return try read { db in
      let include = { (category: LorvexDataExportCategory) -> Bool in
        all || selected.contains(category.rawValue)
      }

      let tasks: [ExportTask]?
      let nativeTaskGraph: NativeTaskGraphSnapshot?
      var needsPortableFallback = false
      if include(.tasks) {
        tasks = try Self.portableTasksForDataExport(db)
        if includeNativeTaskGraph {
          let projection = try Self.validatedNativeTaskExport(
            db,
            includeTaskCalendarEventLinkControlState: include(.taskCalendarEventLinks),
            allowPortableFallback: true)
          try Self.validateTaskExportIdentityClosure(
            portableTasks: tasks ?? [], nativeGraph: projection.graph)
          nativeTaskGraph = projection.graph
          needsPortableFallback = projection.needsPortableFallback
        } else {
          nativeTaskGraph = nil
        }
      } else {
        tasks = nil
        nativeTaskGraph = nil
      }

      let lists = include(.lists) ? try Self.listsForDataExport(db) : nil
      let tags = include(.tags) ? try Self.tagsForDataExport(db) : nil
      let habits =
        include(.habits)
        ? try Self.habitsForDataExport(db, date: habitDate)
        : nil

      let calendarBundle: ExportCalendarBundle?
      if include(.calendarEvents) {
        let cutovers = try Self.calendarSeriesCutoversForDataExport(db)
        Self.afterCalendarCutoverExportReadForTesting?()
        let events = try Self.calendarEventsForDataExport(db)
        try Self.validateCalendarBundleForDataExport(db, cutovers: cutovers, events: events)
        calendarBundle = ExportCalendarBundle(cutovers: cutovers, events: events)
      } else {
        calendarBundle = nil
      }

      let dailyReviews =
        include(.dailyReviews)
        ? try Self.dailyReviewsForDataExport(db)
        : nil
      let dailyBriefings =
        include(.dailyBriefings)
        ? try Self.dailyBriefingsForDataExport(db)
        : nil

      let taskCalendarEventLinks =
        include(.taskCalendarEventLinks)
        ? try Self.taskCalendarEventLinksForDataExport(db)
        : nil
      let memory = include(.memory) ? try Self.memoryForDataExport(db) : nil
      let preferences =
        include(.preferences)
        ? try Self.preferencesForDataExport(db)
        : nil

      if let nativeTaskGraph {
        do {
          try NativeTaskGraphArchiveClosureValidator.validate(
            nativeTaskGraph,
            exportedListIDs: lists.map { Set($0.map(\.id)) },
            exportedTagIDs: tags.map { Set($0.map(\.id)) })
        } catch {
          throw LorvexCoreError.validation(
            field: "nativeTaskGraph",
            message:
              "Task data is not closed under its selected list and tag roots. Retry after database recovery finishes."
          )
        }
      }

      let payload = LorvexDataExportPayload(
        tasks: tasks, nativeTaskGraph: needsPortableFallback ? nil : nativeTaskGraph,
        lists: lists, tags: tags,
        habits: habits, calendarSeriesCutovers: calendarBundle?.cutovers,
        calendarEvents: calendarBundle?.events, dailyReviews: dailyReviews,
        dailyBriefings: dailyBriefings,
        taskCalendarEventLinks: taskCalendarEventLinks, memory: memory,
        preferences: preferences)
      let deviceID = try SyncCheckpoints.get(db, key: SyncCheckpoints.keyDeviceId)
      return LorvexDataExportSnapshot(
        payload: payload, sourceDeviceID: deviceID, needsPortableTaskRestore: needsPortableFallback)
    }
  }

  static func listsForDataExport(_ db: Database) throws -> [ExportList] {
    let active = try ListRepo.getAllListsWithCounts(db)
      .map(SwiftLorvexListDeserializers.list)
    afterActiveListsExportReadForTesting?()
    let archived = try ListRepo.getListsWithCountsPage(
      db, limit: nil, scope: .archived
    ).rows.map(SwiftLorvexListDeserializers.list)
    return (active + archived).map(ExportList.init(from:))
  }

  static func habitsForDataExport(
    _ db: Database, date: String
  ) throws -> [ExportHabit] {
    let active = try loadHabitsSnapshot(db, date: date).habits
    let archived = try loadHabitsSnapshot(db, date: date, archived: true).habits
    // `LorvexHabit` is the display projection and carries no creation instant,
    // so the rows' `created_at` is read alongside it. Without it every restored
    // habit reports its adherence over the single day of the import.
    var createdAtByID: [String: String] = [:]
    for row in try Row.fetchAll(db, sql: "SELECT id, created_at FROM habits") {
      let id: String = row["id"]
      let createdAt: String? = row["created_at"]
      createdAtByID[id] = createdAt
    }
    return try (active + archived).map { habit in
      let completionCount =
        try Int.fetchOne(
          db,
          sql: "SELECT COUNT(*) FROM habit_completions WHERE habit_id = ?",
          arguments: [habit.id]) ?? 0
      try validateExportRowCount(
        category: "habit_completions:\(habit.id)", count: completionCount,
        limit: LorvexDataExportWindow.habitCompletionLimit)
      let completions = try habitCompletionsSnapshot(
        db, id: habit.id, from: nil, to: nil,
        limit: LorvexDataExportWindow.habitCompletionLimit
      ).completions.map(ExportHabitCompletion.init(from:))
      let skips = try habitSkipsForDataExport(db, id: habit.id)
      let reminderPolicies = try habitReminderPoliciesForDataExport(db, id: habit.id)
        .map(ExportHabitReminderPolicy.init(from:))
      return ExportHabit(
        from: habit, createdAt: createdAtByID[habit.id], completions: completions,
        skips: skips, reminderPolicies: reminderPolicies)
    }
  }

  /// Every skipped day of one habit, ascending by date.
  static func habitSkipsForDataExport(
    _ db: Database, id: String
  ) throws -> [ExportHabitSkip] {
    let count =
      try Int.fetchOne(
        db, sql: "SELECT COUNT(*) FROM habit_skips WHERE habit_id = ?", arguments: [id]) ?? 0
    try validateExportRowCount(
      category: "habit_skips:\(id)", count: count,
      limit: LorvexDataExportWindow.habitCompletionLimit)
    return try Row.fetchAll(
      db,
      sql: """
        SELECT skipped_date, created_at, updated_at FROM habit_skips
        WHERE habit_id = ? ORDER BY skipped_date ASC
        """,
      arguments: [id]
    ).map {
      ExportHabitSkip(
        skippedDate: $0["skipped_date"], createdAt: $0["created_at"], updatedAt: $0["updated_at"])
    }
  }

  static func dailyReviewsForDataExport(_ db: Database) throws -> [ExportDailyReview] {
    let count = try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM daily_reviews") ?? 0
    try validateExportRowCount(
      category: LorvexDataExportCategory.dailyReviews.rawValue, count: count,
      limit: LorvexDataExportWindow.reviewHistoryLimit)
    return try reviewHistory(
      db, from: nil, to: nil, limit: LorvexDataExportWindow.reviewHistoryLimit
    ).map(ExportDailyReview.init(from:))
  }

  /// A bounded v1 in-memory export may reject an implausibly large category,
  /// but it must never silently return only the first `limit` rows.
  static func validateExportRowCount(category: String, count: Int, limit: Int) throws {
    if count > limit {
      throw LorvexDataExportError.categoryRowLimitExceeded(
        category: category, count: count, limit: limit)
    }
  }

  /// The preferences a backup carries. A default list that no longer exists
  /// stays out: new tasks already go to the Inbox in its place, and a file that
  /// names a list it does not hold is refused as inconsistent.
  static func preferencesForDataExport(_ db: Database) throws -> [ExportPreference] {
    try readPreferences(db)
      .filter { !PreferenceKeys.isExcludedFromPreferenceEntitySync($0.key) }
      .filter {
        guard $0.key == PreferenceKeys.prefDefaultListId, let id = preferenceString($0.value) else { return true }
        return try Int.fetchOne(db, sql: "SELECT 1 FROM lists WHERE id = ?", arguments: [id]) != nil
      }
      .sorted { $0.key < $1.key }
      .map { ExportPreference(key: $0.key, value: $0.value) }
  }
}
