import Foundation
import Testing

@testable import LorvexApple
@testable import LorvexCore

@MainActor
@Test
func taskWorkspaceCurrentPagesContainOnlyVisibleNeverDeferredTasks() async throws {
  let core = try makeInMemoryCore()
  let list = try await core.createList(name: "Studio", description: nil)
  let store = AppStore(core: core)
  let future = try #require(store.deferStorageDate(daysFromNow: 5))
  let past = try #require(store.deferStorageDate(daysFromNow: -2))
  let label = "Draft 报告"
  let pushed = try await core.createTask(.init(title: label, listID: list.id, priority: .p1))
  _ = try await core.deferTask(id: pushed.id, until: future)
  _ = try await core.startTask(id: pushed.id)
  let hidden = try await core.createTask(.init(title: label, listID: list.id, priority: .p1, availableFrom: future))
  let overdue = try await core.createTask(
    .init(
      title: label, listID: list.id, priority: .p2, dueDate: past, availableFrom: future))
  let planned = try await core.createTask(.init(title: label, listID: list.id, priority: .p3, plannedDate: future))
  _ = try await core.startTask(id: planned.id)
  let other = try await core.createTask(.init(title: label, priority: .p3))

  for scope in [nil, list.id] {
    for text in ["", "draft", "报告"] {
      let filter = TaskWorkspaceFilter(text: text, listID: scope, priority: nil)
      let expected = scope == nil ? [overdue.id, planned.id, other.id] : [overdue.id, planned.id]
      var ids: [String] = []
      var offset: Int? = 0
      for _ in 0...expected.count {
        guard let start = offset else { break }
        let page = try await store.taskWorkspacePage(status: .open, filter: filter, offset: start, limit: 1)
        ids += page.tasks.map(\.id)
        offset = page.nextOffset
      }
      #expect(offset == nil)
      #expect(Set(ids) == Set(expected))
      #expect(ids.count == expected.count)
      let later = try await store.taskWorkspacePage(status: .deferred, filter: filter, limit: 1)
      #expect(later.tasks.map(\.id) == [pushed.id])
      #expect(later.nextOffset == nil)
      let scheduled = try await store.taskWorkspacePage(status: .scheduled, filter: filter, limit: 1)
      #expect(scheduled.tasks.map(\.id) == [hidden.id])
    }
  }
}
