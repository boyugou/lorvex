import Foundation
import LorvexWorkflow

public struct WeeklyReviewSnapshot: Equatable, Sendable {
  public var windowTitle: String
  public var completedThisWeek: Int
  public var createdThisWeek: Int
  public var overdueOpen: Int
  public var deferredOpen: Int
  public var someday: Int
  public var estimateCoverageRatio: Double?
  public var topCompleted: [ReviewTaskSummary]
  public var frequentlyDeferred: [ReviewTaskSummary]
  /// Open tasks due before the window's last day, earliest due first; the
  /// `overdueOpen` field above is the total count.
  public var overdueTasks: [ReviewTaskSummary]
  /// The most recently parked Someday/Maybe items (`status='someday'`), ordered
  /// `created_at DESC` — someday entries are undated, so recency is the axis a
  /// review pass scans by. The `someday` field above is the total count.
  public var topSomeday: [ReviewTaskSummary]

  public init(
    windowTitle: String,
    completedThisWeek: Int,
    createdThisWeek: Int,
    overdueOpen: Int,
    deferredOpen: Int,
    someday: Int,
    estimateCoverageRatio: Double?,
    topCompleted: [ReviewTaskSummary],
    frequentlyDeferred: [ReviewTaskSummary],
    overdueTasks: [ReviewTaskSummary] = [],
    topSomeday: [ReviewTaskSummary]
  ) {
    self.windowTitle = windowTitle
    self.completedThisWeek = completedThisWeek
    self.createdThisWeek = createdThisWeek
    self.overdueOpen = overdueOpen
    self.deferredOpen = deferredOpen
    self.someday = someday
    self.estimateCoverageRatio = estimateCoverageRatio
    self.topCompleted = topCompleted
    self.frequentlyDeferred = frequentlyDeferred
    self.overdueTasks = overdueTasks
    self.topSomeday = topSomeday
  }
}

extension WeeklyReviewSnapshot {
  /// How many of the week's finished tasks the capped ``topCompleted`` list
  /// leaves out of ``completedThisWeek``.
  public var hiddenCompletedCount: Int { max(0, completedThisWeek - topCompleted.count) }

  /// A historical week and a week straddling New Year need their years
  /// even when the page is opened directly from a journal link.
  public func journalRangeLabel(today: String, locale: Locale = .autoupdatingCurrent) -> String {
    let thisYear = today.prefix(4)
    let showsYear = windowTitle.components(separatedBy: " - ").contains { $0.prefix(4) != thisYear }
    return windowRangeLabel(locale: locale, includesYear: showsYear)
  }

  /// The window as a localized month-and-day range for a page's date line
  /// ("September 22 – 28", "September 29 – October 5"), read from the
  /// `"YYYY-MM-DD - YYYY-MM-DD"` form the core writes into `windowTitle`.
  /// With `includesYear`, the range carries its year ("September 22 – 28,
  /// 2026") for text read outside the week. A `windowTitle` in any other form
  /// is returned unchanged.
  public func windowRangeLabel(locale: Locale = .autoupdatingCurrent, includesYear: Bool = false) -> String {
    let parts = windowTitle.components(separatedBy: " - ")
    guard parts.count == 2,
      let start = LorvexDateFormatters.ymd.date(from: parts[0]),
      let end = LorvexDateFormatters.ymd.date(from: parts[1]),
      start <= end
    else { return windowTitle }
    let style = Date.IntervalFormatStyle.interval.month(.wide).day().locale(locale)
    return (start..<end).formatted(includesYear ? style.year() : style)
  }
}

public struct DailyReviewEntry: Equatable, Sendable {
  public static func canEdit(on date: String, today: String) -> Bool {
    guard date <= today,
      case .success = DailyReviewDate.resolveDailyReviewWriteDate(requestedDate: date, today: today)
    else { return false }
    return true
  }

  /// Recent journal dates offered by the native editors, newest first.
  /// The storage policy also allows tomorrow as clock drift compensation.
  public static func recentDates(through today: String) -> [String] {
    (0...DailyReviewDate.maxStalenessDays).compactMap {
      LorvexDateFormatters.ymdUTCAddingDays(today, days: -$0)
    }
  }

  public var date: String
  public var summary: String
  public var mood: Int?
  public var energyLevel: Int?
  public var wins: String?
  public var blockers: String?
  public var learnings: String?
  public var timezone: String?
  public var updatedAt: String?
  /// The stored row's HLC version. Unlike `updatedAt`, this orders edits
  /// even when an import preserves the original timestamp.
  public var storageVersion: String?
  public var linkedTaskIDs: [String]
  public var linkedListIDs: [String]

