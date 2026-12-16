import Foundation
import LorvexCore
import Testing

@testable import LorvexMobile

/// Secondary workspaces (Memory, Settings) push a typed `.workspace` route onto
/// the hosting tab's stack.
@MainActor
@Test
func mobileStorePushesSecondaryWorkspacesOntoHostTabs() async throws {
  let store = MobileStore(core: try await makeSeededInMemoryCore(), todayString: { "2026-05-23" })

  store.openWorkspaceDestination(.memory)
  #expect(store.selectedTab == .tasks)
  #expect(store.tasksRoutePath == [.workspace(.memory)])

  store.openWorkspaceDestination(.settings)
  #expect(store.selectedTab == .today)
  #expect(store.routePath == [.workspace(.settings)])
  #expect(store.tasksRoutePath == [.workspace(.memory)])
}

@MainActor
@Test
func mobileStoreMemoryDeepLinkOpensTheWorkspaceNotJustTheTasksHome() async throws {
  let store = MobileStore(core: try await makeSeededInMemoryCore(), todayString: { "2026-05-23" })

  store.applyRouteNavigation(.destination(.memory))
  #expect(store.selectedTab == .tasks)
  #expect(store.tasksRoutePath == [.workspace(.memory)])

  store.applyRouteNavigation(.destination(.lists))
  #expect(store.selectedTab == .tasks)
  #expect(store.tasksRoutePath.isEmpty)
}

@MainActor
@Test
func mobileCalendarLinkPreservesListAndItsCaptureDestination() async throws {
  let store = MobileStore(core: try await makeSeededInMemoryCore(), todayString: { "2026-05-23" })
  await store.refresh()
  let list = try #require(store.lists?.lists.first { !$0.isInbox && !$0.isArchived })
  store.openNavigationTarget(MobileNavigationTarget(route: .list(list.id)))
  store.routePath = [.workspace(.settings)]
  store.calendarRoutePath = [.task("previous")]
  store.reviewRoutePath = [.task("reviewed")]

  store.openDeepLink(LorvexDeepLinkContract.calendarURL(day: "2026-05-22"))
  #expect(store.selectedTab == .calendar)
  #expect(store.calendarPendingDayKey == "2026-05-22")
  #expect(store.calendarRoutePath.isEmpty)
  #expect(store.routePath == [.workspace(.settings)])
  #expect(store.reviewRoutePath == [.task("reviewed")])
  #expect(store.tasksRoutePath == [.tasksScope(.list(list.id))])

  store.openPrimaryShortcutTab(.tasks)
  store.openCaptureFromCurrentScope()
  #expect(store.captureDraft.defaultListID == list.id)
}

@MainActor
@Test
func mobileTargetReplacesOnlyItsOwnStackEvenForRootShortcuts() async throws {
  let store = MobileStore(core: try await makeSeededInMemoryCore(), todayString: { "2026-05-23" })
  store.openWorkspaceDestination(.memory)
  store.openNavigationTarget(MobileNavigationTarget(route: .task("one")))
  #expect(store.tasksRoutePath == [.workspace(.memory)])
  #expect(store.selectedTaskID == "one")

  store.openNavigationTarget(MobileNavigationTarget(route: .habit("read")))
  #expect(store.routePath == [.task("one")])
  #expect(store.selectedHabitID == "read")
  #expect(store.tasksRoutePath == [.workspace(.habits), .habit("read")])

  store.performQuickAction(.openToday)
  #expect(store.selectedTab == .today)
  #expect(store.routePath.isEmpty)
  #expect(store.tasksRoutePath == [.workspace(.habits), .habit("read")])
}
