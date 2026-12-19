import Foundation
import LorvexCore

struct TaskWorkspaceFilter: Equatable, Sendable {
  let text: String
  let listID: LorvexList.ID?
  let priority: LorvexTask.Priority?
  var order: TaskListOrdering.Order = .priority

  // The Mac model also displays a legacy NULL priority as P2. An SQL
  // equality on tier 2 would omit those rows, so match P2 after decoding.
  var corePriority: Int? { priority == .p2 ? nil : priority?.tier }
}

extension AppStore {
  static let taskWorkspacePageLimit = 500

  func taskWorkspacePage(
    status: TaskWorkspaceSection, filter: TaskWorkspaceFilter, offset: Int = 0,
    limit: Int = taskWorkspacePageLimit
  ) async throws -> TaskWorkspacePage {
    let needsLocalFilter =
      filter.priority == .p2
      || (status == .scheduled && (filter.listID != nil || filter.priority != nil || !filter.text.isEmpty))
      || (status == .deferred && filter.priority != nil && filter.text.isEmpty)
    var cursor: Int? = offset
    var matches: [LorvexTask] = []
    scan: while let start = cursor {
      try Task.checkCancellation()
      let page = try await readWorkspacePage(status: status, filter: filter, offset: start, limit: limit)
      cursor = page.nextOffset
      if !needsLocalFilter {
        matches = page.tasks
        break
      }
      for (index, task) in page.tasks.enumerated() {
        if let priority = filter.priority, task.priority != priority { continue }
        if status == .scheduled {
          if let listID = filter.listID, task.listID != listID { continue }
          if !filter.text.isEmpty, !task.matchesSearch(filter.text) { continue }
        }
        if matches.count == limit {
          // A visible next page starts at this matching source row. Scanning
          // past trailing nonmatches also keeps an empty "Load More" away.
          cursor = start + index
          break scan
        }
        matches.append(task)
      }
    }
    return TaskWorkspacePage(tasks: matches, nextOffset: cursor, blockedTaskIDs: await blockedTaskIDs(in: matches))
  }

  /// Re-read expanded sections from the beginning. Each call is still
  /// bounded by the core's 500-row limit. A priority or scheduled filter
  /// can skip source rows, so follow the returned cursor, never a row count.
  private func reloadedSection(
    _ section: TaskWorkspaceSection, filter: TaskWorkspaceFilter, extraPages: Int
  ) async throws -> TaskWorkspacePage {
    let first = try await taskWorkspacePage(status: section, filter: filter)
    guard extraPages > 0, first.nextOffset != nil else { return first }
    var tasks = first.tasks
    var blocked = first.blockedTaskIDs
    var cursor = first.nextOffset
    var seen = Set(tasks.map(\.id))
    for _ in 0..<extraPages {
      guard let offset = cursor else { break }
      let page = try await taskWorkspacePage(status: section, filter: filter, offset: offset)
      // A write between reads can move the same id across a page boundary.
      tasks.append(contentsOf: page.tasks.filter { seen.insert($0.id).inserted })
      blocked.formUnion(page.blockedTaskIDs)
      cursor = page.nextOffset
    }
    return TaskWorkspacePage(tasks: tasks, nextOffset: cursor, blockedTaskIDs: blocked)
  }

  /// Read the six sections concurrently. A new filter starts at page one.
  func taskWorkspacePages(
    filter: TaskWorkspaceFilter, extraPages: [TaskWorkspaceSection: Int] = [:]
  ) async throws -> TaskWorkspacePages {
    async let open = reloadedSection(.open, filter: filter, extraPages: extraPages[.open, default: 0])
    async let deferred = reloadedSection(.deferred, filter: filter, extraPages: extraPages[.deferred, default: 0])
    async let scheduled = reloadedSection(.scheduled, filter: filter, extraPages: extraPages[.scheduled, default: 0])
    async let completed = reloadedSection(.completed, filter: filter, extraPages: extraPages[.completed, default: 0])
    async let cancelled = reloadedSection(.cancelled, filter: filter, extraPages: extraPages[.cancelled, default: 0])
    async let someday = reloadedSection(.someday, filter: filter, extraPages: extraPages[.someday, default: 0])
    return try await TaskWorkspacePages(
      open: open, deferred: deferred, scheduled: scheduled,
      completed: completed, cancelled: cancelled, someday: someday)
  }

  private func readWorkspacePage(
    status: TaskWorkspaceSection, filter: TaskWorkspaceFilter, offset: Int, limit: Int
  ) async throws -> TaskWorkspacePage {
    let result: TaskPageResult
    if status == .scheduled {
      result = try await core.getHiddenScheduledTasks(limit: limit, offset: offset)
    } else if status == .deferred, filter.text.isEmpty {
      result = try await core.getDeferredTasks(listID: filter.listID, limit: limit, offset: offset)
    } else if !filter.text.isEmpty, status == .deferred || (status == .open && filter.listID == nil) {
      let search = try await core.searchActionableTasks(
        query: filter.text, listID: filter.listID, priority: filter.corePriority,
        deferred: status == .deferred, limit: limit, offset: offset)
      return TaskWorkspacePage(tasks: search.tasks, nextOffset: search.nextOffset)
    } else if status == .open {
      var query = TaskListQueryRequest(
        status: status.coreStatusRawValue, listID: filter.listID, priority: filter.corePriority,
        text: filter.text, availability: "visible", limit: limit, offset: offset)
      query.sortBy = filter.order.rawValue
      query.excludesDeferred = true
      result = try await core.listTasks(query: query)
    } else if !filter.text.isEmpty, filter.listID == nil {
      let search = try await core.searchTasks(
        query: filter.text, status: status.coreStatusRawValue, listID: filter.listID,
        priority: filter.corePriority, requiresScheduledDate: false, limit: limit, offset: offset)
      return TaskWorkspacePage(tasks: search.tasks, nextOffset: search.nextOffset)
    } else {
      result = try await core.listTasks(
        status: status.coreStatusRawValue, listID: filter.listID, priority: filter.corePriority,
        text: filter.text.isEmpty ? nil : filter.text, limit: limit, offset: offset)
    }
    return TaskWorkspacePage(tasks: result.tasks, nextOffset: result.nextOffset)
  }
}

struct TaskWorkspacePage: Sendable {
  let tasks: [LorvexTask]
  let nextOffset: Int?
  var blockedTaskIDs: Set<LorvexTask.ID> = []
}

/// The visible pages of the Tasks workspace's six sections, read for one filter.
struct TaskWorkspacePages: Sendable {
  let open: TaskWorkspacePage
  let deferred: TaskWorkspacePage
  let scheduled: TaskWorkspacePage
  let completed: TaskWorkspacePage
  let cancelled: TaskWorkspacePage
  let someday: TaskWorkspacePage

  /// The sections' tasks in ``TaskWorkspaceSection`` order.
  var sections: [[LorvexTask]] {
    [open.tasks, deferred.tasks, scheduled.tasks, completed.tasks, cancelled.tasks, someday.tasks]
  }

  var blockedTaskIDs: Set<LorvexTask.ID> {
    open.blockedTaskIDs.union(deferred.blockedTaskIDs).union(scheduled.blockedTaskIDs)
      .union(completed.blockedTaskIDs).union(cancelled.blockedTaskIDs).union(someday.blockedTaskIDs)
  }
}
