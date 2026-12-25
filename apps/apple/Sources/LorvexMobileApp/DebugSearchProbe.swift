#if DEBUG && os(iOS) && targetEnvironment(simulator)
  import CoreSpotlight
  import Foundation
  import LorvexCore
  import OSLog

  /// A runner's Spotlight control uses a different index. Query in the app
  /// itself after the real write and compare IDs, without logging any of them.
  struct DebugSearchProbe: TaskSearchIndexing {
    static let enabled =
      CommandLine.arguments.contains("-lorvexFreshStore")
      && CommandLine.arguments.contains("-lorvexTraceSearch")
    static let log = Logger(subsystem: "com.lorvex.search-test", category: "publication")
    private let live = SpotlightTaskSearchIndexer()

    func replaceIndexedTasks(_ tasks: [TaskSearchIndexEntry]) async throws {
      let target = tasks.first { $0.title.hasPrefix("Check project timesheet ref") }
      Self.log.notice("write started, includes capture: \(target != nil)")
      do {
        try await live.replaceIndexedTasks(tasks)
      } catch {
        Self.log.error("write failed")
        throw error
      }
      Self.log.notice("write finished")
      guard let target, let id = LorvexDeepLinkRoute.task(target.id).spotlightIdentifier else { return }
      Task.detached {
        let query = CSSearchQuery(queryString: "title == '*project timesheet*'cd", queryContext: CSSearchQueryContext())
        var current = 0
        var other = 0
        do {
          for try await result in query.results {
            if result.item.uniqueIdentifier == id { current += 1 } else { other += 1 }
          }
          Self.log.notice("read back current: \(current), other: \(other)")
        } catch {
          Self.log.error("read failed")
        }
      }
    }

    func waitUntilErased() async throws { try await live.waitUntilErased() }
  }
#endif
