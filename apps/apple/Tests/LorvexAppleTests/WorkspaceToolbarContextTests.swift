import LorvexCore
import Testing

@testable import LorvexApple

/// A workspace's toolbar layout is built anew on each visit; the window's
/// registry starts it from where the toolbar last settled, so the toolbar is
/// not drawn at default positions and moved into place on every visit.
@MainActor
struct WorkspaceToolbarContextTests {
  private func measured(_ workspace: SidebarSelection) -> WorkspaceToolbarLayout {
    let layout = WorkspaceToolbarLayout(workspace: workspace)
    layout.centerOffset = -6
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
    #expect(reviews.centerOffset == 0)

    let remeasured = WorkspaceToolbarLayout(workspace: .calendar)
    remeasured.navigationWidth = 280
    context.prepare(remeasured)
    #expect(remeasured.navigationWidth == 280)
    #expect(remeasured.centerOffset == 0)
  }

  @Test("The positions kept are the ones measured with the inspector closed")
  func theKeptPositionsAreTheInspectorClosedOnes() {
    let context = WorkspaceToolbarContext()
    let layout = measured(.calendar)
    let closed = layout.geometry
    layout.navigationWidth = 220
    layout.centerOffset = -3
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
