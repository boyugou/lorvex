import LorvexCore
import SwiftUI

/// The window owns principal items, just as it owns search. Workspaces supply
/// bindings through their live content owner rather than owning retiring copies
/// of the same native toolbar identifier during navigation transitions.
struct WorkspaceModeToolbar: ToolbarContent {
  let store: AppStore
  let context: WorkspaceToolbarContext

  var body: some ToolbarContent {
    if store.selection == .calendar,
      let layout = context.layout(for: .calendar), let mode = layout.calendarMode
    {
      ToolbarItem(id: "calendar.viewmode", placement: .principal) {
        WorkspaceCenteredToolbarContent(layout: layout) { CalendarModePicker(mode: mode) }
      }
      .workspaceControlBackground()
    } else if store.selection == .reviews, !store.hasActiveSearch,
      let layout = context.layout(for: .reviews), let mode = layout.reviewMode
    {
      ToolbarItem(id: "reviews.mode", placement: .principal) {
        WorkspaceCenteredToolbarContent(layout: layout) { ReviewModePicker(mode: mode) }
      }
      .workspaceControlBackground()
    }
  }
}

extension ToolbarContent {
  /// These items reserve more width than they draw. Painting the full slot
  /// would outline empty space beside a date and double-frame a mode picker.
  @ToolbarContentBuilder
  func workspaceControlBackground() -> some ToolbarContent {
    if #available(macOS 26, *) {
      sharedBackgroundVisibility(.hidden)
    } else {
      self
    }
  }
}
