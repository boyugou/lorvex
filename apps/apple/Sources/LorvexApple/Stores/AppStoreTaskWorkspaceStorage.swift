import LorvexCore
import Observation

/// Section discriminator for the macOS Tasks workspace. Sections mostly map to
/// a task status, but two lanes are not statuses: `deferred` (deferral pushes
/// `planned_date` and leaves the task `open`) is the defer_count-based
/// `get_deferred_tasks` lane, and `scheduled` is the defer-until lane of open
/// tasks currently hidden by a future `available_from` (fed by
/// `getHiddenScheduledTasks`). Keeping this enum distinct from
/// `LorvexTask.Status` lets the workspace carry both derived lanes without
/// re-introducing statuses for them.
enum TaskWorkspaceSection: Sendable, Equatable, CaseIterable {
  case open
  case deferred
  case scheduled
  case completed
  case cancelled
  case someday

  /// The `LorvexTask.Status` whose tasks fill this section, or `nil` for the
  /// date-derived `deferred` / `scheduled` lanes (fed by `get_deferred_tasks` /
  /// `getHiddenScheduledTasks`, not a status query).
  var taskStatus: LorvexTask.Status? {
    switch self {
    case .open: .open
    case .deferred: nil
    case .scheduled: nil
    case .completed: .completed
    case .cancelled: .cancelled
    case .someday: .someday
    }
  }

  /// Status string for `list_tasks` / `search_tasks`. The Open lane queries the
  /// `actionable` working set so a started (in_progress) task shows there
  /// instead of vanishing. The deferred / scheduled lanes read across open
  /// tasks, then narrow via their dedicated reads.
  var coreStatusRawValue: String {
    switch self {
    case .open:
      return LorvexTask.Status.actionableFilter
    case .deferred, .scheduled, .completed, .cancelled, .someday:
      return LorvexTask.Status.coreQueryString(for: taskStatus)
    }
  }
}

@MainActor
@Observable
final class AppStoreTaskWorkspaceStorage {
  var openTasks: [LorvexTask] = []
  var deferredTasks: [LorvexTask] = []
  var scheduledTasks: [LorvexTask] = []
  var completedTasks: [LorvexTask] = []
  var cancelledTasks: [LorvexTask] = []
  var somedayTasks: [LorvexTask] = []
  /// The ids of the loaded rows that wait on an unfinished task, read with
  /// their pages: replaced by a full load, extended by each appended page.
  var blockedTaskIDs = Set<LorvexTask.ID>()
  var visibleOrderedTaskIDs: [LorvexTask.ID]?
  var selectedTaskIDs = Set<LorvexTask.ID>()
  var parkedPriorityFilter: LorvexTask.Priority?
  var isAuditing = false
  var priorityFilter: LorvexTask.Priority?
  var listScopeID: LorvexList.ID?
  var hasLoaded = false
  /// The search text of the load whose rows the sections hold, so a reload
  /// can tell a refresh of the same results from a new search.
  var loadedQuery: String?
  /// Why the current scope's first load failed, in user-facing words, while no
  /// load has landed for it. The workspace shows it with a retry in place of
  /// its rows; a later load that succeeds, or a change of scope, clears it.
  var loadFailureMessage: String?
  var openNextOffset: Int?
  var deferredNextOffset: Int?
  var scheduledNextOffset: Int?
  var completedNextOffset: Int?
  var cancelledNextOffset: Int?
  var somedayNextOffset: Int?
  /// The depth requested in each lane, beyond its first page. A refresh
  /// reads this many pages again for the same filter, using fresh cursors.
  @ObservationIgnored var extraPages: [TaskWorkspaceSection: Int] = [:]
  var loadingMoreStatus: TaskWorkspaceSection?
  var isLoading = false
  /// Monotonic stamp bumped whenever a full load replaces the bucket arrays. An
  /// in-flight page append captures it and discards itself if a reload happened
  /// meanwhile, so a pre-mutation page can't be appended onto post-mutation
  /// arrays (which would duplicate rows and SwiftUI identities).
  var loadGeneration = 0
  /// Monotonic stamp bumped at the START of every full load. Each load captures
  /// it and, before replacing the buckets, discards itself if a newer load has
  /// since begun, or a list switch has since installed rows it read itself
  /// (`openTaskListScopeAfterReading`) — so a slower earlier read (e.g. a background republish /
  /// CloudSync-triggered reload landing late under heavy load) cannot overwrite
  /// a newer load's snapshot with pre-mutation rows. The later-started load
  /// always observes equal-or-fresher committed state, so last-started-wins can
  /// never drop a real update.
  var loadRequestGeneration = 0
  /// The in-flight full reload, if any. `loadTaskWorkspace` single-flights through
  /// this: a reload requested while one runs coalesces into a trailing re-run (see
  /// `reloadPending`) rather than racing it. Two genuinely concurrent reloads —
  /// a mutation's awaited reload against a background republish/CloudSync reload —
  /// otherwise let a later-*started* load whose reads predate the write win the
  /// last-started-wins guard and revert the buckets to a pre-mutation snapshot.
  var reloadTask: Task<Void, any Error>?
  /// Set when a reload is requested while `reloadTask` is in flight; the running
  /// task drains it with one more read+apply, so the latest requester observes the
  /// freshest committed state instead of an already-superseded snapshot.
  var reloadPending = false
  /// Counts every change of workspace and every change of the workspace's list
  /// scope. A list switch that reads before it switches
  /// (`openTaskListScopeAfterReading`) captures it and switches only if
  /// nothing navigated while it read.
  @ObservationIgnored var navigationCount = 0
  /// Counts navigation requests waiting on a list read or an inspector
  /// transition. Only the newest pending request may switch the page.
  @ObservationIgnored var listSwitchRequest = 0
  /// Returns after the given time, or as soon as its task is cancelled. A list
  /// switch waits this long for its read before switching without it.
  @ObservationIgnored var listSwitchWait: @MainActor (Duration) async -> Void = { try? await Task.sleep(for: $0) }
}

extension AppStoreTaskWorkspaceStorage {
  /// Check only the lane being extended. A task can legitimately occur
  /// in two distinct lanes, such as deferred and scheduled.
  func overlaps(_ page: TaskWorkspacePage, in section: TaskWorkspaceSection) -> Bool {
    let existing: [LorvexTask] =
      switch section {
      case .open: openTasks
      case .deferred: deferredTasks
      case .scheduled: scheduledTasks
      case .completed: completedTasks
      case .cancelled: cancelledTasks
      case .someday: somedayTasks
      }
    let incoming = Set(page.tasks.map(\.id))
    return existing.contains { incoming.contains($0.id) }
  }

  /// The sections in ``TaskWorkspaceSection`` order.
  var sections: [[LorvexTask]] {
    [openTasks, deferredTasks, scheduledTasks, completedTasks, cancelledTasks, somedayTasks]
  }

  /// Whether replacing the sections with `newSections`, in ``sections`` order
  /// and loaded for `query`, animates. Only a refresh of the loaded search
  /// animates, such as the reload after a task is completed, deferred, or
  /// edited, and only while it adds or removes few rows
  /// (``TaskRowChangeAnimation``). A first load, a new search, and a change
  /// over many rows replace the rows at once, the way search results replace
  /// each other in Mail and Finder.
  func animatesReplacingSections(with newSections: [[LorvexTask]], query: String) -> Bool {
    guard hasLoaded, query == loadedQuery else { return false }
    return TaskRowChangeAnimation.animates(from: sections, to: newSections)
  }
}
