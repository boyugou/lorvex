import Foundation
import GRDB
import LorvexDomain
import LorvexRuntime
import LorvexStore
import LorvexSync
import LorvexWorkflow

/// `LorvexReviewServicing` over the pure-Swift core.
///
/// Daily-review reads/writes go through `DailyReviewOpsRepo`; writes funnel
/// through the `+WriteSurface` adapter (one HLC version per mutation stamping
/// the parent row plus its link materializers). The write date is resolved and
/// staleness-gated via `DailyReviewDate.resolveDailyReviewWriteDate`, and the
/// non-optional repo `timezone` is taken from the active timezone preference.
/// Weekly review composes `WeeklyReview.loadWeeklyReviewSnapshot` with
/// ``snapshotLimits``. Mapping reuses `SwiftLorvexReviewDeserializers`.
extension SwiftLorvexCoreService {

  // MARK: - Daily review reads

  public func loadDailyReview(date: String?) async throws -> DailyReviewEntry? {
    try read { db in
      let resolved: String
      if let date, !date.isEmpty {
        resolved = date
      } else {
        resolved = try WorkflowTimezone.todayYmdForConn(db)
      }
      guard let row = try DailyReviewOpsRepo.getDailyReviewRow(db, date: resolved) else {
        return nil
      }
      return SwiftLorvexReviewDeserializers.dailyReview(row)
    }
  }

  public func getReviewHistory(from: String?, to: String?, limit: Int?) async throws
    -> [DailyReviewEntry]
  {
    try read { db in try Self.reviewHistory(db, from: from, to: to, limit: limit) }
  }

  public func searchReviewJournal(_ query: String, through day: String, limit: Int) async throws
    -> ReviewJournalSearchPage
  {
    try await ReviewJournalSearchPage.scan(query, through: day, limit: limit) { through, count in
      try read { db in
        try Row.fetchAll(
          db,
          sql: """
            SELECT date, summary, wins, blockers, learnings FROM daily_reviews
            WHERE date <= ? AND (summary <> '' OR wins <> '' OR blockers <> '' OR learnings <> '')
            ORDER BY date DESC LIMIT ?
            """, arguments: [through, count]
        ).map { row in
          ReviewJournalText(date: row[0], summary: row[1], wins: row[2], blockers: row[3], learnings: row[4])
        }
      }
    }
  }

  static func reviewHistory(
    _ db: Database, from: String?, to: String?, limit: Int?
  ) throws -> [DailyReviewEntry] {
    let query = DailyReviewHistoryQuery(
      since: from, until: to, limit: max(1, limit ?? 30), offset: 0)
    let page = try DailyReviewOpsRepo.listDailyReviewRows(db, query: query)
    return page.rows.map(SwiftLorvexReviewDeserializers.dailyReview)
  }

  // MARK: - Daily review writes

  public func upsertDailyReview(
    date: String?,
    summary: String,
    mood: Int?,
    energyLevel: Int?,
    wins: String?,
    blockers: String?,
    learnings: String?,
    linkedTaskIDs: [String],
    linkedListIDs: [String]
  ) async throws -> DailyReviewEntry {
    try await writeInteractiveDailyReview(
      date: date, summary: summary, mood: mood, energyLevel: energyLevel,
      wins: wins, blockers: blockers, learnings: learnings,
      linkedTaskIDs: linkedTaskIDs, linkedListIDs: linkedListIDs)
  }

  public func upsertDailyReviewPreservingLinks(
    date: String?,
    summary: String,
    mood: Int?,
    energyLevel: Int?,
    wins: String?,
    blockers: String?,
    learnings: String?
  ) async throws -> DailyReviewEntry {
    try await writeInteractiveDailyReview(
      date: date, summary: summary, mood: mood, energyLevel: energyLevel,
      wins: wins, blockers: blockers, learnings: learnings,
      linkedTaskIDs: nil, linkedListIDs: nil)
  }

