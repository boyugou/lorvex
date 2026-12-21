import SwiftUI

/// The grid and the unplanned tasks must both remain drop-accessible.
/// Measure the space the window actually gives Calendar, after the sidebar,
/// including in a tiled or detached window on a landscape display.
enum CalendarPlanPlacement: Equatable {
  case trailing
  case bottom(height: CGFloat)

  static func resolve(in size: CGSize, mode: CalendarPresentationMode) -> Self {
    // Allow 80 points per day, or 90 when height is plentiful, plus
    // room for the time labels. A single day can share more readily.
    // Leave the 320-point month grid and its title, or several hours
    // of the scrolling timeline, above the list.
    let dayWidth: CGFloat = size.height >= 800 ? 90 : 80
    let gridWidth: CGFloat = mode == .day ? 360 : 7 * dayWidth + 60
    let gridHeight: CGFloat = 400
    let minimumList: CGFloat = 192
    guard size.width < gridWidth + MainWindowLayoutMetrics.inspectorIdealWidth,
      size.height >= gridHeight + minimumList
    else { return .trailing }
    return .bottom(height: min(320, max(minimumList, (size.height / 4).rounded())))
  }

  var isBottom: Bool {
    if case .bottom = self { return true }
    return false
  }

  var layout: AnyLayout {
    isBottom ? AnyLayout(VStackLayout(spacing: 0)) : AnyLayout(HStackLayout(spacing: 0))
  }

  func panelSize(visible: Bool) -> (width: CGFloat?, height: CGFloat?) {
    switch self {
    case .trailing: (visible ? MainWindowLayoutMetrics.inspectorIdealWidth : 0, nil)
    case .bottom(let height): (nil, visible ? height : 0)
    }
  }
}

extension MainWindowLayout.WorkspaceWidths {
  /// An event inspector can slide over the unplanned tasks without
  /// disturbing the grid only if they occupy the same trailing column.
  func coversPlanRail(height: CGFloat, mode: CalendarPresentationMode) -> Bool {
    let size = CGSize(width: withoutInspector, height: height)
    let plan = CalendarPlanPlacement.resolve(in: size, mode: mode)
    guard let railWidth = plan.panelSize(visible: true).width else { return false }
    // A conventional split reserves one point for its divider.
    return abs(withoutInspector - besideInspector - railWidth) <= 1
  }
}
