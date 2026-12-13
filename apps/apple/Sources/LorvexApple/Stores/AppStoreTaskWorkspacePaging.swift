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
    let needsLocalFilter = filter.priority == .p2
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

struct TaskWorkspacePage {
  let tasks: [LorvexTask]
  let nextOffset: Int?
  var blockedTaskIDs: Set<LorvexTask.ID> = []
}
