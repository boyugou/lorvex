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
  }

  private var key: Key?
  private var page: MobileTaskWorkspacePage?
  private var wantsMore = false
  private var needsRetry = false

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

  func results(for current: Key) -> MobileTaskWorkspacePage? {
    key == current ? page : nil
  }

  func failed(for current: Key) -> Bool { key == current && needsRetry }

  /// A new query or a sync revision always starts at zero. An interrupted
  /// request stays pending while a pushed destination covers the search.
  func request(for current: Key) -> Request? {
    guard !current.query.isEmpty, !failed(for: current) else { return nil }
    guard let page = results(for: current) else { return Request(key: current, offset: 0) }
    guard wantsMore, let offset = page.nextOffset else { return nil }
    return Request(key: current, offset: offset)
  }

  mutating func loadMore() { wantsMore = true }
  mutating func retry() { needsRetry = false }

  mutating func receive(_ result: MobileTaskWorkspacePage?, for request: Request, current: Key) {
    guard request == self.request(for: current) else { return }
    if request.key != key { page = nil }
    key = request.key
    needsRetry = result == nil
    guard let result else { return }
    page = page?.appending(result) ?? result
    wantsMore = false
  }
}

extension MobileStore {
  func homeTaskSearchPage(query: String, offset: Int, limit: Int = 80) async -> MobileTaskWorkspacePage? {
    do {
      let result = try await core.searchTasks(query: query, status: "all", limit: limit, offset: offset)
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