  public init(
    date: String,
    summary: String,
    mood: Int?,
    energyLevel: Int?,
    wins: String?,
    blockers: String?,
    learnings: String?,
    timezone: String?,
    updatedAt: String?,
    linkedTaskIDs: [String],
    linkedListIDs: [String],
    storageVersion: String? = nil
  ) {
    self.date = date
    self.summary = summary
    self.mood = mood
    self.energyLevel = energyLevel
    self.wins = wins
    self.blockers = blockers
    self.learnings = learnings
    self.timezone = timezone
    self.updatedAt = updatedAt
    self.linkedTaskIDs = linkedTaskIDs
    self.linkedListIDs = linkedListIDs
    self.storageVersion = storageVersion
  }

  /// A completed read or write may carry a snapshot older than the entry
  /// already on screen. Preserve that entry when its version proves it newer.
  public func preferringNewerVersion(_ entry: Self?) -> Self {
    guard let entry, entry.date == date, let current = storageVersion,
      let other = entry.storageVersion, other > current
    else { return self }
    return entry
  }

  /// A missing row has no version to order. Apply it only while the editor
  /// still holds the same stored entry it held when the read began.
  public static func canAdoptRead(_ read: Self?, over current: Self?, startedFrom baseline: Self?) -> Bool {
    current == baseline && (read != nil || current?.storageVersion == baseline?.storageVersion)
  }

  /// A storage version can advance independently of the entry's content.
  public static func == (lhs: Self, rhs: Self) -> Bool {
    lhs.date == rhs.date
      && lhs.summary == rhs.summary
      && lhs.mood == rhs.mood
      && lhs.energyLevel == rhs.energyLevel
      && lhs.wins == rhs.wins
      && lhs.blockers == rhs.blockers
      && lhs.learnings == rhs.learnings
      && lhs.timezone == rhs.timezone
      && lhs.updatedAt == rhs.updatedAt
      && lhs.linkedTaskIDs == rhs.linkedTaskIDs
      && lhs.linkedListIDs == rhs.linkedListIDs
  }

  /// A journal can consist of a single written field or a rating.
  public var hasJournalContent: Bool {
    mood != nil || energyLevel != nil
      || [summary, wins, blockers, learnings].contains { $0?.trimmedNilIfEmpty != nil }
  }

  /// True when saving a review with these editor fields would leave `review`
  /// (`nil` for a day with no entry) as it is. A save stores every text section
  /// trimmed, so a section that differs from the stored copy only by whitespace
  /// around its text is the same entry, and a blank section is the same as none.
  /// Each editor that autosaves a review decides "has unsaved edits" through
  /// this, so the Mac and the phone agree on what counts as an edit.
  public static func isStored(
    summary: String, wins: String, blockers: String, learnings: String,
    mood: Int?, energy: Int?, as review: DailyReviewEntry?
  ) -> Bool {
    summary.trimmedNilIfEmpty == review?.summary.trimmedNilIfEmpty
      && wins.trimmedNilIfEmpty == review?.wins.trimmedNilIfEmpty
      && blockers.trimmedNilIfEmpty == review?.blockers.trimmedNilIfEmpty
      && learnings.trimmedNilIfEmpty == review?.learnings.trimmedNilIfEmpty
      && mood == review?.mood
      && energy == review?.energyLevel
  }
}

/// Partial overrides applied by `amendDailyReview`. Only non-nil fields replace the existing value.
public struct DailyReviewPatch: Equatable, Sendable {
  public var summary: String?
  public var mood: Int?
  public var energyLevel: Int?
  public var wins: String?
  public var blockers: String?
  public var learnings: String?
  public var linkedTaskIDs: [String]?
  public var linkedListIDs: [String]?

  public init(
    summary: String? = nil,
    mood: Int? = nil,
    energyLevel: Int? = nil,
    wins: String? = nil,
    blockers: String? = nil,
    learnings: String? = nil,
    linkedTaskIDs: [String]? = nil,
    linkedListIDs: [String]? = nil
  ) {
    self.summary = summary
    self.mood = mood
    self.energyLevel = energyLevel
    self.wins = wins
    self.blockers = blockers
    self.learnings = learnings
    self.linkedTaskIDs = linkedTaskIDs
    self.linkedListIDs = linkedListIDs
  }
}

public struct ReviewTaskSummary: Identifiable, Equatable, Sendable {
  public var id: String
  public var title: String
  public var status: String
  public var deferCount: Int
  /// The task's due day as `YYYY-MM-DD`, when it has one.
  public var dueDate: String?
  /// The day the task is planned for as `YYYY-MM-DD`, when it has one.
  public var plannedDate: String?
  public var handoff: LorvexTaskDelegationMarker?
  /// Existing time on a task being reconsidered in Today's planner.
  public var plannedTime: Range<Int>?
  public var estimatedMinutes: Int?
  public var priority: LorvexTask.Priority

  public init(
    id: String, title: String, status: String, deferCount: Int, dueDate: String? = nil,
    plannedDate: String? = nil, estimatedMinutes: Int? = nil, priority: LorvexTask.Priority = .p2
  ) {
    self.id = id
    self.title = title
    self.status = status
    self.deferCount = deferCount
    self.dueDate = dueDate
    self.plannedDate = plannedDate
    self.estimatedMinutes = estimatedMinutes
    self.priority = priority
  }
}

