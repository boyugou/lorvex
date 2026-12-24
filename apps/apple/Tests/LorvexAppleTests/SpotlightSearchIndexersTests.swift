import Foundation
import Synchronization
import Testing

@testable import LorvexCore

/// Stands in for the system's index: what it holds, and what was asked of it.
private actor FakeSystemIndex {
  private struct Item {
    let title: String
    let name: String
  }

  private var items: [String: Item] = [:]
  var titles: [String: String] { items.mapValues(\.title) }
  private var summaries: [SpotlightDomain: String] = [:]
  private(set) var added: [[String]] = []
  private(set) var deleted: [[String]] = []
  private(set) var clearedDomains: [SpotlightDomain] = []
  private var refusesDeletes = false
  /// The deletions the system has not come to, while it takes its time.
  private var waiting: [(names: [String], done: CheckedContinuation<Void, Never>)]?
  /// What the device remembers, apart from the index.
  private nonisolated let groups = Mutex<[SpotlightDomain: Int]>([:])

  struct Refused: Error {}

  func write(_ batch: SpotlightIndexBatch, to domain: SpotlightDomain) throws {
    summaries[domain] = nil
    for document in batch.items {
      items[document.identifier] = Item(title: document.title, name: domain.name(ofGroup: batch.group))
    }
    if !batch.items.isEmpty { added.append(batch.items.map(\.identifier)) }
    if !batch.gone.isEmpty {
      if refusesDeletes { throw Refused() }
      deleted.append(batch.gone)
      for identifier in batch.gone { items[identifier] = nil }
    }
    summaries[domain] = batch.summary?.stored
  }

  func deleteGroups(of domain: SpotlightDomain, before group: Int) async throws {
    if refusesDeletes { throw Refused() }
    clearedDomains.append(domain)
    let names = domain.names(beforeGroup: group)
    if waiting == nil { delete(names) } else { await withCheckedContinuation { waiting?.append((names, $0)) } }
  }

  private func delete(_ names: [String]) {
    items = items.filter { item in !names.contains { item.value.name == $0 || item.value.name.hasPrefix($0 + ".") } }
  }

  func refuseDeletes(_ refuses: Bool) { refusesDeletes = refuses }

  /// From now on, what is deleted by name goes only when ``catchUp()`` is called.
  func fallBehind() { waiting = [] }

  func catchUp() {
    for (names, done) in waiting ?? [] {
      delete(names)
      done.resume()
    }
    waiting = nil
  }

  /// An item as an earlier version of the app wrote it.
  func addFromBeforeGroups(_ document: SpotlightDocument) {
    items[document.identifier] = Item(title: document.title, name: document.domain.rawValue)
  }

  /// The system lost the index, and the summaries in it.
  func lose() {
    items = [:]
    summaries = [:]
  }

  /// The app was deleted and installed again, and the index kept its items.
  nonisolated func forgetGroups() { groups.withLock { $0 = [:] } }

  private func summary(of domain: SpotlightDomain) -> String? { summaries[domain] }

  nonisolated var backend: SpotlightIndexBackend { backend { await self.summary(of: $0) } }

  nonisolated func backend(
    loadSummary: @escaping @Sendable (SpotlightDomain) async -> String?
  ) -> SpotlightIndexBackend {
    SpotlightIndexBackend(
      loadSummary: loadSummary,
      write: { try await self.write($1, to: $0) },
      deleteEarlierGroups: { try await self.deleteGroups(of: $0, before: $1) },
      lastGroup: { domain in self.groups.withLock { $0[domain] } },
      rememberGroup: { domain, group in self.groups.withLock { $0[domain] = group } })
  }
}

@Suite("The app's part of the system's search index")
struct SpotlightSearchIndexersTests {
  private let system = FakeSystemIndex()

  /// An indexer as a new run of the app makes one: it knows only what the index says.
  private func newRun() -> SpotlightIndexer { SpotlightIndexer(backend: system.backend) }

