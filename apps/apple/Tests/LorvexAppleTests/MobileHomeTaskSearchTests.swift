import LorvexCore
import Testing

@testable import LorvexMobile

@Suite("Search from the Tasks tab")
struct MobileHomeTaskSearchTests {
  @Test("An empty list is findable by name or description, with name hits first")
  func matchingLists() {
    func list(_ name: String, description: String? = nil, archived: Bool = false) -> LorvexList {
      LorvexList(
        id: name, name: name, color: nil, icon: "book.fill", description: description,
        openCount: 0, totalCount: 0, updatedAt: "", archivedAt: archived ? "2026-11-02" : nil)
    }
    let lists = [
      list("Travel", description: "Café near campus"), list("Cafe journal"), list("Café"),
      list("Cafe visits", archived: true), list("Home"),
    ]
    let hits = MobileHomeTaskSearch.matchingLists(lists, query: "cafe")
    #expect(hits.map(\.name) == ["Café", "Cafe journal", "Travel"])
    #expect(MobileHomeTaskSearch.matchingLists(lists, query: "fill").isEmpty)
    let split = MobileHomeTaskSearch.matchingLists(lists, query: "campus travel")
    #expect(split.map(\.name) == ["Travel"])
  }

  @Test("Visible matches keep literal markup, emoji and the original folded spelling")
  func visibleWords() {
    let source = "📚 **Straße** · Łódź"
    let result = source.highlightingSearchTerms("strasse lodz")
    #expect(String(result.characters) == source)
    let bold = result.runs.filter { $0.inlinePresentationIntent == .stronglyEmphasized }
    #expect(bold.map { String(result[$0.range].characters) } == ["Straße", "Łódź"])
  }

  @MainActor @Test("Home includes completed, cancelled and someday work, while All stays open")
  func statusCoverageAndPaging() async throws {
    let core = try await makeSeededInMemoryCore()
    let query = "Orchidcatalog"
    let open = try await core.createTask(title: "\(query) A", notes: "")
    let done = try await core.createTask(title: "\(query) B", notes: "")
    let later = try await core.createTask(title: "\(query) C", notes: "")
    let cancelled = try await core.createTask(title: "\(query) D", notes: "")
    let archived = try await core.createTask(title: "\(query) E", notes: "")
    _ = try await core.completeTask(id: done.id)
    _ = try await core.markTaskSomeday(id: later.id)
    _ = try await core.cancelTask(id: cancelled.id)
    _ = try await core.completeTask(id: archived.id)
    _ = try await core.archiveTask(id: archived.id)
    let store = MobileStore(core: core)
    let scoped = await store.taskWorkspacePage(scope: .all, query: query)
    #expect(scoped.tasks.map(\.id) == [open.id])

    let key = MobileHomeTaskSearch.Key(query: query, revision: 0)
    var search = MobileHomeTaskSearch()
    for offset in [0, 2] {
      let request = try #require(search.request(for: key))
      #expect(request.offset == offset)
      let page = await store.homeTaskSearchPage(query: query, offset: request.offset, limit: 2)
      search.receive(page, for: request, current: key)
      if offset == 0 { search.loadMore() }
    }
    let results = try #require(search.results(for: key))
    #expect(results.tasks.count == 4)
    #expect(Set(results.tasks.map(\.id)) == [open.id, done.id, later.id, cancelled.id])
    #expect(results.nextOffset == nil)
    #expect(search.request(for: key) == nil)
  }

