import Foundation
import LorvexCore
import Testing

@testable import LorvexApple

/// A list opened from the sidebar, the Lists catalog or the command palette is
/// read before the workspace switches to it, so its header and its rows
/// arrive in one update.
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct TaskListSwitchTests {
  private let first = LorvexPreviewSeedID.appleNativeList
  private let second = LorvexPreviewSeedID.inboxList

  /// A store on the sample day's first list, loaded, over a stub core whose
  /// list reads a test can hold. A switch never gives up waiting for its read
  /// unless the test says so.
  private func makeStore(
    preparing prepare: (any LorvexCoreServicing) async throws -> Void = { _ in }
  ) async throws -> (store: AppStore, core: StubCoreService, cleanUp: () -> Void) {
    let suite = "LorvexAppleTests-\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suite))
    let seeded = try await makeSeededInMemoryCore()
    try await prepare(seeded)
    let core = StubCoreService(preview: seeded)
    let store = AppStore(core: core, defaults: defaults)
    await store.refresh()
    store.openTaskListScope(first)
    await store.loadTaskWorkspace()
    store.taskWorkspaceStorage.listSwitchWait = { _ in try? await Task.sleep(for: .seconds(3600)) }
    return (store, core, { defaults.removePersistentDomain(forName: suite) })
  }

  /// Returns once a read reached `gate`, and fails the test if none does
  /// within 1,500 polls, so a switch that never reads fails instead of
  /// waiting for good.
  private func waitUntilHeld(_ gate: ReviewGate) async throws {
    for _ in 0..<1_500 where !(await gate.hasHeld) {
      try await Task.sleep(for: .milliseconds(10))
    }
    try #require(await gate.hasHeld, "The switch started no read")
  }

  /// Whether every open row shown belongs to `list`, and there is at least one.
  private func showsOnly(_ list: LorvexList.ID, in store: AppStore) -> Bool {
    !store.taskWorkspaceOpenTasks.isEmpty && store.taskWorkspaceOpenTasks.allSatisfy { $0.listID == list }
  }

  @Test("A refresh and Load More preserve the full list whichever read finishes first")
  func taskPagingDuringBackgroundRefresh() async throws {
    let (store, core, cleanUp) = try await makeStore { service in
      let drafts = (0..<AppStore.taskWorkspacePageLimit).map {
        TaskCreateDraft(title: "Example \($0)", listID: first)
      }
      _ = try await service.batchCreateTasks(drafts)
      _ = try await service.createTask(.init(title: "Example tail", listID: first))
    }
    defer { cleanUp() }

    for refreshFirst in [false, true] {
      try #require(store.taskWorkspaceHasMore(status: .open))
      let calls = CallCounter()
      let gate = ReviewGate()
      core.listTasksGate = {
        if await calls.next() == 1 { await gate.hold() }
      }
      let held = Task {
        if refreshFirst {
          await store.reloadTaskWorkspaceIfLoaded()
        } else {
          await store.loadMoreTaskWorkspace(status: .open)
        }
      }
      try await waitUntilHeld(gate)
      if refreshFirst {
        await store.loadMoreTaskWorkspace(status: .open)
      } else {
        await store.reloadTaskWorkspaceIfLoaded()
      }
      let last = store.taskWorkspaceOpenTasks.last?.id
      if let last { store.setTaskWorkspaceSelection([last]) }
      await gate.release()
      await held.value

      let ids = store.taskWorkspaceOpenTasks.map(\.id)
      #expect(ids.count > AppStore.taskWorkspacePageLimit)
      #expect(Set(ids).count == ids.count)
      #expect(!store.taskWorkspaceHasMore(status: .open))
      #expect(store.taskWorkspaceSelectedTaskIDs.first == last)

      store.openTaskListScope(second)
      await store.loadTaskWorkspace()
      #expect(store.taskWorkspaceStorage.extraPages.isEmpty)
      store.openTaskListScope(first)
      await store.loadTaskWorkspace()
      #expect(store.taskWorkspaceOpenTasks.count == AppStore.taskWorkspacePageLimit)
    }

    core.listTasksError = .unsupportedOperation("Injected page read failure.")
    await store.loadMoreTaskWorkspace(status: .open)
    #expect(store.taskWorkspaceStorage.extraPages.isEmpty)
    #expect(store.taskWorkspaceHasMore(status: .open))
    #expect(store.errorMessage != nil)
  }

  @Test("The window keeps the current list while the next is read, then shows its header and rows together")
  func switchesOnceTheListIsRead() async throws {
    let (store, core, cleanUp) = try await makeStore()
    defer { cleanUp() }
    try #require(showsOnly(first, in: store))
    let gate = ReviewGate()
    core.listTasksGate = { await gate.hold() }

    let switching = Task { await store.openTaskListScopeAfterReading(second) }
    try await waitUntilHeld(gate)
    #expect(store.taskWorkspaceListScopeID == first)
    #expect(store.taskWorkspaceHasLoaded)
    #expect(showsOnly(first, in: store))

    await gate.release()
    await switching.value
    #expect(store.selection == .tasks)
    #expect(store.taskWorkspaceListScopeID == second)
    #expect(store.taskWorkspaceHasLoaded)
    #expect(showsOnly(second, in: store))
  }

  @Test("A navigation while the list is read keeps the window where it went")
  func aNavigationDuringTheReadWins() async throws {
    let (store, core, cleanUp) = try await makeStore()
    defer { cleanUp() }
    let gate = ReviewGate()
    core.listTasksGate = { await gate.hold() }

    let switching = Task { await store.openTaskListScopeAfterReading(second) }
    try await waitUntilHeld(gate)
    store.navigateToWorkspace(.calendar)
    await gate.release()
    await switching.value

    #expect(store.selection == .calendar)
    #expect(store.taskWorkspaceListScopeID == first)
  }

  @Test("Of two lists opened while both are read, only the later one opens, even when the earlier read ends first")
  func theLaterSwitchWins() async throws {
    var third = ""
    let (store, core, cleanUp) = try await makeStore { seeded in
      third = try await seeded.createList(name: "Errands", description: "").id
      let errand = try await seeded.createTask(title: "Buy stamps", notes: "")
      _ = try await seeded.moveTask(id: errand.id, toListID: third)
    }
    defer { cleanUp() }
    // A section read makes four list reads; the first switch's four wait at
    // one gate, the second switch's at another.
    let calls = CallCounter()
    let earlier = ReviewGate()
    let later = ReviewGate()
    core.listTasksGate = {
      if await calls.next() <= 4 { await earlier.hold() } else { await later.hold() }
    }

    let toSecond = Task { await store.openTaskListScopeAfterReading(second) }
    for _ in 0..<1_500 where await calls.count < 4 {
      try await Task.sleep(for: .milliseconds(10))
    }
    try #require(await calls.count == 4)
    let toThird = Task { await store.openTaskListScopeAfterReading(third) }
    try await waitUntilHeld(later)
    await earlier.release()
    await toSecond.value
    #expect(store.taskWorkspaceListScopeID == first, "The earlier list never opens once a later one is asked for")

    await later.release()
    await toThird.value
    #expect(store.taskWorkspaceListScopeID == third)
    #expect(showsOnly(third, in: store))
  }

  @Test("A read that outlasts the limit switches without the rows, and its result is not used")
  func aSlowReadSwitchesWithoutTheRows() async throws {
    let (store, core, cleanUp) = try await makeStore()
    defer { cleanUp() }
    store.taskWorkspaceStorage.listSwitchWait = { _ in }
    let gate = ReviewGate()
    core.listTasksGate = { await gate.hold() }

    await store.openTaskListScopeAfterReading(second)
    #expect(store.taskWorkspaceListScopeID == second)
    #expect(!store.taskWorkspaceHasLoaded, "The workspace shows its loading row until its own load")

    await gate.release()
    for _ in 0..<5 { await Task.yield() }
    #expect(!store.taskWorkspaceHasLoaded)
    #expect(store.taskWorkspaceOpenTasks.isEmpty)
  }

  @Test("A read that fails switches without the rows")
  func aFailedReadSwitchesWithoutTheRows() async throws {
    let (store, core, cleanUp) = try await makeStore()
    defer { cleanUp() }
    core.listTasksError = .unsupportedOperation("Injected list read failure.")

    await store.openTaskListScopeAfterReading(second)
    #expect(store.taskWorkspaceListScopeID == second)
    #expect(!store.taskWorkspaceHasLoaded)
  }

  @Test("A list picked in the sidebar stays shown as selected until it opens")
  func aSidebarPickWaitsForTheRead() async throws {
    let (store, core, cleanUp) = try await makeStore()
    defer { cleanUp() }
    store.navigateToWorkspace(.today)
    let gate = ReviewGate()
    core.listTasksGate = { await gate.hold() }
    let pick = SidebarPick(heldKeyRepeat: { nil })

    pick.pick(.listScope(second), in: store)
    try await waitUntilHeld(gate)
    #expect(pick.row(in: store) == .listScope(second))
    #expect(store.selection == .today)

    await gate.release()
    for _ in 0..<150 where pick.pending != nil {
      try await Task.sleep(for: .milliseconds(20))
    }
    #expect(pick.pending == nil)
    #expect(store.selection == .tasks)
    #expect(store.taskWorkspaceListScopeID == second)
  }
}

/// Numbers the calls that reach it, from 1.
private actor CallCounter {
  private(set) var count = 0

  func next() -> Int {
    count += 1
    return count
  }
}
