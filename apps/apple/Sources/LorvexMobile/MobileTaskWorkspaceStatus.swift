import Foundation
import LorvexCore

public enum MobileTaskWorkspaceStatus: String, CaseIterable, Identifiable, Sendable {
  case open
  case someday
  case completed
  case cancelled

  public var id: String { rawValue }

  var emptyTitle: String {
    switch self {
    case .open:
      String(
        localized: "tasks.empty.open.title", defaultValue: "No Open Tasks", table: "Localizable",
        bundle: MobileL10n.bundle)
    case .someday:
      String(
        localized: "tasks.empty.someday.title", defaultValue: "No Someday Tasks",
        table: "Localizable", bundle: MobileL10n.bundle)
    case .completed:
      String(
        localized: "tasks.empty.completed.title", defaultValue: "No Completed Tasks",
        table: "Localizable", bundle: MobileL10n.bundle)
    case .cancelled:
      String(
        localized: "tasks.empty.cancelled.title", defaultValue: "No Cancelled Tasks",
        table: "Localizable", bundle: MobileL10n.bundle)
    }
  }

  var emptyMessage: String {
    switch self {
    case .open:
      String(
        localized: "tasks.empty.open.message",
        defaultValue: "Capture a task or ask the assistant to plan the next useful work.",
        table: "Localizable", bundle: MobileL10n.bundle)
    case .someday:
      String(
        localized: "tasks.empty.someday.message",
        defaultValue: "Someday tasks are parked commitments that should not distract today.",
        table: "Localizable", bundle: MobileL10n.bundle)
    case .completed:
      String(
        localized: "tasks.empty.completed.message",
        defaultValue: "Completed tasks will appear here after work is closed out.",
        table: "Localizable", bundle: MobileL10n.bundle)
    case .cancelled:
      String(
        localized: "tasks.empty.cancelled.message",
        defaultValue: "Cancelled tasks stay here, so you can look back on past decisions.",
        table: "Localizable", bundle: MobileL10n.bundle)
    }
  }

  /// The core task status this lane filters on. Every mobile lane maps 1:1 to a
  /// `LorvexTask.Status` (the mobile workspace has no date-derived lanes).
  var taskStatus: LorvexTask.Status {
    switch self {
    case .open: .open
    case .someday: .someday
    case .completed: .completed
    case .cancelled: .cancelled
    }
  }

  /// Status string for `list_tasks` / `search_tasks`. The Open lane queries the
  /// `actionable` working set so a started (in_progress) task shows there
  /// instead of vanishing; the other lanes bind their exact status.
  var coreStatus: String {
    switch self {
    case .open:
      return LorvexTask.Status.actionableFilter
    case .someday, .completed, .cancelled:
      return LorvexTask.Status.coreQueryString(for: taskStatus)
    }
  }

  func includes(_ task: LorvexTask) -> Bool {
    switch self {
    case .open:
      return task.status.isActionable
    case .someday, .completed, .cancelled:
      return task.status == taskStatus
    }
  }
}

struct MobileTaskWorkspacePage: Equatable, Sendable {
  var tasks: [LorvexTask]
  var totalMatching: Int
  var nextOffset: Int?
  /// The ids of the page's tasks that wait on an unfinished task, read with
  /// the page (``LorvexTaskServicing/blockedTaskIDs(in:)``): their rows show
  /// Blocked and offer no Start.
  var blockedTaskIDs: Set<LorvexTask.ID> = []

  static let empty = MobileTaskWorkspacePage(tasks: [], totalMatching: 0, nextOffset: nil)

  func appending(_ page: MobileTaskWorkspacePage) -> MobileTaskWorkspacePage {
    MobileTaskWorkspacePage(
      tasks: tasks + page.tasks,
      totalMatching: page.totalMatching,
      nextOffset: page.nextOffset,
      blockedTaskIDs: blockedTaskIDs.union(page.blockedTaskIDs)
    )
  }
}

/// Selection belongs to a search, including pages that have scrolled out
/// of view. Invalidate it in the search field's setter, before the debounce.
struct MobileScopedTaskResults {
  struct Key: Equatable {
    let scope: MobileTasksScope
    let query: String
    let revision: UInt64
    let order: TaskListOrdering.Order
  }

  var text = "" {
    didSet {
      guard oldValue.trimmingCharacters(in: .whitespacesAndNewlines) != query else { return }
      selection.removeAll()
      page = .empty
      loadedKey = nil
      failed = false
    }
  }
  var query: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }
  var selection = Set<LorvexTask.ID>()
  private(set) var page = MobileTaskWorkspacePage.empty
  private(set) var loadedKey: Key?
  private(set) var failed = false

  mutating func replace(with result: MobileTaskWorkspacePage?, for key: Key) {
    guard key.query == query else { return }
    failed = result == nil
    guard let result else { return }
    loadedKey = key
    page = result
  }

  /// How many rows a load for `key` replaces: those on screen when it reloads
  /// the same list after a data change, none when it opens another one.
  func reloadedCount(for key: Key) -> Int {
    guard let loadedKey, loadedKey.scope == key.scope, loadedKey.query == key.query,
      loadedKey.order == key.order
    else { return 0 }
    return page.tasks.count
  }

  func canAppend(offset: Int, for key: Key) -> Bool {
    !failed && loadedKey == key && page.nextOffset == offset
  }

  mutating func append(_ result: MobileTaskWorkspacePage?, offset: Int, for key: Key) {
    guard canAppend(offset: offset, for: key) else { return }
    guard let result else {
      failed = true
      return
    }
    page = page.appending(result)
  }
}