  /// Shared interactive write funnel. `nil` link sets mean preserve the sets
  /// present inside this transaction; non-nil sets are a canonical full
  /// replacement. Keeping the tri-state private prevents public callers from
  /// accidentally treating omission as either clear or preserve.
  private func writeInteractiveDailyReview(
    date: String?,
    summary: String,
    mood: Int?,
    energyLevel: Int?,
    wins: String?,
    blockers: String?,
    learnings: String?,
    linkedTaskIDs: [String]?,
    linkedListIDs: [String]?
  ) async throws -> DailyReviewEntry {
    try withWrite { db, hlc, deviceId in
      let resolved = try Self.resolveReviewDate(db, requestedDate: date)
      return try persistDailyReview(
        db, hlc: hlc, deviceId: deviceId, date: resolved,
        summary: summary, mood: mood, energyLevel: energyLevel, wins: wins, blockers: blockers,
        learnings: learnings, linkedTaskIDs: linkedTaskIDs, linkedListIDs: linkedListIDs)
    }
  }

  public func saveDailyReviewEdits(date: String, base: DailyReviewDraftFields, draft: DailyReviewDraftFields)
    async throws -> DailyReviewEntry
  {
    try withWrite { db, hlc, deviceId in
      let day = try Self.resolveReviewDate(db, requestedDate: date)
      let stored = try DailyReviewOpsRepo.getDailyReviewRow(db, date: day)
        .map(SwiftLorvexReviewDeserializers.dailyReview)
      return try persistDailyReview(
        db, hlc: hlc, deviceId: deviceId, date: day,
        summary: draft.trimmedSummary == base.trimmedSummary ? (stored?.summary ?? "") : draft.trimmedSummary,
        mood: draft.mood == base.mood ? stored?.mood : draft.mood,
        energyLevel: draft.energy == base.energy ? stored?.energyLevel : draft.energy,
        wins: draft.trimmedWins == base.trimmedWins ? stored?.wins : draft.trimmedWins,
        blockers: draft.trimmedBlockers == base.trimmedBlockers ? stored?.blockers : draft.trimmedBlockers,
        learnings: draft.trimmedLearnings == base.trimmedLearnings ? stored?.learnings : draft.trimmedLearnings,
        linkedTaskIDs: nil, linkedListIDs: nil)
    }
  }

  private func persistDailyReview(
    _ db: Database, hlc: HlcSession, deviceId: String, date: String,
    summary: String, mood: Int?, energyLevel: Int?, wins: String?, blockers: String?,
    learnings: String?, linkedTaskIDs: [String]?, linkedListIDs: [String]?
  ) throws -> DailyReviewEntry {
    let timezone =
      try WorkflowTimezone.activeTimezoneName(db) ?? WorkflowTimezone.deviceTimezoneName
    let params = UpsertDailyReviewParams(
      date: date, summary: summary, mood: mood.map(Int64.init),
      energyLevel: energyLevel.map(Int64.init), wins: wins, blockers: blockers,
      learnings: learnings, timezone: timezone,
      version: hlc.nextVersionString(), now: SyncTimestampFormat.syncTimestampNow())
    let applied = try DailyReviewOpsRepo.upsertDailyReview(db, params: params)
    try DailyReviewOpsRepo.requireDailyReviewWriteApplied(applied, date: date)
    return try Self.finishDailyReviewWrite(
      db, service: self, hlc: hlc, deviceId: deviceId, date: date,
      operation: SyncNaming.opUpsert,
      linkedTaskIds: linkedTaskIDs, linkedListIds: linkedListIDs)
  }

  public func importDailyReview(
    date: String,
    summary: String,
    mood: Int?,
    energyLevel: Int?,
    wins: String?,
    blockers: String?,
    learnings: String?,
    timezone: String? = nil,
    updatedAt: String? = nil,
    linkedTaskIDs: [String]? = nil,
    linkedListIDs: [String]? = nil
  ) async throws -> DailyReviewEntry {
    try withWrite { db, hlc, deviceId in
      try self.writeImportedDailyReviewInTx(
        db, hlc: hlc, deviceId: deviceId, date: date, summary: summary, mood: mood,
        energyLevel: energyLevel, wins: wins, blockers: blockers, learnings: learnings,
        timezone: timezone, updatedAt: updatedAt,
        linkedTaskIDs: linkedTaskIDs, linkedListIDs: linkedListIDs)
    }
  }