  /// A run of the app that lasts until the system has deleted what it was asked to.
  private func wholeRun(_ domain: SpotlightDomain, _ documents: [SpotlightDocument]) async throws {
    let indexer = newRun()
    try await indexer.replace(domain, with: documents)
    await indexer.settle()
  }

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
    await indexer.settle()
    #expect(await system.clearedDomains == [.tasks])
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
    try await wholeRun(.tasks, tasks)
    try await wholeRun(.tasks, tasks.reversed())
    #expect(await system.added.count == 1)
  }

  @Test("A new run deletes what went away while the app was closed")
  func newRunDeletes() async throws {
    try await wholeRun(.tasks, [task("a", "One"), task("b", "Two")])
    try await wholeRun(.tasks, [task("a", "One")])
    #expect(await system.titles == ["lorvex-task:a": "One"])
  }

  /// The simulator kept the items of an app that was deleted and installed again, with a store of its
  /// own. Nothing on the device knew their identifiers.
  @Test("A new run clears items that nothing remembers")
  func forgottenItems() async throws {
    let home = LorvexList(
      id: "home", name: "Home", color: nil, icon: nil, description: nil, openCount: 0, totalCount: 0, updatedAt: "")
    try await wholeRun(.lists, [SpotlightDocument(list: home)])
    try await wholeRun(.tasks, [task("a", "One"), task("b", "Two")])
    await system.addFromBeforeGroups(task("old", "Written by an earlier version"))
    system.forgetGroups()
    try await wholeRun(.tasks, [task("c", "Three")])
    #expect(await system.titles == ["lorvex-list:home": "Home", "lorvex-task:c": "Three"])
  }

  @Test("A write that broke off is not taken for a whole one")
  func brokenOff() async throws {
    let before = [task("a", "One"), task("b", "Two")]
    let indexer = newRun()
    try await indexer.replace(.tasks, with: before)
    await indexer.settle()
    await system.refuseDeletes(true)
    await #expect(throws: FakeSystemIndex.Refused.self) {
      try await indexer.replace(.tasks, with: [task("a", "One, edited")])
    }
    await system.refuseDeletes(false)
    // The person took the edit back, in the same run or in the next.
    for run in [indexer, newRun()] {
      try await run.replace(.tasks, with: before)
      await run.settle()
      #expect(await system.titles == ["lorvex-task:a": "One", "lorvex-task:b": "Two"])
    }
  }

  @Test("An index the system lost is written again")
  func lostIndex() async throws {
    let tasks = [task("a", "One")]
    try await wholeRun(.tasks, tasks)
    await system.lose()
    try await wholeRun(.tasks, tasks)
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
    let backend = system.backend { _ in
      try? await Task.sleep(for: .seconds(600))
      return nil
    }
    try await wholeRun(.tasks, [task("gone", "Gone")])
    let indexer = SpotlightIndexer(backend: backend, answerLimit: .milliseconds(10))
    try await indexer.replace(.tasks, with: [task("a", "One")])
    await indexer.settle()
    #expect(await system.titles == ["lorvex-task:a": "One"])
  }

  /// A busy simulator had not deleted by domain when the app was left half a minute later. Everything
  /// written after that waited, and nothing of it could be found.
  @Test("A deletion the system has not come to holds nothing up and takes nothing new", .timeLimit(.minutes(1)))
  func lateDeletion() async throws {
    try await wholeRun(.tasks, [task("a", "One"), task("gone", "Gone")])
    await system.fallBehind()
    let second = newRun()
    try await second.replace(.tasks, with: [task("a", "One, edited"), task("b", "Two")])
    try await second.replace(.tasks, with: [task("a", "One, edited"), task("b", "Two"), task("c", "Three")])
    #expect(await system.titles["lorvex-task:c"] == "Three")

    // The app ended and was opened again, and the system is still behind.
    let third = newRun()
    let last = [task("a", "One, edited again"), task("c", "Three")]
    try await third.replace(.tasks, with: last)
    #expect(await system.titles["lorvex-task:a"] == "One, edited again")

    await system.catchUp()
    for run in [second, third] { await run.settle() }
    #expect(await system.titles == ["lorvex-task:a": "One, edited again", "lorvex-task:c": "Three"])
  }

  /// A new install has nothing to write at first, and the first task was held up by the deletion.
  @Test("A kind of item there is none of holds nothing up", .timeLimit(.minutes(1)))
  func emptyKindDoesNotWait() async throws {
    await system.fallBehind()
    let indexer = newRun()
    try await indexer.replace(.tasks, with: [])
    try await indexer.replace(.tasks, with: [task("a", "One")])
    #expect(await system.titles == ["lorvex-task:a": "One"])
    await system.catchUp()
    await indexer.settle()
    #expect(await system.titles == ["lorvex-task:a": "One"])
  }

  /// Erasing this device's data goes on only once nothing of it can be found.
  @Test("Clearing a domain returns when its earlier items are gone", .timeLimit(.minutes(1)))
  func clearingWaits() async throws {
    try await wholeRun(.tasks, [task("a", "One")])
    await system.fallBehind()
    let indexer = newRun()
    let clearing = Task {
      try await indexer.replace(.tasks, with: [])
      try await indexer.waitUntilErased()
    }
    while await system.clearedDomains.count < 2 { await Task.yield() }
    #expect(await system.titles == ["lorvex-task:a": "One"])
    await system.catchUp()
    try await clearing.value
    #expect(await system.titles.isEmpty)
  }

  @Test("Clearing fails when the system refuses, and can be tried again")
  func refusedClearing() async throws {
    try await wholeRun(.tasks, [task("a", "One")])
    let indexer = newRun()
    await system.refuseDeletes(true)
    try await indexer.replace(.tasks, with: [])
    await #expect(throws: FakeSystemIndex.Refused.self) { try await indexer.waitUntilErased() }
    #expect(await system.titles == ["lorvex-task:a": "One"])
    await system.refuseDeletes(false)
    try await indexer.replace(.tasks, with: [])
    try await indexer.waitUntilErased()
    #expect(await system.titles.isEmpty)
  }

  @Test("A run that ended before the deletion leaves everything to the next")
  func endedBeforeDeletion() async throws {
    let tasks = [task("a", "One")]
    await system.fallBehind()
    let first = newRun()
    try await first.replace(.tasks, with: tasks)
    let second = newRun()
    try await second.replace(.tasks, with: tasks)
    #expect(await system.added.count == 2)
    await system.catchUp()
    for run in [first, second] { await run.settle() }
    try await wholeRun(.tasks, tasks)
    #expect(await system.titles == ["lorvex-task:a": "One"])
  }

  @Test("No name of a group is deleted with another's")
  func groupNames() {
    let names = SpotlightDomain.allCases.flatMap { domain in
      [domain.rawValue] + (0..<SpotlightDomain.groupCount).map(domain.name(ofGroup:))
    }
    for name in names { #expect(names.filter { $0.hasPrefix(name) } == [name]) }
    // A group is written in its turn, and the deletions of the two turns before it leave it alone.
    for group in 0..<SpotlightDomain.groupCount {
      for later in 0...2 {
        let name = SpotlightDomain.tasks.name(ofGroup: (group + later) % SpotlightDomain.groupCount)
        #expect(!SpotlightDomain.tasks.names(beforeGroup: group).contains(name))
      }
    }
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
