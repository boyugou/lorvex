import Foundation
import LorvexCore
import LorvexWidgetKitSupport
import Testing

@testable import LorvexMobile
@testable import LorvexWidgetExtension

@Suite("Today widget configuration")
struct TodayWidgetConfigurationTests {
  @Test("configuration intent defaults to every list")
  func configurationDefaultsToEveryList() {
    let intent = LorvexTodayWidgetConfigurationIntent()

    #expect(intent.list == nil)
  }

  @Test("widget list entities default to identifier fallback")
  func widgetListEntityQueryDefaultsToIdentifierFallback() async throws {
    let entities = try await LorvexWidgetListEntityQuery().entities(for: [
      LorvexPreviewSeedID.appleNativeList
    ])

    #expect(entities == [LorvexWidgetListEntity(id: LorvexPreviewSeedID.appleNativeList)])
  }

  private static let work = WidgetSnapshot.TodayTask(
    id: "work-task", title: "Work", status: "open", dueDate: nil,
    priority: 1, listID: "work", estimatedMinutes: nil)
  private static let home = WidgetSnapshot.TodayTask(
    id: "home-task", title: "Home", status: "open", dueDate: nil,
    priority: 2, listID: "home", estimatedMinutes: nil)
  private static let snapshot = WidgetSnapshot(
    generatedAt: "2026-05-30T12:00:00Z",
    timezone: "UTC",
    stats: .init(todayCount: 2, overdueCount: 1, dueTodayCount: 1),
    briefing: "Do Work, then Home.",
    tasks: [work, home],
    lists: [.init(id: "work", name: "Work", icon: nil), .init(id: "home", name: "Home", icon: nil)],
    listStats: [
      .init(id: "work", stats: .init(todayCount: 1, overdueCount: 0, dueTodayCount: 1))
    ])

  @Test("list scoping keeps the list's tasks and counts and drops the day's briefing")
  func listScopingClearsGlobalBriefing() {
    let scoped = Self.snapshot.scoped(toList: "work")

    #expect(scoped.tasks.map(\.id) == ["work-task"])
    #expect(scoped.stats.todayCount == 1)
    #expect(scoped.stats.dueTodayCount == 1)
    #expect(scoped.briefing == nil, "the briefing speaks about the whole day, hidden tasks included")
    #expect(scoped.scopeList?.name == "Work")
    #expect(Self.snapshot.scoped(toList: nil) == Self.snapshot)
    #expect(
      Self.snapshot.scoped(toList: "deleted") == Self.snapshot,
      "titled Today, the widget must not say that nothing is left")
  }

  private func render(_ snapshot: WidgetSnapshot, _ family: WidgetFamilyKind) -> WidgetRenderModel {
    let now = Date(timeIntervalSince1970: 1_780_142_400)
    return WidgetRenderModelBuilder().model(
      entry: WidgetTimelineEntry(
        date: now, state: .snapshot(snapshot, freshness: .fresh(ageSeconds: 0)),
        refreshAfter: now.addingTimeInterval(1800)),
      family: family, statusText: "Updated now")
  }

  @Test("the widget opens the list it names and each row keeps its own task link")
  func listScopedWidgetLinks() {
    let work = Self.snapshot.scoped(toList: "work")
    for family: WidgetFamilyKind in [
      .systemSmall, .systemMedium, .systemLarge, .accessoryInline, .accessoryRectangular,
      .accessoryCircular,
    ] {
      let model = render(work, family)
      #expect(model.headline == "Work")
      #expect(model.urlString == LorvexDeepLinkContract.listURL("work").absoluteString)
    }
    let row = render(work, .systemMedium).taskRows.first
    #expect(row?.urlString == LorvexDeepLinkContract.taskURLString("work-task"))
    for snapshot in [Self.snapshot, Self.snapshot.scoped(toList: "gone")] {
      let model = render(snapshot, .systemMedium)
      #expect(model.headline == "Today")
      #expect(model.urlString == LorvexDeepLinkContract.destinationURLString(.today))
    }
  }

  @Test("an inline lead opens the task while the larger widget background opens its list")
  func listScopedLeadLinks() {
    let id = "work / #1"
    let snapshot = WidgetSnapshot(
      generatedAt: Self.snapshot.generatedAt, timezone: "UTC",
      stats: .init(todayCount: 1, overdueCount: 0, dueTodayCount: 0),
      briefing: nil,
      tasks: [
        .init(
          id: "lead", title: "Write", status: "in_progress", dueDate: nil,
          priority: 1, listID: id, estimatedMinutes: nil)
      ], lists: [.init(id: id, name: "Writing", icon: nil)]
    ).scoped(toList: id)
    let task = LorvexDeepLinkContract.taskURLString("lead")
    #expect(render(snapshot, .accessoryInline).urlString == task)
    for family: WidgetFamilyKind in [.systemSmall, .systemMedium, .systemLarge, .accessoryRectangular] {
      let model = render(snapshot, family)
      #expect(model.lead?.urlString == task)
      #expect(model.urlString == LorvexDeepLinkContract.listURL(id).absoluteString)
    }
  }

  @MainActor
  @Test("capture after opening an empty list widget saves to that list by default")
  func captureFromEmptyListWidget() async throws {
    let store = MobileStore(core: try await makeSeededInMemoryCore(), todayString: { "2026-05-23" })
    await store.refresh()
    let list = try #require(store.lists?.lists.first { !$0.isInbox && !$0.isArchived })
    let snapshot = WidgetSnapshot(
      generatedAt: Self.snapshot.generatedAt, timezone: "UTC",
      stats: .init(todayCount: 0, overdueCount: 0, dueTodayCount: 0),
      briefing: nil, tasks: [], lists: [.init(id: list.id, name: list.name, icon: nil)]
    ).scoped(toList: list.id)
    let model = render(snapshot, .systemSmall)
    #expect(model.state == .empty)
    let link = try #require(model.urlString)
    store.openDeepLink(try #require(URL(string: link)))
    #expect(store.selectedTab == .tasks)
    #expect(store.tasksRoutePath == [.tasksScope(.list(list.id))])
    store.openCaptureFromCurrentScope()
    #expect(store.captureDraft.defaultListID == list.id)
  }

  @Test("a list without stored counts falls back to counting its tasks")
  func listScopingCountsTasksWithoutStoredStats() {
    let scoped = Self.snapshot.scoped(toList: "home")

    #expect(scoped.tasks.map(\.id) == ["home-task"])
    #expect(scoped.stats.todayCount == 1)
    #expect(scoped.stats.overdueCount == 0)
  }
}