  public func importDailyReviewIfAbsent(
    date: String,
    summary: String,
    mood: Int?,
    energyLevel: Int?,
    wins: String?,
    blockers: String?,
    learnings: String?,
    timezone: String?,
    updatedAt: String?,
    linkedTaskIDs: [String]?,
    linkedListIDs: [String]?
  ) async throws -> Bool {
    try withWrite { db, hlc, deviceId in
      // A daily review is a singleton per date. A non-destructive restore skips a
      // date a concurrent write already holds (no overwrite of newer journal
      // content) and one the user deleted after the backup (no resurrection at a
      // fresh dominating import HLC). Both checks share this write lock.
      let resolved = try Self.canonicalReviewDate(date)
      if try Int.fetchOne(
        db, sql: "SELECT 1 FROM daily_reviews WHERE date = ?", arguments: [resolved]) != nil
      {
        return false
      }
      if try Tombstone.isTombstoned(db, entityType: EntityName.dailyReview, entityId: resolved) {
        return false
      }
      _ = try self.writeImportedDailyReviewInTx(
        db, hlc: hlc, deviceId: deviceId, date: date, summary: summary, mood: mood,
        energyLevel: energyLevel, wins: wins, blockers: blockers, learnings: learnings,
        timezone: timezone, updatedAt: updatedAt,
        linkedTaskIDs: linkedTaskIDs, linkedListIDs: linkedListIDs)
      return true
    }
  }

  /// Upsert one imported daily review (a singleton per `date`) and finish the
  /// write (link projections, sync envelope, changelog), inside the caller's
  /// transaction. Shared by ``importDailyReview`` (overwrite-on-reimport) and
  /// ``importDailyReviewIfAbsent`` (skip-if-present/tombstoned); the latter guards
  /// the date before calling, so its upsert path only ever inserts. Import is a
  /// trust boundary, so the free-text fields are scrubbed here (the sync-apply
  /// path is byte-exact); it is exempt from the interactive staleness window (a
  /// backup legitimately carries reviews older than the interactive write band).
  func writeImportedDailyReviewInTx(
    _ db: Database, hlc: HlcSession, deviceId: String, date: String, summary: String, mood: Int?,
    energyLevel: Int?, wins: String?, blockers: String?, learnings: String?,
    timezone: String?, updatedAt: String?, linkedTaskIDs: [String]?, linkedListIDs: [String]?
  ) throws -> DailyReviewEntry {
    let resolved = try Self.canonicalReviewDate(date)
    let resolvedTaskIDs = try Self.canonicalImportedEntityIDs(
      linkedTaskIDs ?? [], kind: .task, field: "daily review linkedTaskIDs")
    let resolvedListIDs = try Self.canonicalImportedEntityIDs(
      linkedListIDs ?? [], kind: .list, field: "daily review linkedListIDs")
    let resolvedTimezone =
      try timezone?.nilIfReviewBlank
      ?? WorkflowTimezone.activeTimezoneName(db)
      ?? WorkflowTimezone.deviceTimezoneName
    let now = try Self.canonicalImportTimestamp(
      updatedAt, field: "daily review updatedAt", fallback: SyncTimestampFormat.syncTimestampNow())
    // Import is local authoring: it rides syncUpsertDailyReview only for its
    // historical-date semantics, so the local text budgets still apply — a
    // restored review can never exceed what the app itself could have written.
    try DailyReviewOpsRepo.validateReviewTextBudgets(
      summary: summary, wins: wins, blockers: blockers, learnings: learnings)
    let applied = try DailyReviewOpsRepo.syncUpsertDailyReview(
      db,
      date: resolved,
      summary: DailyReviewOpsRepo.scrubReviewText(summary),
      mood: mood.map(Int64.init),
      energyLevel: energyLevel.map(Int64.init),
      wins: DailyReviewOpsRepo.scrubReviewText(wins),
      blockers: DailyReviewOpsRepo.scrubReviewText(blockers),
      learnings: DailyReviewOpsRepo.scrubReviewText(learnings),
      timezone: resolvedTimezone,
      version: hlc.nextVersionString(),
      createdAt: now,
      updatedAt: now,
      versionCmp: ">")
    try DailyReviewOpsRepo.requireDailyReviewWriteApplied(applied, date: resolved)
    return try Self.finishDailyReviewWrite(
      db, service: self, hlc: hlc, deviceId: deviceId, date: resolved,
      operation: SyncNaming.opUpsert,
      linkedTaskIds: resolvedTaskIDs,
      linkedListIds: resolvedListIDs)
  }