extension ReviewTaskSummary {
  public func canMoveToTomorrow(_ day: String) -> Bool {
    guard handoff != .withAssistant else { return false }
    guard let plannedDate else { return true }
    return plannedDate < day
  }

  /// What a review page says about the task: the day it has already moved to,
  /// when that is `tomorrow` or later, and its deadline as of `today`. A day
  /// that is both is said once, as the deadline.
  public func facts(today: String, tomorrow: String?) -> [LorvexTaskFact] {
    var facts: [LorvexTaskFact] = []
    if let plannedDate, let tomorrow, plannedDate >= tomorrow, plannedDate != dueDate,
      let day = LorvexDateFormatters.ymdUTC.date(from: plannedDate)
    {
      let name = LorvexDayPhrase.phrase(for: day, logicalDay: today, position: .leading)
      facts.append(LorvexTaskFact(.planned, symbol: "calendar", text: name))
    }
    if let due = LorvexTaskFact.due(
      dueDate.flatMap(LorvexDateFormatters.ymdUTC.date), isActive: status != "completed", logicalDay: today)
    {
      facts.append(due)
    }
    return facts
  }

  /// A deadline remains visible while the task's working day changes.
  public func reviewDeadline(relativeTo today: String) -> String? {
    guard let dueDate, let date = PlannedDayBridge.storageDate(forLogicalDay: dueDate) else { return nil }
    let day = LorvexDayPhrase.deadline(date, logicalDay: today)
    return String(
      localized: "a11y.task.due_format", defaultValue: "due \(day)",
      table: "Localizable", bundle: CoreL10n.bundle)
  }
}

/// Objective "evidence" for a single calendar day, backing the Review-surface
/// day panel. Every field is a pure read over the existing tables — no schema
/// extension, no derived state stored anywhere.
///
/// `date` is a canonical `YYYY-MM-DD` interpreted in the user's configured
/// timezone (the same anchored-timezone convention `WeeklyReview` /
/// `WorkflowTimezone` use). The completed/created counts window on the UTC
/// instants bounding that local day; `dueOpenCount` compares the bare `date`
/// string against the `due_date` date column (also `YYYY-MM-DD`).
///
/// Habit metric: `habitsTotal` is the count of active (non-archived) habits
/// that belong to `date` — due that day by their cadence (a daily habit every
/// day, a weekly habit on its pinned weekdays, a monthly habit on its day of
/// the month; a times-per-week habit on no particular day) or checked in that
/// day — and `habitsCompleted` is the count of those whose logged completion
/// `value >= target_count` on `date`. A habit on a day it was not due is in
/// neither count, so a day on which no habit was due does not read as habits
/// missed.
///
/// Event count: calendar events whose `[start_date, end_date]` span covers
/// `date`, counted across BOTH `calendar_events` (Lorvex-owned) and
/// `provider_calendar_events` (the device-local system mirror). An all-day or
/// multi-day event covering the day counts once; recurrence is not expanded
/// (the span of the stored row is what is tested), matching the single-day
/// bound `start_date <= date AND COALESCE(end_date, start_date) >= date`.
public struct DayReviewSummary: Equatable, Sendable {
  public var date: String
  public var completedCount: Int
  public var topCompleted: [ReviewTaskSummary]
  public var createdCount: Int
  public var dueOpenCount: Int
  /// The first still-open tasks due that day, in the canonical task order;
  /// `dueOpenCount` is the total.
  public var dueOpenTasks: [ReviewTaskSummary]
  /// Actionable work planned for or due on the reviewed day. The current
  /// day's review also includes the tasks carried in the Today list.
  public var unfinishedTasks: [ReviewTaskSummary]
  public var habitsCompleted: Int
  public var habitsTotal: Int
  public var eventCount: Int

  public init(
    date: String,
    completedCount: Int,
    topCompleted: [ReviewTaskSummary],
    createdCount: Int,
    dueOpenCount: Int,
    dueOpenTasks: [ReviewTaskSummary] = [],
    unfinishedTasks: [ReviewTaskSummary]? = nil,
    habitsCompleted: Int,
    habitsTotal: Int,
    eventCount: Int
  ) {
    self.date = date
    self.completedCount = completedCount
    self.topCompleted = topCompleted
    self.createdCount = createdCount
    self.dueOpenCount = dueOpenCount
    self.dueOpenTasks = dueOpenTasks
    self.unfinishedTasks = unfinishedTasks ?? dueOpenTasks
    self.habitsCompleted = habitsCompleted
    self.habitsTotal = habitsTotal
    self.eventCount = eventCount
  }
}

extension DayReviewSummary {
  /// How many of the day's finished tasks the capped ``topCompleted`` list
  /// leaves out of ``completedCount``.
  public var hiddenCompletedCount: Int { max(0, completedCount - topCompleted.count) }
}
