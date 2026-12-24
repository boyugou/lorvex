#if canImport(CoreSpotlight)
  @preconcurrency import CoreSpotlight
  import Foundation

  /// What the index says a domain holds, in a few bytes it keeps with the items.
  struct SpotlightSummary: Equatable, Sendable {
    /// Equal for equal items in any order.
    let contents: String
    /// The group the items are in.
    let group: Int

    /// The leading number is the layout of an item. Raise it when
    /// ``SpotlightDocument/searchableItem(inGroup:)`` writes something else for the same document, so
    /// that the next run writes every item again.
    init(of fingerprints: [String: UInt64], group: Int) {
      contents = "2:\(fingerprints.count):\(fingerprints.values.reduce(0, &+))"
      self.group = group
    }

    init?(stored: String) {
      guard stored.hasPrefix("2:"), let colon = stored.lastIndex(of: ":"),
        let group = Int(stored[stored.index(after: colon)...]), (0..<SpotlightDomain.groupCount).contains(group)
      else { return nil }
      contents = String(stored[..<colon])
      self.group = group
    }

    var stored: String { "\(contents):\(group)" }
  }

  /// What one batch asks of the system's index.
  struct SpotlightIndexBatch: Sendable {
    let group: Int
    var items: [SpotlightDocument] = []
    var gone: [String] = []
    /// What the domain holds afterwards, or nil when more has to follow before that is known.
    var summary: SpotlightSummary?
  }

  /// The calls the indexer makes on the system's index, so tests can stand in for it.
  struct SpotlightIndexBackend: Sendable {
    /// The summary the index keeps for a domain. It lives in the index, so an index the system lost,
    /// or one that a restored device never had, has none.
    let loadSummary: @Sendable (SpotlightDomain) async -> String?
    /// Hands over a batch at once and returns when the system has taken it in. The domain has no
    /// summary until then, so a write that breaks off is not taken for a whole one.
    let write: @Sendable (SpotlightDomain, SpotlightIndexBatch) async throws -> Void
    /// Deletes every item of the domain outside the group. The system does this at a time of its own
    /// choosing, also after a batch that was handed over later.
    let deleteOtherGroups: @Sendable (SpotlightDomain, Int) async throws -> Void
    /// The group last written to, as this device remembers it.
    let lastGroup: @Sendable (SpotlightDomain) -> Int?
    let rememberGroup: @Sendable (SpotlightDomain, Int) -> Void

    /// The system keeps one state for each index name, so every domain has a name of its own. The
    /// items belong to the app under any name.
    ///
    /// `.completeUntilFirstUserAuthentication` keeps the items unreadable until the device is first
    /// unlocked after it starts. `CSSearchableIndex.default()` gives no such protection.
    private static func index(_ domain: SpotlightDomain) -> CSSearchableIndex {
      CSSearchableIndex(name: domain.rawValue, protectionClass: .completeUntilFirstUserAuthentication)
    }

    private static func groupKey(_ domain: SpotlightDomain) -> String { "spotlight.group.\(domain.rawValue)" }

    static let live = SpotlightIndexBackend(
      loadSummary: { domain in
        await withCheckedContinuation { continuation in
          index(domain).fetchLastClientState { state, _ in
            continuation.resume(returning: state.flatMap { String(data: $0, encoding: .utf8) })
          }
        }
      },
      write: { domain, batch in
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
          let index = index(domain)
          index.beginBatch()
          index.endBatch(withClientState: Data())
          index.beginBatch()
          if !batch.gone.isEmpty { index.deleteSearchableItems(withIdentifiers: batch.gone) }
          if !batch.items.isEmpty {
            index.indexSearchableItems(batch.items.map { $0.searchableItem(inGroup: batch.group) })
          }
          index.endBatch(withClientState: Data((batch.summary?.stored ?? "").utf8)) { error in
            if let error { continuation.resume(throwing: error) } else { continuation.resume() }
          }
        }
      },
      deleteOtherGroups: { domain, group in
        try await index(domain).deleteSearchableItems(withDomainIdentifiers: domain.names(exceptGroup: group))
        // The Mac app kept the identifiers of its items here up to version 1.0.8.
        UserDefaults.standard.removeObject(forKey: "spotlight.indexedIdentifiers.\(domain.rawValue)")
      },
      lastGroup: { UserDefaults.standard.object(forKey: groupKey($0)) as? Int },
      rememberGroup: { UserDefaults.standard.set($1, forKey: groupKey($0)) })
  }

  /// The app's part of the system's search index.
  ///
  /// The index is the only record of what it holds. It answers with a summary and not with the items,
  /// so the first replace of a run either finds what it would write or writes the whole domain anew.
  /// Items of an earlier layout, of a store that was erased or of a write that broke off go with it.
  /// Every later replace of the run writes what changed.
  ///
  /// iPhone and iPad write as the app is left, and have about half a minute for it. A busy system took
  /// that long to answer a single question. So the question for the summary has a limit, and a whole
  /// domain is written before the old items are deleted: the deletion can take as long.
  ///
  /// The system may delete by domain after it took in what was written later. A whole domain is
  /// therefore written to another group than the last one, and only the other groups are deleted.
  actor SpotlightIndexer {
    private struct Holding {
      /// The fingerprint of every item.
      let items: [String: UInt64]
      let group: Int
    }

    private let backend: SpotlightIndexBackend
    private let answerLimit: Duration
    /// What the index holds of a domain, once this run knows.
    private var indexed: [SpotlightDomain: Holding] = [:]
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
      let known = indexed[domain]
      if known?.items == next { return }
      // After a write that failed in this run nobody knows what the index holds.
      let stored = known == nil && !failed.contains(domain) ? await storedSummary(domain) : nil
      if let stored, stored == SpotlightSummary(of: next, group: stored.group) {
        indexed[domain] = Holding(items: next, group: stored.group)
        return
      }

      indexed[domain] = nil
      failed.insert(domain)
      let group: Int
      if let known {
        group = known.group
        try await backend.write(
          domain,
          SpotlightIndexBatch(
            group: group, items: documents.filter { known.items[$0.identifier] != next[$0.identifier] },
            gone: Set(known.items.keys).subtracting(next.keys).sorted(),
            summary: SpotlightSummary(of: next, group: group)))
      } else {
        let last = stored?.group ?? backend.lastGroup(domain)
        group = last.map { ($0 + 1) % SpotlightDomain.groupCount } ?? 0
        backend.rememberGroup(domain, group)
        try await backend.write(domain, SpotlightIndexBatch(group: group, items: documents))
        try await backend.deleteOtherGroups(domain, group)
        try await backend.write(
          domain, SpotlightIndexBatch(group: group, summary: SpotlightSummary(of: next, group: group)))
      }
      failed.remove(domain)
      indexed[domain] = Holding(items: next, group: group)
    }

    /// The summary the index keeps, or nil when it does not answer in time.
    private func storedSummary(_ domain: SpotlightDomain) async -> SpotlightSummary? {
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
      return (await answers.first { _ in true } ?? nil).flatMap(SpotlightSummary.init(stored:))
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