  public func amendDailyReview(date: String, patch: DailyReviewPatch) async throws
    -> DailyReviewEntry
  {
    try withWrite { db, hlc, deviceId in
      guard try DailyReviewOpsRepo.getDailyReviewRow(db, date: date) != nil else {
        throw LorvexCoreError.unsupportedOperation("No daily review exists for '\(date)' to amend.")
      }
      let timezone =
        try WorkflowTimezone.activeTimezoneName(db) ?? WorkflowTimezone.deviceTimezoneName
      let params = AmendDailyReviewParams(
        date: date, summary: patch.summary, mood: patch.mood.map(Int64.init),
        energyLevel: patch.energyLevel.map(Int64.init), wins: patch.wins,
        blockers: patch.blockers, learnings: patch.learnings,
        timezoneBackfill: timezone, version: hlc.nextVersionString(),
        now: SyncTimestampFormat.syncTimestampNow())
      let applied = try DailyReviewOpsRepo.amendDailyReview(db, params: params)
      try DailyReviewOpsRepo.requireDailyReviewWriteApplied(applied, date: date)
      // Link projections are only re-materialized when the patch carried them;
      // an absent (nil) set preserves the existing links.
      return try Self.finishDailyReviewWrite(
        db, service: self, hlc: hlc, deviceId: deviceId, date: date, operation: "update",
        linkedTaskIds: patch.linkedTaskIDs, linkedListIds: patch.linkedListIDs)
    }
  }

  /// Read ownership in the same snapshot as the tasks. Only the marker
  /// belongs in Review, never the request or the assistant's reply.
  private static func markHandoffs(_ db: Database) throws -> (ReviewTaskSummary) -> ReviewTaskSummary {
    let markers = try TaskDelegationRepo.delegations(db, assignee: TaskDelegationAssignee.assistant)
      .mapValues { $0.state == .assistant ? LorvexTaskDelegationMarker.withAssistant : .assistantReplied }
    return { task in
      var summary = task
      summary.handoff = markers[task.id]
      return summary
    }
  }

  private static func reviewWithHandoffs(_ snapshot: WeeklyReview.Snapshot, db: Database) throws -> WeeklyReviewSnapshot
  {
    var review = SwiftLorvexReviewDeserializers.weeklyReview(snapshot)
    let mark = try markHandoffs(db)
    review.frequentlyDeferred = review.frequentlyDeferred.map(mark)
    review.overdueTasks = review.overdueTasks.map(mark)
    return review
  }

  // MARK: - Weekly review

  public func loadWeeklyReview() async throws -> WeeklyReviewSnapshot {
    try read { db in
      let snapshot = try WeeklyReview.loadWeeklyReviewSnapshot(db, limits: Self.snapshotLimits)
      return try Self.reviewWithHandoffs(snapshot, db: db)
    }
  }

  /// `weekOf` anchors the 7-day window's final day (any valid `YYYY-MM-DD`);
  /// `nil` keeps the trailing window ending today. The MCP tool advertises
  /// "any week", so an ignored anchor would silently hand the assistant the
  /// wrong week's numbers.
  public func getWeeklyReviewSnapshot(weekOf: String?) async throws -> WeeklyReviewSnapshot {
    guard let weekOf else { return try await loadWeeklyReview() }
    let anchor = try Self.canonicalReviewDate(weekOf)
    return try read { db in
      let snapshot = try WeeklyReview.loadWeeklyReviewSnapshot(
        db, limits: Self.snapshotLimits, endingOn: anchor)
      return try Self.reviewWithHandoffs(snapshot, db: db)
    }
  }

