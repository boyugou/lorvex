#if canImport(CoreSpotlight)
  @preconcurrency import CoreSpotlight
  import Foundation

  /// What one replace of a domain asks of the system's index.
  struct SpotlightIndexChange: Sendable {
    /// Whether everything the index holds for the domain goes first.
    var clearsDomain = false
    var gone: [String] = []
    var items: [SpotlightDocument] = []
    /// What the domain holds afterwards (``SpotlightIndexer/summary(of:)``).
    let summary: String
  }

  /// The calls the indexer makes on the system's index, so tests can stand in for it.
  struct SpotlightIndexBackend: Sendable {
    /// The summary the index keeps for a domain. It lives in the index, so an index the system lost,
    /// or one that a restored device never had, has none.
    let loadSummary: @Sendable (SpotlightDomain) async -> String?
    /// Hands over the whole change at once and returns when the system has taken it in. The domain
    /// has no summary until then, so a write that breaks off is not taken for a whole one.
    let write: @Sendable (SpotlightDomain, SpotlightIndexChange) async throws -> Void

    /// The system keeps one state for each index name, so every domain has a name of its own. The
    /// items belong to the app under any name.
    ///
    /// `.completeUntilFirstUserAuthentication` keeps the items unreadable until the device is first
    /// unlocked after it starts. `CSSearchableIndex.default()` gives no such protection.
    private static func index(_ domain: SpotlightDomain) -> CSSearchableIndex {
      CSSearchableIndex(name: domain.rawValue, protectionClass: .completeUntilFirstUserAuthentication)
    }

    static let live = SpotlightIndexBackend(
      loadSummary: { domain in
        await withCheckedContinuation { continuation in
          index(domain).fetchLastClientState { state, _ in
            continuation.resume(returning: state.flatMap { String(data: $0, encoding: .utf8) })
          }
        }
      },
      write: { domain, change in
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
          let index = index(domain)
          index.beginBatch()
          index.endBatch(withClientState: Data())
          index.beginBatch()
          if change.clearsDomain { index.deleteSearchableItems(withDomainIdentifiers: [domain.rawValue]) }
          if !change.gone.isEmpty { index.deleteSearchableItems(withIdentifiers: change.gone) }
          if !change.items.isEmpty { index.indexSearchableItems(change.items.map(\.searchableItem)) }
          index.endBatch(withClientState: Data(change.summary.utf8)) { error in
            if let error { continuation.resume(throwing: error) } else { continuation.resume() }
          }
        }
        // The Mac app kept the identifiers of its items here up to version 1.0.8.
        UserDefaults.standard.removeObject(forKey: "spotlight.indexedIdentifiers.\(domain.rawValue)")
      })
  }

  /// The app's part of the system's search index.
  ///
  /// The index is the only record of what it holds. It answers with a summary and not with the items,
  /// so the first replace of a run either finds what it would write or writes the whole domain anew.
  /// Items of an earlier layout, of a store that was erased or of a write that broke off go with it.
  /// Every later replace of the run writes what changed.
  ///
  /// iPhone and iPad write as the app is left, and have about half a minute for it. A busy system took
  /// that long to answer a single question. So the question for the summary has a limit, and what is
  /// to be written is handed over in one go, with no answer to wait for in between.
  actor SpotlightIndexer {
    private let backend: SpotlightIndexBackend
    private let answerLimit: Duration
    /// The fingerprint of every item of a domain as the index holds it, once this run knows.
    private var indexed: [SpotlightDomain: [String: UInt64]] = [:]
    /// The domains whose last write did not come to its end.
    private var failed: Set<SpotlightDomain> = []
    /// The last replace of each domain. Two of one domain at once would leave the index with one's
    /// items and the other's record of them.
    private var lastReplace: [SpotlightDomain: Task<Void, Never>] = [:]

    init(backend: SpotlightIndexBackend = .live, answerLimit: Duration = .seconds(1)) {
      self.backend = backend
      self.answerLimit = answerLimit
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
      let summary = Self.summary(of: next)
      let known = indexed[domain]
      if known == next { return }
      // After a write that failed in this run nobody knows what the index holds.
      if known == nil, !failed.contains(domain), await storedSummary(domain) == summary {
        indexed[domain] = next
        return
      }

      var change = SpotlightIndexChange(summary: summary)
      if let known {
        change.items = documents.filter { known[$0.identifier] != next[$0.identifier] }
        change.gone = Set(known.keys).subtracting(next.keys).sorted()
      } else {
        change.clearsDomain = true
        change.items = documents
      }
      indexed[domain] = nil
      failed.insert(domain)
      try await backend.write(domain, change)
      failed.remove(domain)
      indexed[domain] = next
    }

    /// The summary the index keeps, or nil when it does not answer in time.
    private func storedSummary(_ domain: SpotlightDomain) async -> String? {
      let (answers, answer) = AsyncStream.makeStream(of: String?.self)
      let question = Task { [backend] in answer.yield(await backend.loadSummary(domain)) }
      let limit = Task { [answerLimit] in
        try? await Task.sleep(for: answerLimit)
        answer.yield(nil)
      }
      defer {
        question.cancel()
        limit.cancel()
      }
      return await answers.first { _ in true } ?? nil
    }

    /// What a domain holds, in a few bytes: equal for equal items in any order. The leading number
    /// is the layout of an item. Raise it when ``SpotlightDocument/searchableItem`` writes something
    /// else for the same document, so that the next run writes every item again.
    static func summary(of fingerprints: [String: UInt64]) -> String {
      "1:\(fingerprints.count):\(fingerprints.values.reduce(0, &+))"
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
