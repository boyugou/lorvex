import LorvexCore
import SwiftUI

struct WorkspaceView: View {
  @Bindable var store: AppStore

  var body: some View {
    // No container around the workspaces. Each one is the content of the
    // inspector's split view under an identity of its own, so the split view
    // replaces its content pane on every change of workspace. One container
    // here would keep the pane and save a tenth to a quarter of a change's
    // main-thread time, but SwiftUI then drops a change of workspace that
    // lands in the same update as a change of sidebar visibility and of
    // window width: the pane and the toolbar go on showing the workspace
    // before.
    workspace
      // The detail column needs one size anchor that does not depend on which
      // workspace is showing. The workspaces disagree about whether they claim
      // the pane — some fill it, some size to their content — so without this
      // frame the column's content size changes on every selection change and
      // the split view re-measures both columns, which reads as the sidebar
      // jumping. `topLeading` keeps a workspace that does not fill anchored
      // where an unfilled pane child already sits.
      .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
      .background(LorvexDesign.Palette.card)
  }

  @ViewBuilder
  private var workspace: some View {
    switch store.selection {
    case .today:
      TodayView(store: store)
    case .tasks:
      TasksView(store: store)
    case .lists:
      ListsWorkspaceView(store: store)
    case .calendar:
      CalendarWorkspaceView(store: store)
    case .habits:
      HabitsWorkspaceView(store: store)
    case .reviews:
      ReviewsWorkspaceView(store: store, mode: $store.mainReviewMode)
    case .memory:
      MemoryWorkspaceView(store: store)
    }
  }
}
