import Foundation
import LorvexCore
import SwiftUI

extension AppStore {
  enum Key {
    static let selection = "navigation.selection"
    static let taskWorkspaceListScopeID = "navigation.taskWorkspaceListScopeID"
    static let selectedTaskID = "navigation.selectedTaskID"
    static let todayDoneCollapsed = "today.done.collapsed"
  }

  /// A native split can report its final width before AppKit releases its
  /// temporary constraints. Replacing the workspace in that interval can
  /// detach their view and crash the window. Allow two layout checks after
  /// the last frame. A window at rest takes the synchronous path.
  private var inspectorTransitionPending: Bool {
    guard let layout = mainWindowLayout else { return false }
    // An overlay split can keep reporting the entire window width after
    // dismissal. Its geometry timer may still be running, but a cleared
    // selection and an absent pane have no constraints left to detach.
    if !isMainInspectorOpen,
      layout.inspectorRestsClosed
        || (layout.inspectorIsLeaving && layout.readWorkspaceSplit?()?.layout.inspectorWidth == nil)
    {
      return false
    }
    if layout.inspectorIsLeaving || (!layout.inspectorStandsOpen && !layout.inspectorRestsClosed) { return true }
    guard let ended = layout.slideEndedAt else { return false }
    return ended.duration(to: .now) < MainWindowLayout.inspectorCheckInterval * 2
  }

  /// Menu and palette requests share the sidebar's protection. Discard a
  /// delayed request if another navigation or list read superseded it.
  /// Reserve the request synchronously so creation order wins even if two
  /// waiting tasks start in reverse order. No task is needed at rest.
  func inspectorNavigationWait() -> (@MainActor () async -> Bool)? {
    guard inspectorTransitionPending else { return nil }
    let navigation = taskWorkspaceStorage.navigationCount
    taskWorkspaceStorage.listSwitchRequest &+= 1
    let request = taskWorkspaceStorage.listSwitchRequest
    return { [self] in
      while navigation == taskWorkspaceStorage.navigationCount,
        request == taskWorkspaceStorage.listSwitchRequest, !Task.isCancelled
      {
        if !inspectorTransitionPending { return true }
        do { try await Task.sleep(for: MainWindowLayout.inspectorCheckInterval) } catch { return false }
      }
      return false
    }
  }

  /// User-initiated workspace navigation from the sidebar, the Navigate menu, or
  /// the command palette. Dismisses any selected task first so the detail
  /// inspector never carries a selection from the previous workspace into one
  /// where it doesn't belong — a task opened in Tasks must not linger over the
  /// Lists catalog. Programmatic "reveal this task" flows set `selection`
  /// directly, pairing it with a fresh `selectedTaskID`, and deliberately skip
  /// this path.
  func navigateToWorkspace(_ destination: SidebarSelection) {
    if let wait = inspectorNavigationWait() {
      Task {
        guard await wait() else { return }
        navigateToWorkspace(destination)
      }
      return
    }
    navigateWithoutInspectorSlide {
      selectedTaskID = nil
      if destination == .tasks || destination == .lists {
        setTaskWorkspaceListScope(nil)
      }
      selection = destination
    }
  }

  /// Opens the Tasks workspace scoped to the list `id`, from the sidebar's list
  /// rows, the Lists catalog, or the command palette. Dismisses any selected
  /// task first, since the list it belonged to may not be the one opening.
  func openTaskListScope(_ id: LorvexList.ID) {
    navigateWithoutInspectorSlide {
      selectedTaskID = nil
      setTaskWorkspaceListScope(id)
      selection = .tasks
    }
  }

  /// Clear a standing inspector together with the page that owned it.
  /// Changing animation policy in the middle of a native transition can
  /// detach AppKit's split pane while it still has constraints to release.
  /// Leave an in-flight slide under the layout's normal coordination.
  private func navigateWithoutInspectorSlide(_ navigate: () -> Void) {
    guard isMainInspectorOpen, mainWindowLayout?.inspectorStandsOpen == true,
      mainWindowLayout?.inspectorIsLeaving == false
    else { return navigate() }
    var transaction = Transaction()
    transaction.disablesAnimations = true
    withTransaction(transaction, navigate)
  }

  /// An archived list can still be opened from the sidebar. Only a successful
  /// read of both catalogs can establish that a previously opened list is gone.
  func reconcileTaskWorkspaceListScope(
    _ scopeAtRead: LorvexList.ID?, active: ListCatalogSnapshot?, archived: ListCatalogSnapshot?
  ) {
    guard let scopeAtRead, taskWorkspaceListScopeID == scopeAtRead, let active, let archived,
      !active.lists.contains(where: { $0.id == scopeAtRead }),
      !archived.lists.contains(where: { $0.id == scopeAtRead })
    else { return }
    setTaskWorkspaceListScope(nil)
  }

  /// Sidebar destinations whose UI actually consumes `selectedTaskID`. Other
  /// destinations clear it on switch so the detail pane and toolbar actions
  /// don't show stale state.
  static func selectionUsesSelectedTaskID(_ selection: SidebarSelection) -> Bool {
    switch selection {
    case .today, .tasks, .lists: true
    // These surfaces don't consume `selectedTaskID`, so a stray selection
    // clears the task rather than carrying an inspector into them.
    case .calendar, .habits, .reviews, .memory:
      false
    }
  }

  func persistSelectedTaskID() {
    if let selectedTaskID {
      defaults.set(selectedTaskID, forKey: AppStore.Key.selectedTaskID)
    } else {
      defaults.removeObject(forKey: AppStore.Key.selectedTaskID)
    }
  }

  /// Restores the sidebar selection and selected-task id persisted in
  /// `defaults` on the previous launch; missing entries leave the in-memory
  /// defaults intact. The app bootstrap calls this once on the store it builds
  /// for the main window. Every other store (a preview, a detached window, a
  /// snapshot dump, a test) starts on Today with no selection: it still
  /// persists its own navigation into whichever defaults it was given, and a
  /// store restoring from the standard defaults would take over the selection
  /// another store in the same process last wrote there.
  func restorePersistedLaunchState() {
    if let rawSelection = defaults.string(forKey: Key.selection),
      let restoredSelection = SidebarSelection.matching(rawSelection),
      // Don't restore a selection the Mac has no surface for — fall through to
      // the in-memory default.
      SidebarSelection.mainNavigationItems.contains(restoredSelection)
    {
      selection = restoredSelection
    }
    let scope = selection == .tasks ? defaults.string(forKey: Key.taskWorkspaceListScopeID) : nil
    setTaskWorkspaceListScope(scope)
    if Self.selectionUsesSelectedTaskID(selection) {
      selectedTaskID = defaults.string(forKey: Key.selectedTaskID)
    } else {
      selectedTaskID = nil
      defaults.removeObject(forKey: Key.selectedTaskID)
    }
  }
}