  public func loadWeekShape(endingOn day: String, timeZone: TimeZone) async throws -> LorvexWeekShape {
    try read { db in
      let counts = try WeeklyReview.dailyCompletionCounts(db, endingOn: day, timeZone: timeZone)
      return LorvexWeekShape(days: counts.map { .init(key: $0.day, finished: $0.finished) })
    }
  }

  public func loadJournalFollowUpTasks(days: [String]) async throws -> [JournalFollowUpTask] {
    let days = Set(days.filter { IsoDate.parse($0) != nil })
    guard !days.isEmpty else { return [] }
    // Search the existing notes index once for the visible journal dates.
    let phrases = days.sorted().map { "\"\($0)\"" }
    let query = "body : (" + phrases.joined(separator: " OR ") + ")"
    return try read { db in
      let rows = try Row.fetchAll(
        db,
        sql: """
          SELECT t.id, t.title, t.body, t.planned_date, t.status
          FROM tasks_fts JOIN tasks AS t ON t.rowid = tasks_fts.rowid
          WHERE tasks_fts MATCH ? AND t.archived_at IS NULL AND t.status != 'cancelled'
          ORDER BY t.created_at, t.id
          """, arguments: [query])
      return rows.compactMap { row in
        guard let body: String = row["body"], let source = JournalFollowUpTask.source(in: body),
          days.contains(source.day), let status = LorvexTask.Status(rawValue: row["status"])
        else { return nil }
        return JournalFollowUpTask(
          id: row["id"], title: row["title"], plannedDay: row["planned_date"],
          status: status, sourceDay: source.day, excerpt: source.excerpt)
      }
    }
  }

  public func loadCompletedReviewTasks(in period: ReviewCompletedPeriod) async throws -> [ReviewTaskSummary] {
    try read { db in
      switch period {
      case .day(let date):
        try DayReview.allCompletedTasks(db, on: date).map(SwiftLorvexReviewDeserializers.taskSummary)
      case .week(let end):
        try WeeklyReview.allCompletedTasks(db, endingOn: end).map(SwiftLorvexReviewDeserializers.taskSummary)
      }
    }
  }

  /// How many of the day's still-open due tasks the day review lists; its
  /// sentence counts them all.
  static let dayDueOpenLimit: UInt32 = 5

  public func loadDaySummary(date: String, completedLimit: Int) async throws -> DayReviewSummary {
    let anchor = try Self.canonicalReviewDate(date)
    let limit = UInt32(min(max(completedLimit, 1), 50))
    return try read { db in
      let summary = try DayReview.loadDaySummary(
        db, date: anchor, completedLimit: limit, dueOpenLimit: Self.dayDueOpenLimit)
      let mark = try Self.markHandoffs(db)
      return DayReviewSummary(
        date: summary.date,
        completedCount: Int(summary.completedCount),
        topCompleted: summary.topCompleted.map(SwiftLorvexReviewDeserializers.taskSummary),
        createdCount: Int(summary.createdCount),
        dueOpenCount: Int(summary.dueOpenCount),
        dueOpenTasks: summary.dueOpenTasks.map { mark(SwiftLorvexReviewDeserializers.taskSummary($0)) },
        unfinishedTasks: summary.unfinishedTasks.map { mark(SwiftLorvexReviewDeserializers.taskSummary($0)) },
        habitsCompleted: Int(summary.habitsCompleted),
        habitsTotal: Int(summary.habitsTotal),
        eventCount: Int(summary.eventCount))
    }
  }

