import Foundation
import Testing

@testable import LorvexCore

/// Stands in for the system's index: what it holds, and what was asked of it.
private actor FakeSystemIndex {
  var titles: [String: String] = [:]
  var summaries: [SpotlightDomain: String] = [:]
  private(set) var added: [[String]] = []
  private(set) var deleted: [[String]] = []
  private(set) var deletedDomains: [SpotlightDomain] = []
  var refusesDeletes = false

  struct Refused: Error {}

  func add(_ documents: [SpotlightDocument]) {
    added.append(documents.map(\.identifier))
    for document in documents { titles[document.identifier] = document.title }
  }

  func delete(_ identifiers: [String]) throws {
    if refusesDeletes { throw Refused() }
    deleted.append(identifiers)
    for identifier in identifiers { titles[identifier] = nil }
  }

  func delete(_ domain: SpotlightDomain) {
    deletedDomains.append(domain)
    titles = [:]
  }

  func save(_ summary: String, for domain: SpotlightDomain) { summaries[domain] = summary }
  func refuseDeletes(_ refuses: Bool) { refusesDeletes = refuses }

  /// The system lost the index, and the summaries in it.
  func lose() {
    titles = [:]
    summaries = [:]
  }

  nonisolated var backend: SpotlightIndexBackend {
    SpotlightIndexBackend(
      addItems: { await self.add($0) },
      deleteIdentifiers: { try await self.delete($0) },
      deleteDomain: { await self.delete($0) },
      loadSummary: { await self.summaries[$0] },
      saveSummary: { await self.save($1, for: $0) })
  }
}

@Suite("The app's part of the system's search index")
struct SpotlightSearchIndexersTests {
  private let system = FakeSystemIndex()
  private let suite = "SpotlightSearchIndexersTests.\(UUID().uuidString)"

  /// An indexer as a new run of the app makes one: it knows only what the last run kept.
  private func newRun() throws -> SpotlightIndexer {
    SpotlightIndexer(backend: system.backend, defaults: try #require(UserDefaults(suiteName: suite)))
  }

  private func task(_ id: String, _ title: String, due: String? = nil) -> SpotlightDocument {
    SpotlightDocument(
      task: TaskSearchIndexEntry(
        id: id, title: title, dueDate: due.flatMap { LorvexDateFormatters.utcMidnight(ofDayKey: $0) }))
  }

  private func forget() { UserDefaults.standard.removePersistentDomain(forName: suite) }

  @Test("An empty domain is deleted by name, once")
  func emptyDomain() async throws {
    defer { forget() }
    let indexer = try newRun()
    try await indexer.replace(.tasks, with: [])
    try await indexer.replace(.tasks, with: [])
    #expect(await system.deletedDomains == [.tasks])
    #expect(await system.deleted.isEmpty)
    #expect(await system.added.isEmpty)
  }

  @Test("Only what changed since the last replace is written")
  func onlyChanges() async throws {
    defer { forget() }
    let indexer = try newRun()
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
    defer { forget() }
    let tasks = [task("a", "One"), task("b", "Two", due: "2026-12-24")]
    try await newRun().replace(.tasks, with: tasks)
    try await newRun().replace(.tasks, with: tasks.reversed())
    #expect(await system.added.count == 1)
  }

  @Test("A new run deletes what went away while the app was closed")
  func newRunDeletes() async throws {
    defer { forget() }
    try await newRun().replace(.tasks, with: [task("a", "One"), task("b", "Two")])
    try await newRun().replace(.tasks, with: [task("a", "One")])
    #expect(await system.titles == ["lorvex-task:a": "One"])
  }

  @Test("An index the system lost is written again")
  func lostIndex() async throws {
    defer { forget() }
    let tasks = [task("a", "One")]
    try await newRun().replace(.tasks, with: tasks)
    await system.lose()
    try await newRun().replace(.tasks, with: tasks)
    #expect(await system.titles == ["lorvex-task:a": "One"])
  }

  @Test("A replace that failed halfway is finished by the next one")
  func failedReplace() async throws {
    defer { forget() }
    let indexer = try newRun()
    try await indexer.replace(.tasks, with: [task("a", "One"), task("b", "Two")])
    await system.refuseDeletes(true)
    await #expect(throws: FakeSystemIndex.Refused.self) {
      try await indexer.replace(.tasks, with: [task("a", "One, edited")])
    }
    await system.refuseDeletes(false)
    try await indexer.replace(.tasks, with: [task("a", "One, edited")])
    #expect(await system.titles == ["lorvex-task:a": "One, edited"])
  }

  @Test("Two replaces at once leave what the later one asked for")
  func overlapping() async throws {
    defer { forget() }
    let indexer = try newRun()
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
