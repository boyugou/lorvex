import LorvexCore
import LorvexMobile

#if canImport(UIKit)
  import UIKit

  /// Take the shared database background task before yielding to the main actor.
  /// Its expiration handler releases SQLite locks even if CloudKit is still waiting.
  @MainActor
  enum BackgroundSyncFlush {
    static func flushThenSuspend(store: MobileStore, delegate: LorvexMobileAppDelegate) {
      BackgroundDatabaseWork.begin()
      Task {
        defer { BackgroundDatabaseWork.end() }
        guard !DatabaseSuspension.isSuspended else { return }
        await store.flushAutosaveDraftsBeforeSuspension()
        guard !DatabaseSuspension.isSuspended else { return }
        // The system's search is only a swipe away now. Its index does not wait for iCloud.
        async let search: Void = store.updateSystemSearch()
        #if DEBUG && targetEnvironment(simulator)
          if let hint = await store.deliverPreviewSuggestion() {
            // simctl push rejects content-available without a visible
            // alert. Exercise the delegate entry point with a test hint.
            await withCheckedContinuation { (finished: CheckedContinuation<Void, Never>) in
              delegate.application(UIApplication.shared, didReceiveRemoteNotification: hint) { _ in
                finished.resume()
              }
            }
          }
        #endif
        await store.flushCloudSyncBeforeSuspension()
        await search
      }
    }
  }
#endif
