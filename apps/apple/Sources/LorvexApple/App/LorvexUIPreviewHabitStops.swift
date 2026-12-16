#if DEBUG
  import AppKit
  import LorvexCore

  extension LorvexUIPreview {
    @MainActor
    static func emitHabitStops(store: AppStore) async {
      // The seeded habits' inspectors: the first is done today, the
      // second still open.
      let stops = ["habits-inspector", "habits-inspector-open"]
      for (habit, stop) in zip(store.habits?.habits ?? [], stops) {
        store.selectedHabitID = habit.id
        try? await Task.sleep(for: .seconds(2.5))
        await emitStop(stop)
      }
      if LorvexStressSeed.isRequested,
        let long = store.habits?.habits.first(where: {
          $0.name.hasPrefix(LorvexStressSeed.longHabitNamePrefix)
        })
      {
        store.selectedHabitID = long.id
        try? await Task.sleep(for: .seconds(2.5))
        await emitStop("habits-inspector-long")
      }
      store.selectedHabitID = nil
      if LorvexStressSeed.isRequested, CommandLine.arguments.contains("-uiPreviewHabitsOnly"),
        let window = tourWindow
      {
        try? await Task.sleep(for: .seconds(1))
        if let scroll = workspaceScrollView(in: window), scrollToBottom(scroll) > 0 {
          try? await Task.sleep(for: .milliseconds(700))
          await emitStop("habits-history")
        }
      }
    }
  }
#endif