  @MainActor @Test("A data change reloads every row the search had loaded, which stay on screen meanwhile")
  func dataChangeKeepsLoadedRows() async throws {
    let core = try makeInMemoryCore()
    for index in 0..<100 { _ = try await core.createTask(title: "Row \(index)", notes: "") }
    let store = MobileStore(core: core)
    let key = MobileHomeTaskSearch.Key(query: "Row", revision: 0)
    var search = MobileHomeTaskSearch()
    func answer(_ request: MobileHomeTaskSearch.Request, for current: MobileHomeTaskSearch.Key) async {
      let page = await store.homeTaskSearchPage(
        query: request.key.query, offset: request.offset, covering: request.covering)
      search.receive(page, for: request, current: current)
    }
    await answer(try #require(search.request(for: key)), for: key)
    search.loadMore()
    await answer(try #require(search.request(for: key)), for: key)
    #expect(search.results(for: key)?.tasks.count == 100)

    let changed = MobileHomeTaskSearch.Key(query: "Row", revision: 1)
    #expect(search.results(for: changed)?.tasks.count == 100)
    let reload = try #require(search.request(for: changed))
    search.receive(nil, for: reload, current: changed)
    #expect(search.failed(for: changed))
    #expect(search.results(for: changed)?.tasks.count == 100)
    search.retry()
    #expect(search.request(for: changed) == reload)
    await answer(reload, for: changed)
    #expect(Set(search.results(for: changed)?.tasks.map(\.id) ?? []).count == 100)
    #expect(search.request(for: changed) == nil)
  }

  @MainActor @Test("The Plan for Today picker reloads every row it had loaded")
  func pickerReloadCoversLoadedRows() async throws {
    let core = try makeInMemoryCore()
    for index in 0..<60 { _ = try await core.createTask(title: "Row \(index)", notes: "") }
    let store = MobileStore(core: core)
    #expect(try await store.unplannedTodayCandidates(text: "", covering: 0).tasks.count == 40)
    let page = try await store.unplannedTodayCandidates(text: "", covering: 60)
    #expect(Set(page.tasks.map(\.id)).count == 60)
    #expect(page.nextOffset == nil)
  }

  @Test("Stale pages never mix, and a retry keeps prior results and blocked marks")
  func responseOrdering() throws {
    let key = MobileHomeTaskSearch.Key(query: "paper", revision: 2)
    let changed = MobileHomeTaskSearch.Key(query: "paper", revision: 3)
    let other = MobileHomeTaskSearch.Key(query: "work", revision: 2)
    var search = MobileHomeTaskSearch()
    let first = try #require(search.request(for: key))
    let page = MobileTaskWorkspacePage(tasks: [], totalMatching: 100, nextOffset: 80, blockedTaskIDs: ["a"])
    search.receive(page, for: first, current: other)
    #expect(search.results(for: key) == nil)
    search.receive(page, for: first, current: key)
    #expect(search.results(for: other) == nil)
    search.loadMore()
    let second = try #require(search.request(for: key))
    #expect(second.offset == 80)
    search.receive(.empty, for: second, current: changed)
    #expect(search.results(for: key) == page)
    #expect(search.request(for: changed)?.offset == 0)
    search.receive(nil, for: second, current: key)
    #expect(search.failed(for: key))
    #expect(search.request(for: key) == nil)
    #expect(search.results(for: key) == page)
    search.retry()
    #expect(search.request(for: key) == second)
    search.receive(
      .init(tasks: [], totalMatching: 100, nextOffset: nil, blockedTaskIDs: ["b"]),
      for: second, current: key)
    #expect(search.results(for: key)?.blockedTaskIDs == ["a", "b"])
    #expect(search.request(for: key) == nil)
  }
}

@Suite("Search in a collection")
struct MobileScopedTaskResultsTests {
  typealias Key = MobileScopedTaskResults.Key
  let work = Key(scope: .list("work"), query: "draft", revision: 1, order: .date)
  let first = MobileTaskWorkspacePage(tasks: [], totalMatching: 4, nextOffset: 2, blockedTaskIDs: ["a"])

  @Test("A new term drops hidden selections and rejects pending rows before the next search begins")
  func changeSearch() {
    var results = MobileScopedTaskResults()
    results.text = "draft"
    results.replace(with: first, for: work)
    results.selection = ["a", "b"]
    results.text = " draft "
    #expect(results.selection == ["a", "b"])
    #expect(results.canAppend(offset: 2, for: work))
    results.text = "review"
    #expect(results.selection.isEmpty)
    #expect(results.page == .empty)
    results.append(first, offset: 2, for: work)
    results.replace(with: first, for: work)
    #expect(results.loadedKey == nil)
    #expect(results.page == .empty)
    results.text = "draft"
    #expect(!results.canAppend(offset: 2, for: work))
  }

  @Test("A reload of the same list covers the rows on screen; another list starts at its first page")
  func reloadCoversLoadedRows() {
    var results = MobileScopedTaskResults()
    results.text = work.query
    #expect(results.reloadedCount(for: work) == 0)
    let rows = (0..<3).map {
      LorvexTask(
        id: "row-\($0)", title: "Row", notes: "", priority: .p2, status: .open, dueDate: nil,
        estimatedMinutes: nil, tags: [])
    }
    results.replace(with: .init(tasks: rows, totalMatching: 3, nextOffset: nil), for: work)
    let changed = Key(scope: work.scope, query: work.query, revision: 2, order: work.order)
    #expect(results.reloadedCount(for: changed) == 3)
    let otherList = Key(scope: .list("home"), query: work.query, revision: 2, order: work.order)
    #expect(results.reloadedCount(for: otherList) == 0)
  }

  @Test("A reload reads every row that was loaded, past one page")
  @MainActor
  func reloadReadsPastOnePage() async throws {
    let core = try makeInMemoryCore()
    for index in 0..<100 { _ = try await core.createTask(title: "Row \(index)", notes: "") }
    let store = MobileStore(core: core)
    let first = try #require(await store.readTaskWorkspacePage(scope: .all, query: "", covering: 0))
    #expect(first.tasks.count == 80)
    let all = try #require(await store.readTaskWorkspacePage(scope: .all, query: "", covering: 100))
    #expect(Set(all.tasks.map(\.id)).count == 100)
    #expect(all.nextOffset == nil)
  }

  @Test("Same-search selections survive paging, refresh and failed reads")
  func sameSearch() {
    var results = MobileScopedTaskResults()
    results.text = work.query
    results.replace(with: first, for: work)
    results.selection = ["a"]
    let updated = Key(scope: work.scope, query: work.query, revision: 2, order: work.order)
    #expect(!results.canAppend(offset: 2, for: updated))
    #expect(!results.canAppend(offset: 3, for: work))
    results.append(nil, offset: 2, for: work)
    #expect(results.failed && results.page == first)
    #expect(!results.canAppend(offset: 2, for: work))
    results.replace(with: first, for: updated)
    results.append(
      .init(tasks: [], totalMatching: 4, nextOffset: nil, blockedTaskIDs: ["c"]),
      offset: 2, for: updated)
    #expect(results.page.blockedTaskIDs == ["a", "c"])
    #expect(!results.failed)
    #expect(results.selection == ["a"])
    results.text = ""
    #expect(results.page == .empty && results.selection.isEmpty)
    let browse = Key(scope: .all, query: "", revision: 2, order: .date)
    results.replace(with: nil, for: browse)
    #expect(results.failed && results.loadedKey == nil)
    results.replace(with: .empty, for: browse)
    #expect(!results.failed && results.loadedKey == browse)
  }
}
