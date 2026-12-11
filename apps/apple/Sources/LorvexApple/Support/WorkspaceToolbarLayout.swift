import AppKit
import LorvexCore
import SwiftUI

/// Geometry belongs to one workspace's toolbar. A retiring toolbar must not
/// observe the next workspace's measurements during AppKit's item transition.
@MainActor
@Observable
final class WorkspaceToolbarLayout {
  let workspace: SidebarSelection
  var calendarMode: Binding<CalendarPresentationMode>?
  var reviewMode: Binding<ReviewMode>?
  @ObservationIgnored var isRetired = false
  var centerOffset: CGFloat = 0
  var interactionPadding: CGFloat = 0
  var navigationWidth: CGFloat?
  @ObservationIgnored weak var ownerWindow: NSWindow?
  @ObservationIgnored var contentDidLayout: (@MainActor () -> Void)?

  init(workspace: SidebarSelection) { self.workspace = workspace }

  func retire() {
    isRetired = true
    ownerWindow = nil
    calendarMode = nil
    reviewMode = nil
    contentDidLayout = nil
  }

  // Two native arrow hit targets and their gaps (2 × 44 pt). Date text gets
  // the larger share when the current-period jump is also present.
  func dateChipWidth(showsCurrentJump: Bool) -> CGFloat? {
    navigationWidth.map { max(24, ($0 - 88) * (showsCurrentJump ? 0.65 : 1)) }
  }

  var currentJumpWidth: CGFloat? {
    navigationWidth.map { max(24, ($0 - 88) * 0.35) }
  }
}

/// One active content owner per main window. Geometry remains in that owner's
/// model; this registry publishes only owner changes to the stable window bar.
@MainActor
@Observable
final class WorkspaceToolbarContext {
  var activeLayout: WorkspaceToolbarLayout?

  func layout(for workspace: SidebarSelection) -> WorkspaceToolbarLayout? {
    guard let activeLayout, activeLayout.workspace == workspace, !activeLayout.isRetired else { return nil }
    return activeLayout
  }
}
