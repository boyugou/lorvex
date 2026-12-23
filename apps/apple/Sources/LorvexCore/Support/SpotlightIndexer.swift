#if canImport(CoreSpotlight)
  @preconcurrency import CoreSpotlight
  import Foundation

  /// The calls the indexer makes on the system's index, so tests can stand in for it.
  struct SpotlightIndexBackend: Sendable {
    let addItems: @Sendable ([SpotlightDocument]) async throws -> Void
    let deleteIdentifiers: @Sendable ([String]) async throws -> Void
    let deleteDomain: @Sendable (SpotlightDomain) async throws -> Void
    /// The summary the index keeps for a domain (``SpotlightIndexer/summary(of:)``). It lives in the
    /// index, so an index the system lost, or one that a restored device never had, has none.
    let loadSummary: @Sendable (SpotlightDomain) async -> String?
    let saveSummary: @Sendable (SpotlightDomain, String) async throws -> Void

    /// `.completeUntilFirstUserAuthentication` keeps the items unreadable until the device is first
    /// unlocked after it starts. `CSSearchableIndex.default()` gives no such protection.
    private static func index(_ name: String) -> CSSearchableIndex {
      CSSearchableIndex(name: name, protectionClass: .completeUntilFirstUserAuthentication)
    }

    private static func call(_ body: (@escaping @Sendable ((any Error)?) -> Void) -> Void) async throws {
      try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
        body { error in
          if let error { continuation.resume(throwing: error) } else { continuation.resume() }
        }
      }
    }

    static let live = SpotlightIndexBackend(
      addItems: { documents in
        try await call { done in
          index("lorvex-content").indexSearchableItems(documents.map(\.searchableItem), completionHandler: done)
        }
      },
      deleteIdentifiers: { identifiers in
        try await call { done in
          index("lorvex-content").deleteSearchableItems(withIdentifiers: identifiers, completionHandler: done)
        }
      },
      deleteDomain: { domain in
        try await call { done in
          index("lorvex-content").deleteSearchableItems(
            withDomainIdentifiers: [domain.rawValue], completionHandler: done)
        }
      },
      // The system keeps one state for each index name, so every domain has a name of its own.
      loadSummary: { domain in
        await withCheckedContinuation { continuation in
          index(domain.rawValue).fetchLastClientState { state, _ in
            continuation.resume(returning: state.flatMap { String(data: $0, encoding: .utf8) })
          }
        }
      },
      saveSummary: { domain, summary in
        try await call { done in
          let index = index(domain.rawValue)
          index.beginBatch()
          index.endBatch(withClientState: Data(summary.utf8), completionHandler: done)
        }
      })
  }

  /// The app's part of the system's search index.
  ///
  /// ``replace(_:with:)`` adds the new items first and then deletes only those that are gone. Items
  /// are keyed by a stable identifier, so a failure on the way leaves the earlier items findable
  /// instead of an empty domain. The identifiers are kept in `UserDefaults`, so an item removed
  /// while the app was closed is still deleted on the next run.
  actor SpotlightIndexer {
    private let backend: SpotlightIndexBackend
    private nonisolated(unsafe) let defaults: UserDefaults
    /// The fingerprint of every item of a domain as the index holds it, once this run knows. A
    /// replace adds only the items whose fingerprint changed.
    private var indexed: [SpotlightDomain: [String: UInt64]] = [:]
    /// The last replace of each domain. Two of one domain at once would leave the index with one's
    /// items and the other's record of them.
    private var lastReplace: [SpotlightDomain: Task<Void, Never>] = [:]

    init(backend: SpotlightIndexBackend = .live, defaults: UserDefaults = .standard) {
      self.backend = backend
      self.defaults = defaults
    }

    func replace(_ domain: SpotlightDomain, with documents: [SpotlightDocument]) async throws {
      let earlier = lastReplace[domain]
      let work = Task {
        await earlier?.value
        try await write(domain, documents)
      }
      lastReplace[domain] = Task { _ = await work.result }
      try await work.value
    }

    private func write(_ domain: SpotlightDomain, _ documents: [SpotlightDocument]) async throws {
      let next = Dictionary(documents.map { ($0.identifier, $0.fingerprint) }, uniquingKeysWith: { _, last in last })
      let known = indexed[domain]
      if known == next { return }

      // An empty domain is deleted by name, not by its kept identifiers: a reset clears the defaults
      // that hold them while the index still has the old items.
      if next.isEmpty {
        try await backend.deleteDomain(domain)
        keepIdentifiers([], of: domain)
        try await backend.saveSummary(domain, Self.summary(of: next))
        indexed[domain] = next
        return
      }

      let summary = Self.summary(of: next)
      if known == nil, await backend.loadSummary(domain) == summary {
        indexed[domain] = next
        return
      }

      let changed = documents.filter { known?[$0.identifier] != next[$0.identifier] }
      if !changed.isEmpty { try await backend.addItems(changed) }
      let previous = known.map { Set($0.keys) } ?? keptIdentifiers(of: domain)
      let gone = previous.subtracting(next.keys)
      if !gone.isEmpty { try await backend.deleteIdentifiers(gone.sorted()) }
      if previous != Set(next.keys) { keepIdentifiers(Set(next.keys), of: domain) }
      try await backend.saveSummary(domain, summary)
      indexed[domain] = next
    }

    /// What a domain holds, in a few bytes: equal for equal items in any order. The leading number
    /// is the layout of an item. Raise it when ``SpotlightDocument/searchableItem`` writes something
    /// else for the same document, so that the next run writes every item again.
    static func summary(of fingerprints: [String: UInt64]) -> String {
      "1:\(fingerprints.count):\(fingerprints.values.reduce(0, &+))"
    }

    private func key(_ domain: SpotlightDomain) -> String { "spotlight.indexedIdentifiers.\(domain.rawValue)" }

    private func keptIdentifiers(of domain: SpotlightDomain) -> Set<String> {
      Set(defaults.stringArray(forKey: key(domain)) ?? [])
    }

    private func keepIdentifiers(_ identifiers: Set<String>, of domain: SpotlightDomain) {
      if identifiers.isEmpty {
        defaults.removeObject(forKey: key(domain))
      } else {
        defaults.set(identifiers.sorted(), forKey: key(domain))
      }
    }
  }

  public struct SpotlightTaskSearchIndexer: TaskSearchIndexing {
    private let indexer = SpotlightIndexer()

    public init() {}

    public func replaceIndexedTasks(_ tasks: [TaskSearchIndexEntry]) async throws {
      try await indexer.replace(.tasks, with: tasks.map(SpotlightDocument.init(task:)))
    }
  }

  public struct SpotlightContentSearchIndexer: ContentSearchIndexing {
    private let indexer = SpotlightIndexer()

    public init() {}

    public func replaceIndexedLists(_ lists: [LorvexList]) async throws {
      try await indexer.replace(.lists, with: lists.map(SpotlightDocument.init(list:)))
    }

    public func replaceIndexedHabits(_ habits: [LorvexHabit]) async throws {
      try await indexer.replace(.habits, with: habits.map(SpotlightDocument.init(habit:)))
    }

    public func replaceIndexedDailyReview(_ review: DailyReviewEntry?) async throws {
      try await indexer.replace(.reviews, with: review.map { [SpotlightDocument(review: $0)] } ?? [])
    }

    public func replaceIndexedCalendarEvents(_ events: [CalendarSearchIndexEntry]) async throws {
      try await indexer.replace(.calendarEvents, with: events.map(SpotlightDocument.init(event:)))
    }
  }
#endif
