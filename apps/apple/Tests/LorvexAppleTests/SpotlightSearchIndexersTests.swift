import Foundation
import Testing

@testable import LorvexCore

/// Stands in for the system's index: what it holds, and what was asked of it.
private actor FakeSystemIndex {
  var titles: [String: String] = [:]
  var domains: [String: SpotlightDomain] = [:]
  var summaries: [SpotlightDomain: String] = [:]
  private(set) var added: [[String]] = []
  private(set) var deleted: [[String]] = []
  private(set) var deletedDomains: [SpotlightDomain] = []
  var refusesDeletes = false

  struct Refused: Error {}

  func write(_ change: SpotlightIndexChange, to domain: SpotlightDomain) throws {
    summaries[domain] = nil
    if change.clearsDomain {
      deletedDomains.append(domain)
      titles = titles.filter { domains[$0.key] != domain }
    }
    for document in change.items {
      titles[document.identifier] = document.title
      domains[document.identifier] = document.domain
    }
    if !change.items.isEmpty { added.append(change.items.map(\.identifier)) }
    if !change.gone.isEmpty {
      if refusesDeletes { throw Refused() }
      deleted.append(change.gone)
      for identifier in change.gone { titles[identifier] = nil }
    }
    summaries[domain] = change.summary
  }

  func refuseDeletes(_ refuses: Bool) { refusesDeletes = refuses }

  /// The system lost the index, and the summaries in it.
  func lose() {
    titles = [:]
    summaries = [:]
  }

  nonisolated var backend: SpotlightIndexBackend {
    SpotlightIndexBackend(
      loadSummary: { await self.summaries[$0] }, write: { try await self.write($1, to: $0) })
  }
}

@Suite("The app's part of the system's search index")
struct SpotlightSearchIndexersTests {
  private let system = FakeSystemIndex()

  /// An indexer as a new run of the app makes one: it knows only what the index says.
  private func newRun() -> SpotlightIndexer { SpotlightIndexer(backend: system.backend) }

  private func task(_ id: String, _ title: String, due: String? = nil) -> SpotlightDocument {
    SpotlightDocument(
      task: TaskSearchIndexEntry(
        id: id, title: title, dueDate: due.flatMap { LorvexDateFormatters.utcMidnight(ofDayKey: $0) }))
  }

  @Test("An empty domain is cleared once")
  func emptyDomain() async throws {
    let indexer = newRun()
    try await indexer.replace(.tasks, with: [])
    try await indexer.replace(.tasks, with: [])
    #expect(await system.deletedDomains == [.tasks])
    #expect(await system.deleted.isEmpty)
    #expect(await system.added.isEmpty)
  }

  @Test("Only what changed since the last replace is written")
  func onlyChanges() async throws {
    let indexer = newRun()
    try await indexer.replace(.tasks, with: [task("a", "One"), task("b", "Two")])
    try await indexer.replace(.tasks, with: [task("b", "Two"), task("a", "One")])
    try await indexer.replace(.tasks, with: [task("a", "One"), task("b", "Two, edited"), task("c", "Three")])
    try await indexer.replace(.tasks, with: [task("a", "One", due: "2026-12-24"), task("b", "Two, edited")])
    #expect(
      await system.added == [
        ["lorvex-task:a", "lorvex-task:b"], ["lorvex-task:b", "lorvex-task:c"], ["lorvex-task:a"],
      ])
    #expect(await system.deleted == [["lorvex-task:c"]])
  }

  @Test("A new run of the app writes nothing when nothing changed")
  func newRunWritesNothing() async throws {
    let tasks = [task("a", "One"), task("b", "Two", due: "2026-12-24")]
    try await newRun().replace(.tasks, with: tasks)
    try await newRun().replace(.tasks, with: tasks.reversed())
    #expect(await system.added.count == 1)
  }

  @Test("A new run deletes what went away while the app was closed")
  func newRunDeletes() async throws {
    try await newRun().replace(.tasks, with: [task("a", "One"), task("b", "Two")])
    try await newRun().replace(.tasks, with: [task("a", "One")])
    #expect(await system.titles == ["lorvex-task:a": "One"])
  }

  /// The simulator kept the items of an app that was deleted and installed again, with a store of its
  /// own. Nothing on the device knew their identifiers.
  @Test("A new run clears items that nothing remembers")
  func forgottenItems() async throws {
    let home = LorvexList(
      id: "home", name: "Home", color: nil, icon: nil, description: nil, openCount: 0, totalCount: 0, updatedAt: "")
    try await newRun().replace(.lists, with: [SpotlightDocument(list: home)])
    try await newRun().replace(.tasks, with: [task("a", "One"), task("b", "Two")])
    try await newRun().replace(.tasks, with: [task("c", "Three")])
    #expect(await system.titles == ["lorvex-list:home": "Home", "lorvex-task:c": "Three"])
  }

  @Test("A write that broke off is not taken for a whole one")
  func brokenOff() async throws {
    let before = [task("a", "One"), task("b", "Two")]
    let indexer = newRun()
    try await indexer.replace(.tasks, with: before)
    await system.refuseDeletes(true)
    await #expect(throws: FakeSystemIndex.Refused.self) {
      try await indexer.replace(.tasks, with: [task("a", "One, edited")])
    }
    await system.refuseDeletes(false)
    // The person took the edit back, in the same run or in the next.
    for run in [indexer, newRun()] {
      try await run.replace(.tasks, with: before)
      #expect(await system.titles == ["lorvex-task:a": "One", "lorvex-task:b": "Two"])
    }
  }

  @Test("An index the system lost is written again")
  func lostIndex() async throws {
    let tasks = [task("a", "One")]
    try await newRun().replace(.tasks, with: tasks)
    await system.lose()
    try await newRun().replace(.tasks, with: tasks)
    #expect(await system.titles == ["lorvex-task:a": "One"])
  }

  @Test("A replace that failed halfway is finished by the next one")
  func failedReplace() async throws {
    let indexer = newRun()
    try await indexer.replace(.tasks, with: [task("a", "One"), task("b", "Two")])
    await system.refuseDeletes(true)
    await #expect(throws: FakeSystemIndex.Refused.self) {
      try await indexer.replace(.tasks, with: [task("a", "One, edited")])
    }
    await system.refuseDeletes(false)
    try await indexer.replace(.tasks, with: [task("a", "One, edited")])
    #expect(await system.titles == ["lorvex-task:a": "One, edited"])
  }

  /// iPhone gives an app that was left about half a minute, and a busy system took as long to answer.
  @Test("A system that does not say what it holds is still given everything")
  func silentSystem() async throws {
    let backend = SpotlightIndexBackend(
      loadSummary: { _ in
        try? await Task.sleep(for: .seconds(600))
        return nil
      }, write: system.backend.write)
    try await newRun().replace(.tasks, with: [task("gone", "Gone")])
    let indexer = SpotlightIndexer(backend: backend, answerLimit: .milliseconds(10))
    try await indexer.replace(.tasks, with: [task("a", "One")])
    #expect(await system.titles == ["lorvex-task:a": "One"])
  }

  @Test("Two replaces at once leave what the later one asked for")
  func overlapping() async throws {
    let indexer = newRun()
    let first = [task("a", "One"), task("b", "Two")]
    let second = [task("a", "One, edited")]
    let earlier = Task { try await indexer.replace(.tasks, with: first) }
    // The second starts once the index has been asked for the first.
    while await system.added.isEmpty { await Task.yield() }
    try await indexer.replace(.tasks, with: second)
    try await earlier.value
    #expect(await system.titles == ["lorvex-task:a": "One, edited"])
  }
}
