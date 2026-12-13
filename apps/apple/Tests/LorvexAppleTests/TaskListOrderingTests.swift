import Foundation
import LorvexCore
import Testing

@testable import LorvexApple
@testable import LorvexMobile

@MainActor
@Test
func listScheduleOrdersBothPlatformsBeforePaging() async throws {
  let key = "order.\(UUID().uuidString)"
  let defaults = try #require(UserDefaults(suiteName: key))
  defer { defaults.removePersistentDomain(forName: key) }
  let core = try await makeSeededInMemoryCore()
  let id = try await core.createList(name: "Workshop", description: nil).id
  let day = Date(timeIntervalSince1970: 1_800_000_000)
  let next = day.addingTimeInterval(86_400)
  let drafts: [TaskCreateDraft] = [
    .init(title: "Backlog", listID: id, priority: .p3),
    .init(title: "Later", listID: id, priority: .p1, dueDate: next),
    .init(title: "No date", listID: id, priority: .p1),
    .init(title: "Afternoon", listID: id, priority: .p1, plannedDate: day, plannedTime: 800..<820),
    .init(title: "Flexible", listID: id, priority: .p2, plannedDate: day),
    .init(title: "Morning", listID: id, priority: .p3, dueDate: next, plannedDate: day, plannedTime: 480..<510),
    .init(title: "Deadline", listID: id, priority: .p1, dueDate: day),
    .init(title: "First", listID: id, priority: .p2, plannedDate: day, plannedTime: 480..<500),
  ]
  for draft in drafts { _ = try await core.createTask(draft) }
  let mac = AppStore(core: core, defaults: defaults)
  let phone = MobileStore(core: core, defaults: defaults)
  mac.setTaskWorkspaceListScope(id)
  let expected = ["First", "Morning", "Afternoon", "Deadline", "Flexible", "Later", "No date", "Backlog"]
  var all: [String] = []
  var cursor: Int? = 0
  while let start = cursor {
    let page = try await mac.taskWorkspacePage(
      status: .open, filter: mac.taskWorkspaceLoadSignature, offset: start, limit: 3)
    let mobile = await phone.taskWorkspacePage(scope: .list(id), query: "", limit: 3, offset: start)
    #expect(page.tasks.map(\.id) == mobile.tasks.map(\.id))
    #expect(page.nextOffset == mobile.nextOffset)
    all += page.tasks.map(\.title)
    cursor = page.nextOffset
    if let cursor { try #require(cursor > start) }
  }
  #expect(all == expected)
  await mac.loadTaskWorkspace()
  #expect(mac.taskWorkspaceOpenTasks.map(\.title) == expected)

  let signature = mac.taskWorkspaceLoadSignature
  mac.setTaskWorkspaceTableMode(true)
  #expect(mac.taskWorkspaceLoadSignature.order == .priority)
  mac.setTaskWorkspaceTableMode(false)
  #expect(mac.taskWorkspaceLoadSignature == signature)
  mac.searchText = "Work"
  #expect(mac.taskWorkspaceLoadSignature.order == .priority)
  mac.searchText = ""
  mac.taskWorkspaceListOrder = .priority
  #expect(mac.taskWorkspaceLoadSignature != signature)
  await mac.loadTaskWorkspace()
  phone.listOrdering[id] = .priority
  let mobile = await phone.taskWorkspacePage(scope: .list(id), query: "")
  #expect(mac.taskWorkspaceOpenTasks.map(\.id) == mobile.tasks.map(\.id))
  #expect(mobile.tasks.first?.title == "Deadline")
  mac.setTaskWorkspaceListScope(nil)
  #expect(mac.taskWorkspaceLoadSignature.order == .priority)
}

@MainActor
@Test
func listSchedulePreferenceIsLocalAndIndependentForEachList() throws {
  let key = "order.\(UUID().uuidString)"
  let defaults = try #require(UserDefaults(suiteName: key))
  defer { defaults.removePersistentDomain(forName: key) }
  let ordering = TaskListOrdering(defaults: defaults)
  ordering["A"] = .priority
  let restored = TaskListOrdering(defaults: defaults)
  #expect(restored["A"] == .priority)
  #expect(restored["B"] == .date)
  restored["A"] = .date
  #expect(TaskListOrdering(defaults: defaults)["A"] == .date)
  #expect(restored[nil] == .priority)
}
