import LorvexCore
import SwiftUI

extension EnvironmentValues {
  /// Asks for the day a task stays hidden until; nil where no window root
  /// mounts ``SwiftUICore/View/lorvexSnoozeDaySheet(_:)``.
  @Entry var chooseSnoozeDay: (@MainActor (LorvexTask) -> Void)?
}

extension View {
  /// Hosts the day picker behind "Snooze Until > Custom Date…". A menu cannot
  /// present anything itself (macOS turns its views into menu items and drops
  /// their popovers), so the menu asks through the environment and the window
  /// it belongs to presents.
  func lorvexSnoozeDaySheet(_ store: AppStore) -> some View {
    modifier(SnoozeDaySheetModifier(store: store))
  }
}

private struct SnoozeDaySheetModifier: ViewModifier {
  let store: AppStore
  @State private var task: LorvexTask?

  func body(content: Content) -> some View {
    content
      .environment(\.chooseSnoozeDay) { task = $0 }
      .sheet(item: $task) { SnoozeDaySheet(store: store, task: $0) }
  }
}

struct SnoozeDaySheet: View {
  let store: AppStore
  let task: LorvexTask
  @Environment(\.dismiss) private var dismiss

  private func day(_ storageDate: Date?) -> Date? {
    storageDate.map { PlannedDayBridge.displayDate(forStorageDate: $0, timeZone: store.logicalTimeZone) }
  }

  var body: some View {
    // Hiding a task until today hides nothing.
    let tomorrow = day(store.deferStorageDate(daysFromNow: 1)) ?? store.now()
    VStack(alignment: .leading, spacing: LorvexDesign.Spacing.m) {
      VStack(alignment: .leading, spacing: LorvexDesign.Spacing.xs) {
        Text(
          LocalizedStringResource(
            "task.snooze.until", defaultValue: "Snooze until", table: "Localizable", bundle: LorvexL10n.bundle)
        )
        .font(LorvexDesign.Typography.detailTitle)
        .accessibilityAddTraits(.isHeader)
        Text(userContent: task.title)
          .font(LorvexDesign.Typography.secondaryText)
          .foregroundStyle(.secondary)
          .lineLimit(2)
      }
      LorvexMiniMonth(
        selectedDay: max(day(task.availableFrom) ?? tomorrow, tomorrow), minDate: tomorrow, history: nil,
        referenceDay: day(store.deferStorageDate(daysFromNow: 0))
      ) { day in
        dismiss()
        Task {
          await store.snoozeTask(
            id: task.id, until: PlannedDayBridge.storageDate(forLocalInstant: day, timeZone: store.logicalTimeZone))
        }
      }
      .environment(\.timeZone, store.logicalTimeZone)
      HStack {
        Spacer()
        Button(
          String(localized: "common.cancel", defaultValue: "Cancel", table: "Localizable", bundle: LorvexL10n.bundle),
          role: .cancel
        ) { dismiss() }
        .keyboardShortcut(.cancelAction)
      }
    }
    .padding(LorvexDesign.Spacing.l)
    .frame(width: 300)
    .accessibilityIdentifier("task.snooze.custom.sheet")
  }
}