  public func getWeeklyReviewBrief(
    completedLimit: Int?,
    stalledListsLimit: Int?,
    deferredLimit: Int?,
    somedayLimit: Int?
  ) async throws -> WeeklyReviewBriefModel {
    let limits = WeeklyReview.BriefLimits(
      completedThisWeek: UInt32(
        WeeklyReviewBriefLimitPolicy.bounded(
          completedLimit, default: WeeklyReviewBriefLimitPolicy.completedDefault)),
      stalledLists: UInt32(
        WeeklyReviewBriefLimitPolicy.bounded(
          stalledListsLimit, default: WeeklyReviewBriefLimitPolicy.stalledDefault)),
      frequentlyDeferred: UInt32(
        WeeklyReviewBriefLimitPolicy.bounded(
          deferredLimit, default: WeeklyReviewBriefLimitPolicy.deferredDefault)),
      somedayItems: UInt32(
        WeeklyReviewBriefLimitPolicy.bounded(
          somedayLimit, default: WeeklyReviewBriefLimitPolicy.somedayDefault)))
    return try read { db in
      SwiftLorvexReviewDeserializers.weeklyReviewBrief(
        try WeeklyReview.loadWeeklyReviewBrief(db, limits: limits))
    }
  }

  // MARK: - Helpers

  /// Section caps for the week review snapshot behind the app's week page and
  /// the Weekly Review intent.
  private static let snapshotLimits = WeeklyReview.SnapshotLimits(
    topCompleted: 5, stalledLists: 3, frequentlyDeferred: 5, overdueTasks: 5, somedayItems: 5)

  /// Format-only date validation for the import path: any valid calendar date
  /// is accepted, with no staleness/future window.
  private static func canonicalReviewDate(_ value: String) throws -> String {
    guard case .success(let ymd) = IsoDate.parseIsoDate(value) else {
      throw LorvexCoreError.unsupportedOperation(
        "daily review date '\(value)' is not a valid YYYY-MM-DD calendar date")
    }
    return ymd.canonicalString
  }

  private static func resolveReviewDate(_ db: Database, requestedDate: String?) throws -> String {
    let today = try WorkflowTimezone.todayYmdForConn(db)
    switch DailyReviewDate.resolveDailyReviewWriteDate(requestedDate: requestedDate, today: today) {
    case .success(let resolved): return resolved
    case .failure(let error):
      throw LorvexCoreError.validation(field: "date", message: error.description)
    }
  }

  /// Re-materialize the daily-review link tables (when provided), write the
  /// changelog row, and re-read the enriched row to return.
  private static func finishDailyReviewWrite(
    _ db: Database,
    service: SwiftLorvexCoreService,
    hlc: HlcSession,
    deviceId: String,
    date: String,
    operation: String,
    initiatedBy: String? = nil,
    linkedTaskIds: [String]? = nil,
    linkedListIds: [String]? = nil
  ) throws -> DailyReviewEntry {
    try DailyReviewOpsRepo.validateLocalReviewLinkCounts(
      taskIds: linkedTaskIds, listIds: linkedListIds)
    if let linkedTaskIds {
      try DailyReviewOpsRepo.materializeReviewTaskLinks(db, date: date, taskIds: linkedTaskIds)
    }
    if let linkedListIds {
      try DailyReviewOpsRepo.materializeReviewListLinks(db, date: date, listIds: linkedListIds)
    }
    try service.enqueueUpsert(
      db, hlc: hlc, deviceId: deviceId, kind: .dailyReview, entityId: date)
    try service.writeChangelogRow(
      db,
      ChangelogEntry(
        operation: operation, entityType: EntityName.dailyReview, entityId: date,
        summary: "Daily review for \(date)", initiatedBy: initiatedBy),
      deviceId: deviceId)
    // The outbox stamps the row. Return that committed version to the editor.
    guard let row = try DailyReviewOpsRepo.getDailyReviewRow(db, date: date) else {
      throw StoreError.notFound(entity: EntityName.dailyReview, id: date)
    }
    return SwiftLorvexReviewDeserializers.dailyReview(row)
  }
}

private extension String {
  var nilIfReviewBlank: String? {
    trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : self
  }
}
