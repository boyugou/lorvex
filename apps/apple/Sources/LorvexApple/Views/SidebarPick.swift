import AppKit
import LorvexCore
import Observation

/// The row a person picked in the main window's sidebar, shown as selected at
/// once while the workspace it names opens after that frame is drawn.
///
/// Opening a workspace builds its views, which takes several frames. A pick
/// that navigated directly would be drawn together with the new workspace, so
/// the click would show nothing until then. The sidebar shows ``pending``
/// ahead of the store's own selection, and the navigation, with everything it
/// resets in the store, runs in the run loop turn after the highlight is
/// committed.
///
/// A key held down in the sidebar repeats faster than workspaces open. Its
/// first press opens its row as any press does. Each repeat after that only
/// moves the highlight, and the row the key stops on opens once the repeats
/// have stopped, so the rows passed on the way are not built.
///
/// A list opens once its first rows are read, so that its header and rows
/// appear together (`AppStore.openTaskListScopeAfterReading`); its row stays
/// shown as selected meanwhile.
///
/// A later pick replaces one that has not opened. A pick opens whatever the
/// store did in between, except that a list deleted since is not opened.
@MainActor
@Observable
final class SidebarPick {
  /// The picked row whose workspace has not opened yet.
  private(set) var pending: SidebarRowSelection?

  /// A key that repeats more slowly than this leaves each row's workspace
  /// time to open, so its repeats open their rows as presses do.
  static let slowestRepeatWaitedOut: Duration = .milliseconds(150)

  @ObservationIgnored private let heldKeyRepeat: @MainActor () -> Duration?
  @ObservationIgnored private let wait: @MainActor (Duration) async -> Void
  @ObservationIgnored private var serial = 0

  /// - Parameters:
  ///   - heldKeyRepeat: The time between two repeats while the event being
  ///     handled is a key held down and repeating, and nil otherwise.
  ///   - wait: Returns after the given time.
  init(
    heldKeyRepeat: @escaping @MainActor () -> Duration? = SidebarPick.systemHeldKeyRepeat,
    wait: @escaping @MainActor (Duration) async -> Void = { try? await Task.sleep(for: $0) }
  ) {
    self.heldKeyRepeat = heldKeyRepeat
    self.wait = wait
  }

  /// The row to show as selected: the pending pick, and otherwise the row of
  /// `store`'s workspace and list scope.
  func row(in store: AppStore) -> SidebarRowSelection {
    if let pending { return pending }
    if store.selection == .tasks, let scope = store.taskWorkspaceListScopeID {
      return .listScope(scope)
    }
    return .destination(store.selection)
  }

  /// Shows `row` as selected now and opens it in `store` afterwards.
  func pick(_ row: SidebarRowSelection, in store: AppStore) {
    pending = row
    serial += 1
    let pick = serial
    guard let interval = heldKeyRepeat(), interval <= Self.slowestRepeatWaitedOut else {
      MainRunLoop.afterNextCommit { self.open(pick, in: store) }
      return
    }
    // A repeat that has not come after two intervals is not coming.
    Task {
      await wait(interval * 2)
      open(pick, in: store)
    }
  }

  private func open(_ pick: Int, in store: AppStore) {
    guard pick == serial, let row = pending else { return }
    // Keep the highlight while the native split finishes, just as while
    // reading a list. Only the most recent pick may replace the workspace.
    if let wait = store.inspectorNavigationWait() {
      Task {
        guard pick == serial else { return }
        if await wait() {
          open(pick, in: store)
        } else if pick == serial {
          pending = nil
        }
      }
      return
    }
    switch row {
    case .destination(let destination):
      pending = nil
      store.navigateToWorkspace(destination)
    case .listScope(let id):
      let lists = store.orderedLists + store.orderedArchivedLists
      guard lists.contains(where: { $0.id == id }) else {
        pending = nil
        return
      }
      // The list opens once its rows are read; the pick stays shown as
      // selected until then, unless a later pick has replaced it.
      Task {
        await store.openTaskListScopeAfterReading(id)
        if pick == serial { pending = nil }
      }
    }
  }

  static let systemHeldKeyRepeat: @MainActor () -> Duration? = {
    guard let event = NSApp?.currentEvent, event.type == .keyDown, event.isARepeat else { return nil }
    return .seconds(NSEvent.keyRepeatInterval)
  }
}
