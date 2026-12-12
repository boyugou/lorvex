import LorvexCore
import LorvexMobile

#if canImport(UIKit)
  /// Take the shared database background task before yielding to the main actor.
  /// Its expiration handler releases SQLite locks even if CloudKit is still waiting.
  @MainActor
  enum BackgroundSyncFlush {
    static func flushThenSuspend(store: MobileStore) {
      BackgroundDatabaseWork.begin()
      Task {
        defer { BackgroundDatabaseWork.end() }
        guard !DatabaseSuspension.isSuspended else { return }
        await store.flushAutosaveDraftsBeforeSuspension()
        guard !DatabaseSuspension.isSuspended else { return }
        #if DEBUG && targetEnvironment(simulator)
          await store.deliverPreviewSuggestion()
        #endif
        await store.flushCloudSyncBeforeSuspension()
      }
    }
  }
#endif
