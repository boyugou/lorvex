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
    @MainActor private static var lastPublishedID: String?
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
      let first = await MainActor.run {
        guard Self.lastPublishedID != id else { return false }
        Self.lastPublishedID = id
        return true
      }
      guard first else { return }
      Self.signal("search")
      Self.check(id, phase: "publication")
    }

    private static func signal(_ phase: String) {
      guard let token = ProcessInfo.processInfo.environment["LORVEX_QA_SEARCH_RUN_ID"],
        let runID = UUID(uuidString: token)
      else { return }
      let name = CFNotificationName("com.lorvex.apple.qa.\(phase).\(runID.uuidString)" as CFString)
      CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(), name, nil, nil, true)
    }

    /// iOS can suspend the first query immediately after the write. On a
    /// return to the same process, distinguish its answer from a new read.
    @MainActor static func didBecomeActive() {
      guard let lastPublishedID else {
        log.notice("active without a confirmed capture")
        return
      }
      check(lastPublishedID, phase: "foreground")
    }

    private static func check(_ id: String, phase: String) {
      Task.detached {
        log.notice("\(phase, privacy: .public) query started")
        let limit = ContinuousClock.now + .seconds(240)
        do {
          repeat {
            let query = CSSearchQuery(
              queryString: "title == '*project timesheet*'cd", queryContext: CSSearchQueryContext())
            var current = 0
            var other = 0
            for try await result in query.results {
              if result.item.uniqueIdentifier == id { current += 1 } else { other += 1 }
            }
            log.notice("\(phase, privacy: .public) read back current: \(current), other: \(other)")
            guard phase == "publication" else { return }
            if current > 0 {
              signal("searchable")
              return
            }
            try await Task.sleep(for: .seconds(2))
          } while ContinuousClock.now < limit
        } catch {
          log.error("\(phase, privacy: .public) read failed")
        }
      }
    }

    func waitUntilErased() async throws { try await live.waitUntilErased() }
  }
#endif
