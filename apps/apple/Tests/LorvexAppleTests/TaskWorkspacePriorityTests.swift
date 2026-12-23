import Foundation
import Testing

@testable import LorvexApple
@testable import LorvexCore

@MainActor
@Test
func taskWorkspacePriorityFindsRowsBeyondFirstPageAndClearsInsideList() async throws {
  let core = try makeInMemoryCore()
  let list = try await core.createList(name: "Priority check", description: nil)
  for index in 0..<AppStore.taskWorkspacePageLimit {
    _ = try await core.createTask(.init(title: "Report \(index)", listID: list.id, priority: .p1))
  }
  let later = try await core.createTask(.init(title: "Report appendix", listID: list.id, priority: .p3))
  _ = try await core.createTask(.init(title: "Other report", priority: .p3))
  let store = AppStore(core: core)
  store.setTaskWorkspaceListScope(list.id)
  await store.loadTaskWorkspace()
  #expect(!store.taskWorkspaceOpenTasks.contains { $0.id == later.id })
  #expect(store.taskWorkspaceHasMore(status: .open))

  // A peer inserted a dated task before the old cursor, but the change
  // notification has not arrived. Page two now repeats page one's last id.
  let inserted = try await core.createTask(
    .init(
      title: "Report cover", listID: list.id, priority: .p1,
      dueDate: PlannedDayBridge.storageDate(forLocalInstant: Date())))
  let oldBoundary = try #require(store.taskWorkspaceOpenTasks.last)
  let shifted = try await store.taskWorkspacePage(
    status: .open, filter: store.taskWorkspaceLoadSignature, offset: AppStore.taskWorkspacePageLimit)
  try #require(shifted.tasks.first?.id == oldBoundary.id)
  await store.loadMoreTaskWorkspace(status: .open)
  let ids = store.taskWorkspaceOpenTasks.map(\.id)
  #expect(ids.contains(inserted.id))
  #expect(ids.contains(later.id))
  #expect(Set(ids).count == ids.count)
  #expect(ids.count == AppStore.taskWorkspacePageLimit + 2)

  store.taskWorkspacePriorityFilter = .p3
  #expect(!store.taskWorkspaceHasLoaded)
  #expect(!store.taskWorkspaceHasMore(status: .open))
  await store.loadTaskWorkspace()
  #expect(store.taskWorkspaceOpenTasks.map(\.id) == [later.id])
  #expect(!store.taskWorkspaceHasMore(status: .open))

  store.taskWorkspacePriorityFilter = .p2
  await store.loadTaskWorkspace()
  #expect(store.taskWorkspaceAllTasks.isEmpty)
  let action = try #require(TasksView(store: store).priorityEmptyState?.action)
  action.handler()
  #expect(store.taskWorkspacePriorityFilter == nil)
  #expect(store.taskWorkspaceListScopeID == list.id)
  await store.loadTaskWorkspace()
  #expect(store.taskWorkspaceOpenTasks.count == AppStore.taskWorkspacePageLimit)
}

@MainActor
@Test
func taskWorkspacePriorityScheduledPagesSkipNonmatchesAndResumeAtNextMatch() async throws {
  let core = try makeInMemoryCore()
  let list = try await core.createList(name: "Scheduled", description: nil)
  let start = Date()
  var expected: [String] = []
  for day in 1...9 {
    let isMatch = [3, 5, 6, 8].contains(day)
    let date = try #require(Calendar.current.date(byAdding: .day, value: day, to: start))
    let task = try await core.createTask(
      .init(
        title: day == 2 ? "Other" : "Report", listID: day == 4 ? nil : list.id,
        priority: isMatch || day == 2 || day == 4 ? .p3 : .p1,
        availableFrom: PlannedDayBridge.storageDate(forLocalInstant: date)))
    if isMatch { expected.append(task.id) }
  }
  let store = AppStore(core: core)
  let filter = TaskWorkspaceFilter(text: "report", listID: list.id, priority: .p3)
  let first = try await store.taskWorkspacePage(status: .scheduled, filter: filter, limit: 2)
  let next = try #require(first.nextOffset)
  let second = try await store.taskWorkspacePage(status: .scheduled, filter: filter, offset: next, limit: 2)
  #expect((first.tasks + second.tasks).map(\.id) == expected)
  #expect(second.nextOffset == nil)
}

@MainActor
@Test
func taskWorkspacePriorityKeepsLegacyUnspecifiedTasksWithMediumPriority() async throws {
  let core = try makeInMemoryCore()
  let old = try await core.createTask(.init(title: "Report imported"))
  try core.write { db in
    try db.execute(sql: "UPDATE tasks SET priority = NULL WHERE id = ?", arguments: [old.id])
  }
  let current = try await core.createTask(.init(title: "Report medium", priority: .p2))
  _ = try await core.createTask(.init(title: "Report urgent", priority: .p1))
  let store = AppStore(core: core)
  store.taskWorkspacePriorityFilter = .p2
  store.searchText = "Report"
  await store.loadTaskWorkspace()
  #expect(Set(store.taskWorkspaceOpenTasks.map(\.id)) == [old.id, current.id])
}

@MainActor
@Test
func taskWorkspacePrioritySurvivesBothWindowsSwitchingToAuditAndBack() throws {
  let store = AppStore(core: try makeInMemoryCore())
  store.taskWorkspacePriorityFilter = .p1
  for _ in 0..<2 { store.setTaskWorkspaceTableMode(true) }
  #expect(store.taskWorkspacePriorityFilter == nil)
  for _ in 0..<2 { store.setTaskWorkspaceTableMode(false) }
  #expect(store.taskWorkspacePriorityFilter == .p1)
}

@MainActor
@Test func archivedListTasksKeepTheirStatusAndDisplayTheirOwningList() async throws {
  let core = try makeInMemoryCore()
  let list = try await core.createList(name: "Past projects", description: nil)
  let task = try await core.createTask(.init(title: "Finish the checklist", listID: list.id))
  let staleActiveCatalog = try await core.loadLists()
  let store = AppStore(core: core)
  await store.archiveList(list)
  let loaded = try await core.loadTask(id: task.id)

  #expect(loaded.listID == list.id)
  #expect(loaded.status == .open)
  #expect(store.taskDetailListSummary(task: loaded) == "Past projects · Archived")
  #expect(store.taskListNamesByID[list.id] == store.taskDetailListSummary(task: loaded))

  // A refresh may briefly contain both catalog versions. Use the active
  // reading consistently with the inspector and leave task state intact.
  store.lists = staleActiveCatalog
  #expect(store.taskListNamesByID[list.id] == "Past projects")
  #expect(store.taskDetailListSummary(task: loaded) == "Past projects")
}
