import Foundation
import LorvexCore

extension MobileStore {
  func browsingOrder(for scope: MobileTasksScope) -> TaskListOrdering.Order {
    scope == .scheduled ? .date : listOrdering[scope.listID]
  }

  func taskWorkspacePage(
    scope: MobileTasksScope,
    query: String,
    limit: Int = 80,
    offset: Int = 0
  ) async -> MobileTaskWorkspacePage {
    await readTaskWorkspacePage(scope: scope, query: query, limit: limit, offset: offset) ?? .empty
  }

  /// The first page of a list, extended to at least `count` tasks when that
  /// many were loaded, so a reload keeps the rows a person has scrolled to, the
  /// task open beside them, and a batch selection among them. Nil when any part
  /// fails to load.
  func readTaskWorkspacePage(
    scope: MobileTasksScope, query: String, covering count: Int
  ) async -> MobileTaskWorkspacePage? {
    let largestRead = 500
    guard
      var page = await readTaskWorkspacePage(
        scope: scope, query: query, limit: min(largestRead, max(80, count)))
    else { return nil }
    while page.tasks.count < count, let offset = page.nextOffset {
      guard
        let next = await readTaskWorkspacePage(
          scope: scope, query: query, limit: min(largestRead, max(80, count - page.tasks.count)),
          offset: offset)
      else { return nil }
      // Tasks can leave the list between two reads.
      if next.tasks.isEmpty { break }
      page = page.appending(next)
    }
    return page
  }

  /// A failed read must not make a populated list look empty.
  func readTaskWorkspacePage(
    scope: MobileTasksScope, query: String, limit: Int = 80, offset: Int = 0
  ) async -> MobileTaskWorkspacePage? {
    guard !Task.isCancelled, !DatabaseSuspension.isSuspended else { return nil }
    do {
      let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
      let status = scope.baseStatus
      let priority = scope == .priority ? 1 : nil
      let requiresDate = scope == .scheduled
      let isFinished = TaskListQueryRequest.finishedStatuses.contains(status.coreStatus)
      let page: MobileTaskWorkspacePage
      if trimmed.isEmpty {
        let result = try await core.listTasks(
          query: TaskListQueryRequest(
            status: status.coreStatus, listID: scope.listID, priority: priority,
            requiresScheduledDate: requiresDate,
            sortBy: isFinished
              ? TaskListQueryRequest.finishedOrder
              : browsingOrder(for: scope).rawValue,
            sortDirection: isFinished ? "desc" : "asc",
            limit: limit, offset: offset))
        page = MobileTaskWorkspacePage(
          tasks: result.tasks, totalMatching: result.totalMatching,
          nextOffset: result.nextOffset, blockedTaskIDs: await blockedTaskIDs(in: result.tasks))
      } else {
        let result = try await core.searchTasks(
          query: trimmed, status: status.coreStatus,
          listID: scope.listID, priority: priority, requiresScheduledDate: requiresDate,
          limit: limit, offset: offset)
        page = MobileTaskWorkspacePage(
          tasks: result.tasks, totalMatching: result.totalMatching,
          nextOffset: result.nextOffset, blockedTaskIDs: await blockedTaskIDs(in: result.tasks))
      }
      cacheTasks(page.tasks)
      return page
    } catch {
      // A view read can be interrupted as its scene becomes inactive.
      guard !Task.isCancelled, !DatabaseSuspension.isSuspended, !(error is CancellationError) else { return nil }
      await presentUserFacingError(error)
      return nil
    }
  }

  /// The ids of `tasks` that wait on an unfinished task
  /// (``LorvexTaskServicing/blockedTaskIDs(in:)``), or none when the read
  /// fails: their rows then offer Start, which the core refuses with its
  /// reason, rather than the list failing over a mark.
  func blockedTaskIDs(in tasks: [LorvexTask]) async -> Set<LorvexTask.ID> {
    (try? await core.blockedTaskIDs(in: tasks)) ?? []
  }

  /// Whether the store holds a task in any status. A failed read answers
  /// true: the Tasks home then keeps its collections rather than invite a
  /// first task into a store that may have many.
  func holdsAnyTask() async -> Bool {
    do {
      let result = try await core.listTasks(
        status: "all", listID: nil, priority: nil, text: nil, limit: 1, offset: 0)
      return !result.tasks.isEmpty
    } catch {
      return true
    }
  }
}
