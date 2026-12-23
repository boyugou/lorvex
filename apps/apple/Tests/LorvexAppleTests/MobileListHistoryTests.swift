import LorvexCore
import Testing

@testable import LorvexMobile

/// A list's page on iPhone and iPad shows its open tasks. What else the list
/// holds is one tap away at the end of the page, and only that list's tasks.
@Suite("A list's someday, completed and cancelled tasks on iPhone")
@MainActor
struct MobileListHistoryTests {
  @Test("The page counts and opens what the list holds besides its open tasks")
  func countsAndPages() async throws {
    let core = try makeInMemoryCore()
    let list = try await core.createList(name: "Garden", description: nil)
    let other = try await core.createList(name: "Kitchen", description: nil)
    func task(_ title: String, in list: LorvexList) async throws -> LorvexTask {
      let task = try await core.createTask(title: title, notes: "")
      return try await core.moveTask(id: task.id, toListID: list.id)
    }
    _ = try await task("Water the beds", in: list)
    let planted = try await task("Plant the beans", in: list)
    let raked = try await task("Rake the leaves", in: list)
    let dropped = try await task("Build a pond", in: list)
    let elsewhere = try await task("Fix the tap", in: other)
    for id in [planted.id, raked.id, elsewhere.id] {
      _ = try await core.completeTask(id: id)
      try await Task.sleep(for: .milliseconds(5))
    }
    _ = try await core.cancelTask(id: dropped.id)

    let store = MobileStore(core: core)
    #expect(await store.listHistoryCounts(list.id) == [.someday: 0, .completed: 2, .cancelled: 1])
    let completed = try #require(
      await store.readTaskWorkspacePage(scope: .listHistory(list.id, .completed), query: ""))
    #expect(completed.tasks.map(\.id) == [raked.id, planted.id])
    let found = try #require(
      await store.readTaskWorkspacePage(scope: .listHistory(list.id, .completed), query: "beans"))
    #expect(found.tasks.map(\.id) == [planted.id])
  }

  @Test("Deleting or archiving a list closes the page of its completed tasks too")
  func routesCloseWithTheList() async throws {
    let core = try makeInMemoryCore()
    let list = try await core.createList(name: "Garden", description: nil)
    let store = MobileStore(core: core, selectedTab: .tasks)
    await store.refresh()
    store.tasksRoutePath = [.tasksScope(.list(list.id)), .tasksScope(.listHistory(list.id, .completed))]
    store.routePath = [.tasksScope(.completed)]
    #expect(await store.setListArchived(list, archived: true))
    #expect(store.tasksRoutePath.isEmpty)
    #expect(store.routePath == [.tasksScope(.completed)])
  }

  @Test("The page on top is the one that holds the selected task")
  func frontmostPage() async throws {
    let core = try makeInMemoryCore()
    let list = try await core.createList(name: "Garden", description: nil)
    let store = MobileStore(core: core, selectedTab: .tasks)
    await store.refresh()
    #expect(store.frontmostTasksScope == nil)
    store.tasksRoutePath = [.tasksScope(.list(list.id))]
    #expect(store.frontmostTasksScope == .list(list.id))
    store.tasksRoutePath += [.tasksScope(.listHistory(list.id, .completed)), .task("a")]
    #expect(store.frontmostTasksScope == .listHistory(list.id, .completed))
    #expect(store.showsTaskPage)
    // A task written down there goes to the list, as on the list's own page.
    store.tasksRoutePath.removeLast()
    store.openCaptureFromCurrentScope()
    #expect(store.captureDraft.defaultListID == list.id)
    #expect(!store.showsTaskPage)
    store.selectedTab = .today
    #expect(store.frontmostTasksScope == nil)
  }
}
