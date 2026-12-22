import LorvexCore
import SwiftUI

/// The shared "Snooze until…" control: a menu that hides a task from the day
/// surfaces until a chosen day by writing `available_from` — Tomorrow, Next
/// Week, or a Custom date picked in the window's ``SnoozeDaySheet``. Distinct from
/// ``TaskDeferMenu``, which pushes `planned_date`; snoozing parks
/// not-yet-actionable work without touching the planned day. Each option
/// re-anchors to a storage-frame day and applies via `onSnooze`. Used by the
/// row context menu and the detail actions menu, so snoozing is consistent and
/// offers a day choice everywhere.
struct TaskSnoozeMenu<MenuLabel: View>: View {
  let store: AppStore
  let task: LorvexTask
  /// Applies the chosen storage-frame snooze date (writes `available_from` via
  /// `snoozeTask(id:until:)` / `snoozeSelectedTask(until:)`).
  let onSnooze: (Date) -> Void
  @ViewBuilder var menuLabel: () -> MenuLabel

  @Environment(\.chooseSnoozeDay) private var chooseSnoozeDay

  var body: some View {
    Menu {
      Button {
        snoozeBy(daysFromNow: 1)
      } label: {
        Label(
          String(
            localized: "date_chip.tomorrow", defaultValue: "Tomorrow", table: "Localizable", bundle: LorvexL10n.bundle),
          systemImage: "sun.max")
      }
      Button {
        snoozeBy(daysFromNow: 7)
      } label: {
        Label(
          String(
            localized: "date_chip.next_week", defaultValue: "Next Week", table: "Localizable", bundle: LorvexL10n.bundle
          ),
          systemImage: "calendar.badge.clock")
      }
      if let chooseSnoozeDay {
        Divider()
        Button {
          chooseSnoozeDay(task)
        } label: {
          Label(
            String(
              localized: "task.snooze.custom", defaultValue: "Custom Date…", table: "Localizable",
              bundle: LorvexL10n.bundle),
            systemImage: "calendar")
        }
        .accessibilityIdentifier("task.snooze.custom")
      }
    } label: {
      menuLabel()
    }
  }

  private func snoozeBy(daysFromNow days: Int) {
    guard let date = store.deferStorageDate(daysFromNow: days) else { return }
    onSnooze(date)
  }
}
