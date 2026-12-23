import LorvexCore
import SwiftUI

/// The circle a task carries on the Mac calendar, in a timed block, an
/// all-day pill or a month cell: the one its row carries, in its priority's
/// color, so completing a task from the calendar is one click. It keeps its
/// glyph's own height and sits on the baseline of the title beside it.
struct CalendarTaskCompletionCircle: View {
  let store: AppStore
  let task: LorvexTask
  @Environment(\.undoManager) private var undoManager

  var body: some View {
    let label = Self.label(isDone: task.status == .completed)
    Button {
      Task { await store.toggleCalendarTaskCompletion(id: task.id, undoManager: undoManager) }
    } label: {
      LorvexTaskStatusCircle(task: task)
        .font(LorvexDesign.Typography.tertiaryText.weight(.medium))
        .frame(width: LorvexDesign.Spacing.m)
        .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .help(label)
    .accessibilityLabel(label)
  }

  /// The name of the action that completes an open task or reopens a done one.
  static func label(isDone: Bool) -> String {
    isDone
      ? String(localized: "common.reopen", defaultValue: "Reopen", table: "Localizable", bundle: LorvexL10n.bundle)
      : String(localized: "common.complete", defaultValue: "Complete", table: "Localizable", bundle: LorvexL10n.bundle)
  }
}
