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
  /// The positions last measured with the inspector closed and at rest, the
  /// state every visit to the workspace starts in, since leaving a workspace
  /// clears what its inspector shows. Nil until measured so.
  @ObservationIgnored var arrivalGeometry: WorkspaceToolbarGeometry?
  /// Whether the positions were taken over from an earlier visit
  /// (``adopt(_:)``) and have not been measured on this one.
  @ObservationIgnored var holdsAdoptedGeometry = false

  init(workspace: SidebarSelection) { self.workspace = workspace }

  /// The toolbar's measured positions.
  var geometry: WorkspaceToolbarGeometry {
    WorkspaceToolbarGeometry(
      centerOffset: centerOffset, interactionPadding: interactionPadding,
      navigationWidth: navigationWidth)
  }

  /// Takes `geometry` as the toolbar's positions until they are measured again.
  func adopt(_ geometry: WorkspaceToolbarGeometry) {
    holdsAdoptedGeometry = true
    if centerOffset != geometry.centerOffset { centerOffset = geometry.centerOffset }
    if interactionPadding != geometry.interactionPadding {
      interactionPadding = geometry.interactionPadding
    }
    if navigationWidth != geometry.navigationWidth { navigationWidth = geometry.navigationWidth }
  }

  func retire() {
    isRetired = true
    ownerWindow = nil
    calendarMode = nil
    reviewMode = nil
    contentDidLayout = nil
  }
}

/// Where a workspace's toolbar items stand: the mode control's visual
/// correction and the room reserved around it, and the width left for the
/// period navigation (nil until measured).
struct WorkspaceToolbarGeometry: Equatable {
  var centerOffset: CGFloat
  var interactionPadding: CGFloat
  var navigationWidth: CGFloat?
}

/// One active content owner per main window. Geometry remains in that owner's
/// model; this registry publishes only owner changes to the stable window bar.
///
/// Each visit to a workspace builds its toolbar layout anew, and the window
/// measures its positions only after the toolbar has been laid out, so a
/// layout that started from nothing would be drawn at default positions and
/// then moved into place, visibly, on every visit. The registry keeps where
/// each workspace's toolbar last settled in this window
/// (``retire(_:)``), and a new layout starts from there
/// (``prepare(_:)``); the measurement then corrects only what changed. The
/// workspace's mode control, which the window shows for the active layout,
/// is there from the workspace's first frame for the same reason.
@MainActor
@Observable
final class WorkspaceToolbarContext {
  var activeLayout: WorkspaceToolbarLayout?
  /// The window's toolbar search field width.
  @ObservationIgnored let searchWidths = WorkspaceSearchWidthKeeper()
  @ObservationIgnored private var settledGeometry: [SidebarSelection: WorkspaceToolbarGeometry] = [:]

  /// Makes `layout` the active one as its workspace appears, so the window
  /// shows its mode control in the workspace's first frame rather than once
  /// the layout's owner registers it (``WorkspaceToolbarOwner``), a main-queue
  /// turn later. A layout whose toolbar has not been measured starts from
  /// where this window's toolbar for its workspace last settled.
  func prepare(_ layout: WorkspaceToolbarLayout) {
    guard !layout.isRetired else { return }
    if layout.navigationWidth == nil, let geometry = settledGeometry[layout.workspace] {
      layout.adopt(geometry)
    }
    if activeLayout !== layout { activeLayout = layout }
  }

  /// Retires `layout`, keeping where its toolbar settled with the inspector
  /// closed (``WorkspaceToolbarLayout/arrivalGeometry``), once measured so,
  /// for the workspace's next layout in this window.
  func retire(_ layout: WorkspaceToolbarLayout) {
    if !layout.isRetired, let geometry = layout.arrivalGeometry {
      settledGeometry[layout.workspace] = geometry
    }
    layout.retire()
  }

  func layout(for workspace: SidebarSelection) -> WorkspaceToolbarLayout? {
    guard let activeLayout, activeLayout.workspace == workspace, !activeLayout.isRetired else { return nil }
    return activeLayout
  }
}
