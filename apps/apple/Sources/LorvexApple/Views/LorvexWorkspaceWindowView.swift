import LorvexCore
import SwiftUI

struct LorvexWorkspaceWindowView: View {
  let windowID: LorvexWindowID
  let store: AppStore

  var body: some View {
    content
      .background(windowID == .taskDetail ? LorvexDesign.Palette.groupedBackground : LorvexDesign.Palette.card)
      .lorvexRefreshableWindow(windowID, store: store)
      .tint(.accentColor)
      .focusedSceneValue(\.lorvexTaskCommandContext, taskCommandContext)
      .lorvexRecurringCancelDialog(store)
      .lorvexPermanentDeleteDialog(store)
      .lorvexSnoozeDaySheet(store)
      // Standalone workspace windows present their own surface, so a failed
      // core mutation here would otherwise drop silently (rule 5). ContentView
      // and the detached task/list windows already mount this alert.
      .lorvexErrorAlert(store)
  }

  private var taskCommandContext: LorvexTaskCommandContext? {
    switch windowID {
    case .today:
      LorvexTaskCommandContext(store: store, selectionSurface: .today)
    case .tasks:
      LorvexTaskCommandContext(store: store, selectionSurface: .taskWorkspace)
    case .taskDetail:
      LorvexTaskCommandContext(store: store, selectionSurface: nil)
    case .main, .calendar, .lists, .habits, .reviews, .assistantActivity:
      nil
    }
  }

  @ViewBuilder
  private var content: some View {
    switch windowID {
    case .today:
      TodayView(store: store)
    case .tasks:
      TasksView(store: store)
        .lorvexWorkspaceSearchField(store: store, selection: .tasks)
    case .calendar:
      CalendarWorkspaceView(store: store)
    case .lists:
      ListsWorkspaceView(store: store)
    case .habits:
      HabitsWorkspaceView(store: store)
    case .reviews:
      DetachedReviewWorkspace(store: store)
    case .taskDetail:
      TaskDetailView(store: store)
    case .assistantActivity:
      AssistantActivityView(store: store)
    case .main:
      EmptyView()
    }
  }
}
