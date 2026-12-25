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
  let day = Date(timeIntervalSince1970: 1_799_971_200)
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

@MainActor
@Test
func scheduledBrowseOrdersTimeBlocksBeforeFlexibleWorkAcrossPages() async throws {
  let core = try makeInMemoryCore()
  let phone = MobileStore(core: core)
  let day = try #require(LorvexDateFormatters.ymdUTC.date(from: "2027-01-01"))
  let prior = try #require(PlannedDayBridge.storageDate(forLogicalDay: "2026-12-31"))
  let drafts: [TaskCreateDraft] = [
    .init(title: "Unscheduled", priority: .p1),
    .init(title: "Flexible", priority: .p2, plannedDate: day),
    .init(title: "Deadline", priority: .p1, dueDate: day),
    .init(title: "Afternoon", priority: .p1, dueDate: prior, plannedDate: day, plannedTime: 840..<900),
    .init(title: "Morning", priority: .p3, plannedDate: day, plannedTime: 480..<510),
    .init(title: "Same start", priority: .p2, plannedDate: day, plannedTime: 480..<510),
    .init(title: "Earlier day", priority: .p3, dueDate: prior),
  ]
  for draft in drafts { _ = try await core.createTask(draft) }
  let first = await phone.taskWorkspacePage(scope: .scheduled, query: "", limit: 2)
  let offset = try #require(first.nextOffset)
  let rest = await phone.taskWorkspacePage(scope: .scheduled, query: "", limit: 4, offset: offset)
  let combined = first.appending(rest)
  #expect(combined.totalMatching == 6)
  #expect(combined.nextOffset == nil)
  #expect(combined.tasks.map(\.title) == ["Earlier day", "Same start", "Morning", "Afternoon", "Deadline", "Flexible"])
}

@MainActor
@Test
func scheduledSectionUsesTheLogicalDayAtTheYearBoundary() throws {
  let today = "2026-12-31"
  let day = try #require(LorvexDateFormatters.ymdUTC.date(from: today))
  let next = try #require(LorvexDateFormatters.ymdUTC.date(from: "2027-01-01"))
  let current = MobileAgendaHeading(scheduledDate: day, today: today)
  let tomorrow = MobileAgendaHeading(scheduledDate: next, today: today)
  #expect(current.highlighted)
  #expect(!tomorrow.highlighted)
  #expect(current.name == LorvexDayPhrase.phrase(for: day, logicalDay: today, position: .leading))
  #expect(tomorrow.name == LorvexDayPhrase.phrase(for: next, logicalDay: today, position: .leading))
  #expect(current.dateText == LorvexDateFormatters.string(day, template: "MMMd", timeZone: .gmt))
  #expect(tomorrow.dateText == LorvexDateFormatters.string(next, template: "yMMMd", timeZone: .gmt))
}
