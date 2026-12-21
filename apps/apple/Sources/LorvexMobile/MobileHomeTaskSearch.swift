import Foundation
import LorvexCore

/// The Tasks landing page searches every status. Inside a collection the
/// existing workspace query still enforces that collection's scope.
struct MobileHomeTaskSearch {
  struct Key: Equatable {
    let query: String
    let revision: UInt64
  }

  struct Request: Equatable {
    let key: Key
    let offset: Int
    /// How many rows a reload replaces, so a data change keeps the rows a
    /// person has loaded; zero for a new search.
    var covering = 0
  }

  /// What `page` was read for.
  private var key: Key?
  private var page: MobileTaskWorkspacePage?
  private var wantsMore = false
  private var failedKey: Key?

  /// Keep exact names first, then partial names, then description hits.
  /// Preserve manual order among peers. Don't surface matches on hidden
  /// fields like the raw SF Symbol name, color code or assistant notes.
  static func matchingLists(_ lists: [LorvexList], query: String) -> [LorvexList] {
    var exact: [LorvexList] = []
    var names: [LorvexList] = []
    var details: [LorvexList] = []
    for list in lists where !list.isArchived {
      if list.displayName.compare(
        query, options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive],
        locale: .current) == .orderedSame
      {
        exact.append(list)
      } else if LorvexCatalogSearch.matches(query, fields: list.matchNames) {
        names.append(list)
      } else if LorvexCatalogSearch.matches(query, fields: list.matchNames + [list.description]) {
        details.append(list)
      }
    }
    return exact + names + details
  }

  /// The rows of `current`'s search. After a data change they stay until the
  /// reload that replaces them arrives.
  func results(for current: Key) -> MobileTaskWorkspacePage? {
    key?.query == current.query ? page : nil
  }

  func failed(for current: Key) -> Bool { failedKey == current }

  /// A new query or a sync revision always starts at zero. An interrupted
  /// request stays pending while a pushed destination covers the search.
  func request(for current: Key) -> Request? {
    guard !current.query.isEmpty, !failed(for: current) else { return nil }
    guard key == current, let page else {
      return Request(key: current, offset: 0, covering: results(for: current)?.tasks.count ?? 0)
    }
    guard wantsMore, let offset = page.nextOffset else { return nil }
    return Request(key: current, offset: offset)
  }

  mutating func loadMore() { wantsMore = true }
  mutating func retry() { failedKey = nil }

  mutating func receive(_ result: MobileTaskWorkspacePage?, for request: Request, current: Key) {
    guard request == self.request(for: current) else { return }
    guard let result else {
      failedKey = request.key
      return
    }
    page = request.offset == 0 ? result : page?.appending(result) ?? result
    key = request.key
    failedKey = nil
    wantsMore = false
  }
}

extension MobileStore {
  /// One page of the search, extended to at least `count` tasks when a reload
  /// replaces that many.
  func homeTaskSearchPage(
    query: String, offset: Int, covering count: Int = 0, limit: Int = 80
  ) async -> MobileTaskWorkspacePage? {
    do {
      let largestRead = 500
      var result = try await core.searchTasks(
        query: query, status: "all", limit: min(largestRead, max(limit, count)), offset: offset)
      while result.tasks.count < count, let next = result.nextOffset {
        let more = try await core.searchTasks(
          query: query, status: "all", limit: min(largestRead, max(limit, count - result.tasks.count)), offset: next)
        // Tasks can leave the results between two reads.
        if more.tasks.isEmpty { break }
        let known = Set(result.tasks.map(\.id))
        result.tasks += more.tasks.filter { !known.contains($0.id) }
        result.totalMatching = more.totalMatching
        result.nextOffset = more.nextOffset
      }
      guard !Task.isCancelled else { return nil }
      let blocked = await blockedTaskIDs(in: result.tasks)
      guard !Task.isCancelled else { return nil }
      cacheTasks(result.tasks)
      return MobileTaskWorkspacePage(
        tasks: result.tasks, totalMatching: result.totalMatching,
        nextOffset: result.nextOffset, blockedTaskIDs: blocked)
    } catch {
      if !Task.isCancelled { await presentUserFacingError(error) }
      return nil
    }
  }
}
