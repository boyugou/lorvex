import SwiftUI

@SceneBuilder
@MainActor
func lorvexSystemScenes(
  store: AppStore,
  settings: AppSettingsStore
) -> some Scene {
  LorvexMenuBarScene(store: store)

  Settings {
    LorvexSettingsWindowView(settings: settings, store: store)
      .lorvexClockLocale()
      .lorvexProductTimeZone(from: store)
  }
}

/// Keep the draft across dismissals, even if the system recreates the panel
/// while a write is still in flight. The shortcut window has a separate model.
private struct LorvexMenuBarScene: Scene {
  @State private var capture: QuickCaptureModel

  init(store: AppStore) {
    _capture = State(initialValue: QuickCaptureModel(store: store, surface: .menuBar))
  }

  var body: some Scene {
    MenuBarExtra {
      MenuBarStatusView(capture: capture)
        .background(MenuBarPanelTopAnchor())
        .lorvexClockLocale()
        .lorvexProductTimeZone(from: capture.store)
    } label: {
      LorvexMenuBarExtraLabel(store: capture.store)
        .lorvexClockLocale()
        .lorvexProductTimeZone(from: capture.store)
    }
    .menuBarExtraStyle(.window)
  }
}
