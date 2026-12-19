import AppKit
import Foundation
import LorvexCore
import SwiftUI
import Testing

@testable import LorvexApple

/// A pick in the sidebar shows its row as selected at once and opens the
/// workspace in a later run loop turn, through the store's navigation routes.
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct SidebarPickTests {
  /// A store with its own defaults, which navigation writes to. `seeded`
  /// loads the sample day, whose lists a list row needs.
  private func makeStore(seeded: Bool = false) async throws -> (store: AppStore, cleanUp: () -> Void) {
    let suite = "LorvexAppleTests-\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suite))
    let core = seeded ? try await makeSeededInMemoryCore() : try makeInMemoryCore()
    let store = AppStore(core: core, defaults: defaults)
    if seeded { await store.refresh() }
    return (store, { defaults.removePersistentDomain(forName: suite) })
  }

  /// Polls for up to three seconds: a pick opens in a later run loop turn.
  private func waitUntil(_ condition: () -> Bool) async throws -> Bool {
    for _ in 0..<150 {
      if condition() { return true }
      try await Task.sleep(for: .milliseconds(20))
    }
    return false
  }

  /// Resumes in the run loop turn after the next commit, by which a pick made
  /// before the call has opened unless it is waiting out a held key.
  private func turnAfterCommit() async {
    await withCheckedContinuation { continuation in
      MainRunLoop.afterNextCommit { continuation.resume() }
    }
  }

  @Test("A pick is shown at once and opens after the turn")
  func showsThenOpens() async throws {
    let (store, cleanUp) = try await makeStore()
    defer { cleanUp() }
    let pick = SidebarPick(heldKeyRepeat: { nil })
    let writes = SelectionWrites(of: store)

    pick.pick(.destination(.calendar), in: store)
    #expect(pick.pending == .destination(.calendar))
    #expect(pick.row(in: store) == .destination(.calendar))
    #expect(store.selection == .today, "The turn that picks leaves the workspace as it was")

    #expect(try await waitUntil { pick.pending == nil })
    #expect(store.selection == .calendar)
    #expect(writes.count == 1)
  }

  @Test("During inspector opening the highlight follows the last pick without replacing the active split")
  func picksDuringInspectorOpening() async throws {
    let (store, cleanUp) = try await makeStore()
    defer { cleanUp() }
    let layout = MainWindowLayout()
    store.mainWindowLayout = layout
    store.selectedTaskID = "sample"
    layout.inspectorDidChange(isOpen: true)
    let pick = SidebarPick(heldKeyRepeat: { nil })
    let writes = SelectionWrites(of: store)
    pick.pick(.destination(.calendar), in: store)
    await turnAfterCommit()
    #expect(store.selection == .today)
    #expect(store.selectedTaskID == "sample")
    pick.pick(.destination(.habits), in: store)
    await turnAfterCommit()
    #expect(pick.row(in: store) == .destination(.habits))
    #expect(writes.count == 0)
    layout.workspaceSplitDidLayOut(
      .init(
        width: 1200, dividerThickness: 1, workspaceWidth: 699,
        inspectorWidth: 500, inspectorEndWidth: 500), showsTask: true)
    #expect(try await waitUntil { pick.pending == nil })
    #expect(store.selection == .habits)
    #expect(store.selectedTaskID == nil)
    #expect(writes.count == 1)
  }

  @Test("An older menu request cannot undo a newer destination while a split settles")
  func newestRequestWins() async throws {
    let (store, cleanUp) = try await makeStore()
    defer { cleanUp() }
    let layout = MainWindowLayout()
    store.mainWindowLayout = layout
    layout.inspectorDidChange(isOpen: true)
    let stale = try #require(store.inspectorNavigationWait())
    store.navigateToWorkspace(.reviews)
    store.navigateToWorkspace(.habits)
    #expect(store.selection == .today)
    #expect(await stale() == false)
    #expect(try await waitUntil { store.selection == .habits })
  }

  @Test("With nothing pending, the row shown is the store's workspace or list scope")
  func showsTheStoresRow() async throws {
    let (store, cleanUp) = try await makeStore()
    defer { cleanUp() }
    let pick = SidebarPick(heldKeyRepeat: { nil })

    #expect(pick.row(in: store) == .destination(.today))
    store.navigateToWorkspace(.memory)
    #expect(pick.row(in: store) == .destination(.memory))
    store.openTaskListScope("a-list")
    #expect(pick.row(in: store) == .listScope("a-list"))
    store.navigateToWorkspace(.tasks)
    #expect(pick.row(in: store) == .destination(.tasks))
  }

  @Test("A list row opens Tasks scoped to the list, and All Tasks clears the scope")
  func opensThroughTheStoreRoutes() async throws {
    let (store, cleanUp) = try await makeStore(seeded: true)
    defer { cleanUp() }
    let pick = SidebarPick(heldKeyRepeat: { nil })
    let list = LorvexPreviewSeedID.appleNativeList
    try #require(store.orderedLists.contains { $0.id == list })

    pick.pick(.listScope(list), in: store)
    #expect(pick.row(in: store) == .listScope(list))
    #expect(try await waitUntil { pick.pending == nil })
    #expect(store.selection == .tasks)
    #expect(store.taskWorkspaceListScopeID == list)

    store.selectedTaskID = "task-open-in-the-inspector"
    pick.pick(.destination(.tasks), in: store)
    #expect(try await waitUntil { pick.pending == nil })
    #expect(store.selection == .tasks)
    #expect(store.taskWorkspaceListScopeID == nil)
    #expect(store.selectedTaskID == nil, "Navigating dismisses the task the inspector held")
  }

  @Test("A list that is gone when its pick opens is not opened")
  func skipsAListThatIsGone() async throws {
    let (store, cleanUp) = try await makeStore(seeded: true)
    defer { cleanUp() }
    let pick = SidebarPick(heldKeyRepeat: { nil })

    pick.pick(.listScope("a-list-deleted-since"), in: store)
    #expect(try await waitUntil { pick.pending == nil })
    #expect(store.selection == .today)
    #expect(store.taskWorkspaceListScopeID == nil)
  }

  @Test("Two picks in one turn open only the second")
  func opensOnlyTheLastPick() async throws {
    let (store, cleanUp) = try await makeStore()
    defer { cleanUp() }
    let pick = SidebarPick(heldKeyRepeat: { nil })
    let writes = SelectionWrites(of: store)

    pick.pick(.destination(.calendar), in: store)
    pick.pick(.destination(.habits), in: store)
    #expect(pick.pending == .destination(.habits))

    #expect(try await waitUntil { pick.pending == nil })
    await turnAfterCommit()
    #expect(store.selection == .habits)
    #expect(writes.count == 1)
  }

  @Test("A pick opens after the store navigated elsewhere in between")
  func opensAfterAnotherNavigation() async throws {
    let (store, cleanUp) = try await makeStore()
    defer { cleanUp() }
    let pick = SidebarPick(heldKeyRepeat: { nil })

    pick.pick(.destination(.calendar), in: store)
    store.navigateToWorkspace(.reviews)

    #expect(try await waitUntil { pick.pending == nil })
    #expect(store.selection == .calendar)
  }

  @Test("While a key repeats, the picks wait two intervals and only the last one opens")
  func waitsOutAHeldKey() async throws {
    let (store, cleanUp) = try await makeStore()
    defer { cleanUp() }
    let gate = Gate()
    let pick = SidebarPick(heldKeyRepeat: { .milliseconds(90) }, wait: { await gate.pass(after: $0) })
    let writes = SelectionWrites(of: store)

    pick.pick(.destination(.calendar), in: store)
    pick.pick(.destination(.tasks), in: store)
    pick.pick(.destination(.reviews), in: store)
    await turnAfterCommit()
    #expect(pick.pending == .destination(.reviews), "A pick made without a held key has opened by now")
    #expect(writes.count == 0)

    #expect(try await waitUntil { gate.waits.count == 3 })
    #expect(gate.waits == Array(repeating: .milliseconds(180), count: 3))
    gate.open()
    #expect(try await waitUntil { pick.pending == nil })
    await turnAfterCommit()
    #expect(store.selection == .reviews)
    #expect(writes.count == 1)
  }

  @Test("A press during a held key's wait opens at once, and the wait opens nothing more")
  func aPressEndsTheWait() async throws {
    let (store, cleanUp) = try await makeStore()
    defer { cleanUp() }
    let gate = Gate()
    let keys = Keys()
    let pick = SidebarPick(
      heldKeyRepeat: { keys.isRepeating ? .milliseconds(90) : nil }, wait: { await gate.pass(after: $0) })
    let writes = SelectionWrites(of: store)

    keys.isRepeating = true
    pick.pick(.destination(.calendar), in: store)
    keys.isRepeating = false
    pick.pick(.destination(.habits), in: store)

    #expect(try await waitUntil { pick.pending == nil })
    #expect(store.selection == .habits)
    gate.open()
    await turnAfterCommit()
    await turnAfterCommit()
    #expect(store.selection == .habits)
    #expect(writes.count == 1)
  }

  @Test("A key that repeats slowly opens each row as a press does")
  func opensEachRowOfASlowRepeat() async throws {
    let (store, cleanUp) = try await makeStore()
    defer { cleanUp() }
    let gate = Gate()
    let pick = SidebarPick(heldKeyRepeat: { .milliseconds(400) }, wait: { await gate.pass(after: $0) })

    pick.pick(.destination(.calendar), in: store)
    #expect(try await waitUntil { pick.pending == nil })
    #expect(store.selection == .calendar)
    #expect(gate.waits.isEmpty)
  }

  @Test("Selecting a row in the sidebar's list picks it: the row stays selected and the workspace follows")
  func theListPicksItsRows() async throws {
    let (store, cleanUp) = try await makeStore(seeded: true)
    defer { cleanUp() }
    let host = NSHostingView(rootView: SidebarView(store: store))
    let panel = NSPanel(
      contentRect: NSRect(x: 0, y: 0, width: 260, height: 640),
      styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    panel.contentView = host
    defer { panel.contentView = nil }

    let destinations = try #require(SidebarSelection.sidebarGroups.first?.items)
    let calendar = try #require(destinations.firstIndex(of: .calendar))
    // The list shows Today selected once it is built; its row number tells
    // how many rows the list puts ahead of the destinations.
    var list: NSTableView?
    #expect(
      try await waitUntil {
        host.layoutSubtreeIfNeeded()
        list = Self.firstTable(in: host)
        return (list?.selectedRow ?? -1) >= 0 && (list?.numberOfRows ?? 0) > destinations.count
      })
    let table = try #require(list)
    let row = table.selectedRow + calendar

    table.selectRowIndexes([row], byExtendingSelection: false)
    #expect(store.selection == .today, "The list's selection does not navigate in the same turn")
    host.layoutSubtreeIfNeeded()
    #expect(table.selectedRow == row, "The picked row stays selected while its workspace has not opened")

    #expect(try await waitUntil { store.selection == .calendar })
    host.layoutSubtreeIfNeeded()
    #expect(table.selectedRow == row)
  }

  private static func firstTable(in view: NSView) -> NSTableView? {
    if let table = view as? NSTableView { return table }
    for subview in view.subviews {
      if let table = firstTable(in: subview) { return table }
    }
    return nil
  }

  @Test("Work for after the commit runs after what the main queue already holds")
  func afterNextCommitRunsAfterTheTurn() async throws {
    let order = Steps()
    MainRunLoop.afterNextCommit { order.taken.append("after the commit") }
    DispatchQueue.main.async { MainActor.assumeIsolated { order.taken.append("queued") } }
    order.taken.append("now")
    #expect(try await waitUntil { order.taken.count == 3 })
    #expect(order.taken == ["now", "queued", "after the commit"])
  }
}

@MainActor
private final class Steps {
  var taken: [String] = []
}

@MainActor
private final class Keys {
  var isRepeating = false
}

/// A wait that ends when the test opens it, whatever time was asked for.
@MainActor
private final class Gate {
  private(set) var waits: [Duration] = []
  private var isOpen = false
  private var waiting: [CheckedContinuation<Void, Never>] = []

  func pass(after time: Duration) async {
    waits.append(time)
    if isOpen { return }
    await withCheckedContinuation { waiting.append($0) }
  }

  func open() {
    isOpen = true
    for continuation in waiting { continuation.resume() }
    waiting = []
  }
}

/// Counts the writes that change the store's selection, each as it happens.
@MainActor
private final class SelectionWrites {
  private(set) var count = 0
  private let store: AppStore

  init(of store: AppStore) {
    self.store = store
    observe()
  }

  private func observe() {
    withObservationTracking {
      _ = store.selection
    } onChange: { [weak self] in
      // The store is written on the main actor, and this runs inside the write.
      MainActor.assumeIsolated {
        self?.count += 1
        self?.observe()
      }
    }
  }
}
