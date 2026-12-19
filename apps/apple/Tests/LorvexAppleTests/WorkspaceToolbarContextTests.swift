import AppKit
import LorvexCore
import Testing

@testable import LorvexApple

/// A workspace's toolbar layout is built anew on each visit; the window's
/// registry starts it from where the toolbar last settled, so the toolbar is
/// not drawn at default positions and moved into place on every visit.
@MainActor
struct WorkspaceToolbarContextTests {
  @Test("First visit reserves the mode, its hit area and Calendar's actions before search")
  func firstVisitAndResize() throws {
    let context = WorkspaceToolbarContext()
    let window = MainWindowLayout()
    window.windowWidth = 1200
    window.sidebarWidth = 240
    let boundary = WorkspaceToolbarBoundary.BoundaryView()
    boundary.layoutState = window
    context.boundary = boundary
    let calendar = WorkspaceToolbarLayout(workspace: .calendar)
    context.prepare(calendar)
    let initial = try #require(calendar.navigationWidth)
    let budget = try #require(context.arrivalSizing(for: .calendar))
    #expect(initial == budget.navigationWidth)
    #expect(budget.searchLimit(for: .calendar) < budget.searchLimit(for: .reviews))
    calendar.arrivalGeometry = calendar.geometry
    context.retire(calendar)

    window.windowWidth = 1000
    let next = WorkspaceToolbarLayout(workspace: .calendar)
    context.prepare(next)
    let resized = try #require(next.navigationWidth)
    let lostWidth = initial - resized
    #expect(lostWidth == 100)
    #expect(calendar.navigationWidth == initial)
  }

  @Test("Review leaves room for the native field at the narrow window edge")
  func reviewSearchFitsWithoutNativeCompression() {
    let budget = WorkspaceToolbarSizing(
      workspaceWidth: 866 - 232, controlWidth: 111,
      padding: LorvexDesign.Spacing.s, leadingReserve: 0)
    // The window measured 226.5 pt for a settled search field. Asking
    // for 237 pt sometimes drew a 36 pt icon on return from the inspector.
    let width = budget.searchLimit(for: .reviews)
    #expect(width <= 226.5)
    #expect(width >= 200)
    #expect(budget.searchLimit(for: .calendar) == width - 80)
  }

  private func measured(_ workspace: SidebarSelection) -> WorkspaceToolbarLayout {
    let layout = WorkspaceToolbarLayout(workspace: workspace)
    layout.interactionPadding = 8
    layout.navigationWidth = 312
    layout.arrivalGeometry = layout.geometry
    return layout
  }

  @Test("A workspace opened again starts its toolbar where it last settled")
  func aReturnStartsWhereTheToolbarSettled() {
    let context = WorkspaceToolbarContext()
    let first = measured(.calendar)
    context.retire(first)
    #expect(first.isRetired)

    let next = WorkspaceToolbarLayout(workspace: .calendar)
    context.prepare(next)

    #expect(next.geometry == first.geometry)
    // The window shows its mode control from this frame on.
    #expect(context.layout(for: .calendar) === next)
  }

  @Test("Another workspace, or a layout already measured, keeps its own positions")
  func otherLayoutsKeepTheirPositions() {
    let context = WorkspaceToolbarContext()
    context.retire(measured(.calendar))

    let reviews = WorkspaceToolbarLayout(workspace: .reviews)
    context.prepare(reviews)
    #expect(reviews.navigationWidth == nil)

    let remeasured = WorkspaceToolbarLayout(workspace: .calendar)
    remeasured.navigationWidth = 280
    context.prepare(remeasured)
    #expect(remeasured.navigationWidth == 280)
  }

  @Test("The positions kept are the ones measured with the inspector closed")
  func theKeptPositionsAreTheInspectorClosedOnes() {
    let context = WorkspaceToolbarContext()
    let layout = measured(.calendar)
    let closed = layout.geometry
    layout.navigationWidth = 220
    context.retire(layout)

    let next = WorkspaceToolbarLayout(workspace: .calendar)
    context.prepare(next)

    #expect(next.geometry == closed)
    #expect(next.holdsAdoptedGeometry)
  }

  @Test("A layout retired before it was measured leaves the last settled positions")
  func anUnmeasuredLayoutLeavesTheSettledPositions() {
    let context = WorkspaceToolbarContext()
    let settled = measured(.calendar)
    context.retire(settled)
    context.retire(WorkspaceToolbarLayout(workspace: .calendar))

    let next = WorkspaceToolbarLayout(workspace: .calendar)
    context.prepare(next)

    #expect(next.geometry == settled.geometry)
  }
}
