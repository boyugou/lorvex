import LorvexCore
import SwiftUI

@SceneBuilder
@MainActor
func lorvexPrimaryScenes(
  store: AppStore,
  settings: AppSettingsStore,
  openMainWindow: @escaping () -> Void
) -> some Scene {
  mainWindowScene(store: store, settings: settings, openMainWindow: openMainWindow)
}

@MainActor
private func mainWindowScene(
  store: AppStore,
  settings: AppSettingsStore,
  openMainWindow: @escaping () -> Void
) -> some Scene {
  Window(LorvexWindowID.main.title, id: LorvexWindowID.main.rawValue) {
    LorvexMainWindowView(
      store: store,
      settings: settings,
      openMainWindow: openMainWindow
    )
    .lorvexClockLocale()
    .lorvexProductTimeZone(from: store)
    #if DEBUG
      // A `--ui-preview` run keeps its view options where it keeps its other
      // settings, in the store every such run starts empty, so the window
      // shows each workspace as a new install does whatever an earlier run
      // of this build left in the build's own defaults.
      .defaultAppStorage(LorvexUIPreview.isActive ? LorvexUIPreview.previewDefaults : .standard)
    #endif
  }
  .commands {
    LorvexAppCommands(store: store)
  }
  .handlesExternalEvents(matching: [
    LorvexDeepLinkRoute.openHost,
    LorvexDeepLinkRoute.taskHost,
    LorvexDeepLinkRoute.listHost,
    LorvexDeepLinkRoute.habitHost,
    LorvexDeepLinkRoute.reviewHost,
    LorvexDeepLinkRoute.eventHost,
  ])
  .lorvexDefaultWindowPosition()
  .lorvexMainWindowSizing()
  // The title bar text is hidden: each workspace names itself with a large
  // in-content title, while its navigation and actions ride in the unified
  // toolbar the workspaces populate through `.toolbar`. The sidebar keeps the
  // standard traffic-light area visible.
  .windowStyle(.hiddenTitleBar)
}
