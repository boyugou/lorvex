import LorvexCloudSync
import LorvexCore
import LorvexMobile
import LorvexSystemIntents

#if canImport(UIKit)
  import OSLog
  import UIKit
  import UserNotifications

  /// iOS app delegate responsible for Home Screen quick-action activations,
  /// notification category registration, and notification action handling.
  ///
  /// Notification categories are registered at launch so rich actions
  /// (Complete, Defer, Snooze) are available on every task reminder.
  /// Action responses are dispatched to `LorvexTaskIntentRunner` via
  /// `handleLorvexNotificationAction`.
  final class LorvexMobileAppDelegate: NSObject, UIApplicationDelegate,
    UNUserNotificationCenterDelegate
  {
    @MainActor weak var store: MobileStore?

    /// The store the app built at launch, set in `LorvexMobileApp.init()`. A
    /// background launch (a silent push after the system ended the app) connects
    /// no scene, so ``store``, attached by the root view, stays nil there.
    @MainActor static var launchStore: MobileStore?

    nonisolated private static let log = Logger(
      subsystem: "com.lorvex.mobile",
      category: "notifications")

    /// Posts `.lorvexBackgroundMutationApplied` so `MobileStore` refreshes
    /// after a successful in-process Complete/Defer notification action,
    /// without coupling the app delegate to the store directly. Mirrors
    /// macOS `AppDelegate.postBackgroundMutationApplied()`.
    nonisolated private static func postBackgroundMutationApplied() {
      NotificationCenter.default.post(name: .lorvexBackgroundMutationApplied, object: nil)
    }

    /// Posts `.lorvexNotificationActionError` with the failure's classification
    /// (``LorvexNotificationActionFailure``) so `MobileStore` surfaces a failed
    /// Complete / Defer / Snooze notification action as a user-visible alert,
    /// mirroring macOS `AppDelegate.postNotificationActionFailure(_:)`. Without
    /// this the write failed, the notification was consumed, and the task stayed
    /// open with nothing shown. A `nil` classification lets the store apply its
    /// own localized fallback.
    nonisolated private static func postNotificationActionFailure(
      _ classification: UserFacingError.Classification?
    ) {
      // Record the durable breadcrumb BEFORE the in-process post: at a cold
      // background launch no observer is live, so the post vanishes and the store
      // drains this on the next foreground. Recording first means a live observer
      // (warm case) can safely clear it after surfacing, showing it exactly once.
      MobileNotificationActionErrorHandoff().record(classification)
      var userInfo: [AnyHashable: Any] = [:]
      if let classification {
        userInfo[LorvexNotificationActionFailure.classificationKey] = classification
      }
      NotificationCenter.default.post(
        name: .lorvexNotificationActionError, object: nil, userInfo: userInfo)
    }

    /// Runs the database write behind a task reminder's Complete or Defer button
    /// and returns the failure's classification, or `nil` when it succeeded.
    ///
    /// The system delivers a button tap to a process that may be in the
    /// background, where the connection the notification surface opened earlier
    /// can still be suspended from the app's last trip there, so the write takes
    /// the store back first (`DatabaseSuspension.withBackgroundAccess`) and the
    /// store is suspended again when it returns. The caller reports the outcome
    /// afterwards, not inside the write: a success post starts a refresh, which
    /// must not overlap the interrupt that suspending sends to every open
    /// connection.
    nonisolated private static func runTaskWrite(
      _ write: () async throws -> Void
    ) async -> UserFacingError.Classification? {
      await DatabaseSuspension.withBackgroundAccess(BackgroundDatabaseWork.access) {
        () async -> UserFacingError.Classification? in
        do {
          try await write()
          return nil
        } catch {
          return UserFacingError.classify(error)
        }
      }
    }

    func application(
      _ application: UIApplication,
      didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
    ) -> Bool {
      let center = UNUserNotificationCenter.current()
      center.delegate = self
      registerLorvexNotificationCategories(center, titles: MobileTaskReminderStrings.actionTitles)

      #if canImport(MetricKit)
        // Persist MetricKit crash/hang/CPU/disk diagnostics to the `error_logs`
        // ring so the Settings diagnostics feed can surface them read-only.
        MetricKitDiagnosticsSubscriber.register()
      #endif

      // Register for APNs so CloudKit silent (content-available) pushes from the
      // private-database subscription are delivered. Harmless without the Push
      // Notifications capability (dev builds use the base entitlements): the
      // system calls `didFailToRegisterForRemoteNotificationsWithError` instead
      // of crashing, and sync falls back to manual/foreground refresh.
      application.registerForRemoteNotifications()

      // A launch the system makes in the background (a push, a background task, a
      // watch message) never reaches the scene-phase change that suspends the
      // store, and a connection opened later starts out able to take locks the
      // system can suspend the process on. Suspend now; the handlers that do
      // database work take the store back for their own length.
      if application.applicationState == .background {
        DatabaseSuspension.suspend()
      }
      return true
    }

    func application(
      _ application: UIApplication,
      configurationForConnecting connectingSceneSession: UISceneSession,
      options: UIScene.ConnectionOptions
    ) -> UISceneConfiguration {
      let configuration = UISceneConfiguration(name: nil, sessionRole: connectingSceneSession.role)
      if connectingSceneSession.role == .windowApplication {
        configuration.delegateClass = LorvexQuickActionSceneDelegate.self
      }
      return configuration
    }

    /// Handles Lorvex's CloudKit silent pushes. The sync engine fetches on its
    /// own when one arrives; this keeps the app awake for that work within the
    /// push budget. An active app runs the full refresh so newly applied data
    /// reaches the visible views, widgets, reminders, and badge; a background
    /// wake runs only the sync pass. A push that launched the app in the
    /// background, before any scene attached the store, uses the store built at
    /// launch (``launchStore``).
    func application(
      _ application: UIApplication,
      didReceiveRemoteNotification userInfo: [AnyHashable: Any],
      fetchCompletionHandler completionHandler: @escaping (UIBackgroundFetchResult) -> Void
    ) {
      let info = userInfo as? [String: Any] ?? [:]
      guard CloudKitPushParser.isLorvexCloudKitNotification(info) else {
        completionHandler(.noData)
        return
      }
      Task { @MainActor [weak self] in
        guard let store = self?.store ?? Self.launchStore else {
          completionHandler(.noData)
          return
        }
        // A silent push is delivered to a suspended app as readily as to an
        // active one, and the drain below writes to the App Group database.
        let result = await BackgroundDatabaseWork.run {
          await store.handleCloudKitPush(
            applicationIsActive: application.applicationState == .active)
        }
        completionHandler(Self.backgroundFetchResult(for: result))
      }
    }

    private static func backgroundFetchResult(
      for result: MobileCloudSyncLifecycleResult
    ) -> UIBackgroundFetchResult {
      switch result {
      case .newData:
        return .newData
      case .noData:
        return .noData
      case .failed:
        return .failed
      }
    }

    // MARK: - UNUserNotificationCenterDelegate

    nonisolated func userNotificationCenter(
      _ center: UNUserNotificationCenter,
      willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
      // Include `.list` so a reminder delivered while the app is foregrounded still
      // leaves a Notification Center entry, not just a transient banner.
      [.banner, .list, .sound]
    }

    nonisolated func userNotificationCenter(
      _ center: UNUserNotificationCenter,
      didReceive response: UNNotificationResponse
    ) async {
      await handleLorvexNotificationAction(
        response: response,
        completeTask: { taskID in
          let failure = await Self.runTaskWrite {
            _ = try await LorvexSystemIntentRunner.completeTask(
              id: taskID, core: LorvexCoreRuntimeFactory.makeForNotification())
          }
          guard let failure else {
            Self.postBackgroundMutationApplied()
            return
          }
          Self.log.error(
            "Complete notification action failed for task \(taskID, privacy: .public): \(failure.technicalDetail, privacy: .private)"
          )
          Self.postNotificationActionFailure(failure)
        },
        deferTask: { taskID in
          let failure = await Self.runTaskWrite {
            _ = try await LorvexSystemIntentRunner.deferTaskUntilTomorrow(
              id: taskID, core: LorvexCoreRuntimeFactory.makeForNotification())
          }
          guard let failure else {
            Self.postBackgroundMutationApplied()
            return
          }
          Self.log.error(
            "Defer notification action failed for task \(taskID, privacy: .public): \(failure.technicalDetail, privacy: .private)"
          )
          Self.postNotificationActionFailure(failure)
        },
        snoozeTask: { taskID in
          let title = response.notification.request.content.title
          let report = await SnoozeNotificationScheduler.schedule(
            taskID: taskID,
            title: title.isEmpty ? nil : title,
            strings: .mobileLocalized
          )
          // A failed snooze must not vanish silently: the user tapped "Snooze"
          // and would otherwise get no reminder in an hour and see nothing.
          if report.status == .failed {
            Self.postNotificationActionFailure(
              report.errorMessage.map { UserFacingError.classify(message: $0) })
          }
        }
      )

      // Route default taps via deep-link.
      let actionID = response.actionIdentifier
      guard actionID == UNNotificationDefaultActionIdentifier else { return }
      guard
        let route = LorvexNotificationRoute(
          userInfo: response.notification.request.content.userInfo
        )
      else { return }
      await MainActor.run {
        UIApplication.shared.open(route.url)
      }
    }
  }

  private final class LorvexQuickActionSceneDelegate: NSObject, UIWindowSceneDelegate {
    func scene(
      _ scene: UIScene, willConnectTo session: UISceneSession,
      options connectionOptions: UIScene.ConnectionOptions
    ) {
      if let item = connectionOptions.shortcutItem { _ = perform(item) }
    }

    func sceneWillResignActive(_ scene: UIScene) {
      // SwiftUI may coalesce the inactive phase with background entry. Start
      // the draft write at UIKit's first interruption signal. The background
      // flush joins this write and picks up any remaining keyboard changes.
      guard let store = LorvexMobileAppDelegate.launchStore,
        !store.dailyReviewDraftMatchesLoaded, !DatabaseSuspension.isSuspended else { return }
      BackgroundDatabaseWork.begin()
      Task(priority: .userInitiated) {
        defer { BackgroundDatabaseWork.end() }
        guard !DatabaseSuspension.isSuspended else { return }
        await store.flushAutosaveDraftsBeforeSuspension()
      }
    }

    func windowScene(
      _ windowScene: UIWindowScene, performActionFor shortcutItem: UIApplicationShortcutItem,
      completionHandler: @escaping (Bool) -> Void
    ) {
      completionHandler(perform(shortcutItem))
    }

    private func perform(_ item: UIApplicationShortcutItem) -> Bool {
      guard let action = LorvexQuickAction(typeIdentifier: item.type),
        let store = LorvexMobileAppDelegate.launchStore
      else { return false }
      store.performQuickAction(action)
      return true
    }
  }
#endif
