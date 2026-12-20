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
  var interactionPadding: CGFloat = 0
  var navigationWidth: CGFloat?
  @ObservationIgnored weak var context: WorkspaceToolbarContext?
  @ObservationIgnored weak var ownerWindow: NSWindow?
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
      interactionPadding: interactionPadding,
      navigationWidth: navigationWidth)
  }

  /// Takes `geometry` as the toolbar's positions until they are measured again.
  func adopt(_ geometry: WorkspaceToolbarGeometry) {
    holdsAdoptedGeometry = true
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
    context = nil
  }
}

/// Room reserved around the mode control and for period navigation.
/// The visual offset belongs to the live toolbar item, never a prior visit.
struct WorkspaceToolbarGeometry: Equatable {
  var interactionPadding: CGFloat
  var navigationWidth: CGFloat?
}

/// One active content owner per main window. Geometry remains in that owner's
/// model; this registry publishes only owner changes to the stable window bar.
///
/// Size each visit from the window's current split and the localized
/// control. Keep the last closed positions as a fallback while the window
/// has no usable measurement.
@MainActor
@Observable
final class WorkspaceToolbarContext {
  var activeLayout: WorkspaceToolbarLayout?
  /// The window's toolbar search field width.
  @ObservationIgnored let searchWidths = WorkspaceSearchWidthKeeper()
  @ObservationIgnored private var settledGeometry: [SidebarSelection: WorkspaceToolbarGeometry] = [:]

  @ObservationIgnored weak var boundary: WorkspaceToolbarBoundary.BoundaryView?
  /// Width taken by window controls left of the workspace with no sidebar.
  @ObservationIgnored var leadingChrome: CGFloat?
  @ObservationIgnored private var measuredWidths: [SidebarSelection: CGFloat] = [:]

  /// Measure each localized control just once per window. Its labels reserve
  /// their emphasized width regardless of the selected segment.
  func modeWidth(for workspace: SidebarSelection) -> CGFloat? {
    if let width = measuredWidths[workspace] { return width }
    let proposal = CGSize(width: 1000, height: 80)
    let width: CGFloat
    switch workspace {
    case .calendar:
      width =
        NSHostingController(rootView: CalendarModePicker(mode: .constant(.week)))
        .sizeThatFits(in: proposal).width
    case .reviews:
      width =
        NSHostingController(rootView: ReviewModePicker(mode: .constant(.daily)))
        .sizeThatFits(in: proposal).width
    default: return nil
    }
    measuredWidths[workspace] = width
    return width
  }

  /// AppKit can temporarily compress the hosted control as it installs
  /// the search field. Keep that compression out of the neighbours' sizes.
  func reservedControlWidth(_ width: CGFloat, for workspace: SidebarSelection) -> CGFloat {
    max(width, measuredWidths[workspace] ?? 0)
  }

  func arrivalSizing(for workspace: SidebarSelection) -> WorkspaceToolbarSizing? {
    guard let layout = boundary?.layoutState, let width = layout.detailAreaWidth,
      let chrome = (layout.isSidebarVisible || layout.sidebarHiddenForInspector)
        ? 0 : (boundary?.liveChromeWidth ?? leadingChrome),
      width > chrome, let mode = modeWidth(for: workspace)
    else { return nil }
    let reserve = WorkspaceToolbarSizing.chromeReservation(chrome)
    let available = width - reserve
    let padding = min(
      WorkspaceToolbarSizing.paddingLimit(for: available, controlWidth: mode),
      LorvexDesign.Spacing.s + reserve / 2)
    return WorkspaceToolbarSizing(
      workspaceWidth: available, controlWidth: mode,
      padding: padding, leadingReserve: padding - LorvexDesign.Spacing.s)
  }

  /// Makes `layout` the active one as its workspace appears, so the window
  /// shows its mode control in the workspace's first frame rather than once
  /// the layout's owner registers it (``WorkspaceToolbarOwner``), a main-queue
  /// turn later. Use the same budget as the native search item.
  func prepare(_ layout: WorkspaceToolbarLayout) {
    guard !layout.isRetired else { return }
    layout.context = self
    if layout.navigationWidth == nil {
      if let sizing = arrivalSizing(for: layout.workspace) {
        layout.adopt(
          WorkspaceToolbarGeometry(
            interactionPadding: sizing.padding,
            navigationWidth: sizing.navigationWidth))
        searchWidths.prepare(layout.workspace, width: sizing.searchLimit(for: layout.workspace))
      } else if let geometry = settledGeometry[layout.workspace] {
        layout.adopt(geometry)
      }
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

/// Both halves of the toolbar reserve the same room for the mode control.
/// Use this calculation before installation and throughout live resizing.
struct WorkspaceToolbarSizing {
  let workspaceWidth: CGFloat
  let controlWidth: CGFloat
  let padding: CGFloat
  let leadingReserve: CGFloat

  /// The sidebar toggle expands slightly as AppKit installs more items
  /// (136 to 140 pt including window controls on a narrow Mac window).
  /// Reserve complete pairs of insets for sizing. Visual centering still
  /// follows the exact edge of the button.
  static func chromeReservation(_ width: CGFloat) -> CGFloat {
    let step = 2 * LorvexDesign.Spacing.s
    return (width / step).rounded(.up) * step
  }

  /// Leave space for the two 40 pt actions, collapsed search and its gap.
  /// In a narrow split, the remaining inset must still let the control move
  /// half the width of the traffic lights and sidebar toggle.
  static func paddingLimit(for width: CGFloat, controlWidth: CGFloat) -> CGFloat {
    let trailing = 2 * 40 + 36 + LorvexDesign.Spacing.s
    return max(64, ((width - controlWidth - trailing) / 2).rounded(.down))
  }

  private var side: CGFloat { (workspaceWidth - controlWidth) / 2 - padding }

  var navigationWidth: CGFloat {
    max(0, side - leadingReserve - LorvexDesign.Spacing.m).rounded(.down)
  }

  func searchLimit(for workspace: SidebarSelection, measuredActions: CGFloat = 0) -> CGFloat {
    // Calendar has two icon actions. Give each a stable slot even when
    // AppKit initially reports only its image size.
    let actions: CGFloat = workspace == .calendar ? 2 : 0
    // With no intervening action buttons, AppKit still needs a gap
    // on either side of search. Letting Review consume that last inset
    // can collapse the field to an icon during toolbar installation.
    let gaps = 4 * LorvexDesign.Spacing.s
    let reserve = max(measuredActions, actions * 40) + gaps
    return max(0, side - reserve).rounded(.down)
  }
}
