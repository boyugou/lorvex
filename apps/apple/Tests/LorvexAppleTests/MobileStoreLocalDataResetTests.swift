import Foundation
import LorvexCloudSync
import LorvexCore
import LorvexWidgetKitSupport
import Testing

@testable import LorvexMobile

/// The iOS local erase. Every case binds `localDataResetDependencies` to a
/// temporary database so the irreversible branch runs without touching the
/// developer's own App-Group store.
///
/// The core and the cutover use the same temporary file. Any reopen after
/// the cutover must stay in the fixture, including the reset's own refresh.
@Suite("MobileStore local data reset")
@MainActor
struct MobileStoreLocalDataResetTests {

  private func temporaryDatabaseURL() -> URL {
    FileManager.default.temporaryDirectory
      .appendingPathComponent("lorvex-reset-\(UUID().uuidString)", isDirectory: true)
      .appendingPathComponent("lorvex.db")
  }

  private actor NotificationHistory {
    private(set) var clears = 0
    func clear() { clears += 1 }
  }

  private func makeStore(
    databaseURL: URL, defaults: UserDefaults, mode: CloudSyncMode = .off,
    indexer: any TaskSearchIndexing = NoopTaskSearchIndexer(),
    widgets: any MobileWidgetSnapshotPublishing = NoopMobileWidgetSnapshotPublisher(),
    history: NotificationHistory = NotificationHistory()
  ) async throws
    -> MobileStore
  {
    MobileStore(
      core: SwiftLorvexCoreService(databasePath: databaseURL.path, writeInitiatorDefault: "user"),
      widgetSnapshotPublisher: widgets,
      taskSearchIndexer: indexer,
      clearDeliveredNotifications: { await history.clear() },
      todayString: { "2026-05-23" },
      defaults: defaults,
      cloudSyncMode: mode)
  }

  @Test
  func resetErasesTheManagedStoreAndReturnsTheDeviceToFirstLaunch() async throws {
    let suiteName = "test.mobile.reset.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suiteName))
    defer { defaults.removePersistentDomain(forName: suiteName) }
    let preferences = MobileSetupPreferences(defaults: defaults)
    preferences.complete()
    preferences.setCloudSyncMode(.live)
    // Set against its documented default, so a value back at the default after
    // the erase proves the key was removed rather than merely re-read.
    preferences.setBadgeEnabled(false)
    #expect(preferences.setupCompleted)
    #expect(!preferences.badgeEnabled)

    let url = temporaryDatabaseURL()
    try FileManager.default.createDirectory(
      at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }

    let snapshotURL = url.deletingLastPathComponent().appendingPathComponent(
      WidgetSnapshotLoader.defaultSnapshotFileName)
    let history = NotificationHistory()
    let widgets = MobileFileWidgetSnapshotPublisher(
      snapshotURL: snapshotURL, managedDatabasePath: url.path, reloadTrigger: .init(reload: {}))
    let store = try await makeStore(
      databaseURL: url, defaults: defaults, mode: .live, widgets: widgets, history: history)
    _ = try await store.core.createList(name: "Old workspace", description: nil, color: nil, icon: nil)
    let prior = try await store.publishWidgetSnapshot()
    #expect(prior.lists.contains { $0.name == "Old workspace" })
    _ = try await store.core.createTask(TaskCreateDraft(title: "Return a book"))
    store.offerUndo("Undo from the old workspace") {}
    store.eventKitEnabled = true
    store.eventKitIncludedCalendarIDs = ["old-calendar"]
    store.badgeEnabled = false

    store.selectedTab = .tasks
    store.tasksRoutePath = [.workspace(.memory)]
    store.routePath = [.workspace(.settings)]
    store.calendarRoutePath = [.task("calendar-task")]
    store.reviewRoutePath = [.task("review-task")]
    store.captureDraft = MobileCaptureDraft(title: "Unfinished")
    store.memoryContentDraft = "Draft"

    let failure = await MobileStore.$localDataResetDependencies.withValue(
      .init(databaseURL: url)
    ) {
      await store.performLocalDataReset()
    }

    #expect(failure == nil, "the erase reports success")
    #expect(try await store.core.loadSearchIndexTasks().isEmpty)
    #expect(await history.clears == 1)
    let winner = try await WidgetSnapshotFileStore().write(
      prior, to: snapshotURL, managedDatabasePath: url.path)
    #expect(winner.storageGeneration > prior.storageGeneration)
    #expect(!winner.lists.contains { $0.name == "Old workspace" })
    #expect(store.undoOffer == nil)
    #expect(!store.isSetupCompleted)
    #expect(!store.eventKitEnabled)
    #expect(store.eventKitIncludedCalendarIDs.isEmpty)
    #expect(store.badgeEnabled)
    #expect(store.selectedTab == .today)
    #expect(store.routePath.isEmpty && store.tasksRoutePath.isEmpty)
    #expect(store.calendarRoutePath.isEmpty && store.reviewRoutePath.isEmpty)
    #expect(!store.captureDraft.hasContent)
    #expect(store.memoryContentDraft.isEmpty)
    #expect(!preferences.setupCompleted, "the device returns to a pre-setup state")
    #expect(preferences.cloudSyncMode == .off, "sync is durably off after an erase")
    #expect(
      preferences.badgeEnabled,
      "every owned preference key is cleared, not just sync — badges are back at their default")
    #expect(store.cloudSyncMode == .off, "the runtime mode is off so no cycle repopulates it")
    #expect(store.isLocalDataResetRunning == false, "the in-flight flag is released")
    #expect(store.isSettingCloudSyncMode == false, "the mode-transition gate is released")
  }

  @Test
  func resetIsRejectedWhileAnotherDestructiveOperationHoldsTheStore() async throws {
    let suiteName = "test.mobile.reset.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suiteName))
    defer { defaults.removePersistentDomain(forName: suiteName) }
    MobileSetupPreferences(defaults: defaults).complete()

    let store = try await makeStore(databaseURL: temporaryDatabaseURL(), defaults: defaults)
    store.isDataImportRunning = true

    let url = temporaryDatabaseURL()
    let failure = await MobileStore.$localDataResetDependencies.withValue(
      .init(databaseURL: url)
    ) {
      await store.performLocalDataReset()
    }

    #expect(failure != nil, "a busy store refuses the erase instead of racing it")
    #expect(
      MobileSetupPreferences(defaults: defaults).setupCompleted,
      "a refused erase leaves the device's setup state untouched")
    #expect(
      !FileManager.default.fileExists(atPath: url.path),
      "a refused erase never reaches the storage cutover")
  }

  @Test
  func resetRestoresTheRuntimeSyncModeWhenTheCutoverFails() async throws {
    let suiteName = "test.mobile.reset.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suiteName))
    defer { defaults.removePersistentDomain(forName: suiteName) }
    MobileSetupPreferences(defaults: defaults).complete()

    let workspace = temporaryDatabaseURL()
    try FileManager.default.createDirectory(
      at: workspace.deletingLastPathComponent(), withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: workspace.deletingLastPathComponent()) }
    let store = try await makeStore(databaseURL: workspace, defaults: defaults, mode: .live)
    store.tasksRoutePath = [.workspace(.memory)]
    store.captureDraft = MobileCaptureDraft(title: "Unfinished")
    // A path whose parent directory can never exist: the reset cannot take its
    // storage lock there, so the cutover throws and the pre-erase state must
    // come back rather than the store reporting a wipe that never happened.
    let url = URL(fileURLWithPath: "/dev/null/lorvex-reset-unwritable/lorvex.db")

    let failure = await MobileStore.$localDataResetDependencies.withValue(
      .init(databaseURL: url)
    ) {
      await store.performLocalDataReset()
    }

    #expect(failure != nil, "a failed erase reports it rather than claiming success")
    #expect(store.tasksRoutePath == [.workspace(.memory)])
    #expect(store.captureDraft.title == "Unfinished")
    #expect(store.cloudSyncMode == .live, "the runtime sync mode is restored")
    #expect(
      MobileSetupPreferences(defaults: defaults).setupCompleted,
      "settings are only reset once the wipe is known to have completed")
    #expect(store.isLocalDataResetRunning == false)
  }

  private struct RefusingSearch: TaskSearchIndexing {
    struct Failure: Error {}
    let lateReply: ReviewGate?

    func replaceIndexedTasks(_ tasks: [TaskSearchIndexEntry]) async throws {
      guard tasks.isEmpty else { return }
      guard let lateReply else { throw Failure() }
      // Model a system operation that still acknowledges a deletion after
      // its caller has gone away.
      await lateReply.hold()
    }
  }

  @Test(
    "A search that refuses to be emptied does not stop an erase, and cancelling during it does",
    .timeLimit(.minutes(1)), arguments: [false, true])
  func failedSearchCleanup(cancelDuringCleanup: Bool) async throws {
    let suite = "test.mobile.reset.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    MobileSetupPreferences(defaults: defaults).complete()
    let url = temporaryDatabaseURL()
    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
    let gate = cancelDuringCleanup ? ReviewGate() : nil
    let store = try await makeStore(
      databaseURL: url, defaults: defaults, mode: .live, indexer: RefusingSearch(lateReply: gate))
    _ = try await store.core.createTask(TaskCreateDraft(title: "Return a book"))
    let reset = Task {
      await MobileStore.$localDataResetDependencies.withValue(.init(databaseURL: url)) {
        await store.performLocalDataReset()
      }
    }
    if let gate {
      await gate.waitUntilHeld()
      reset.cancel()
      await gate.release()
    }
    let failure = await reset.value
    #expect(!store.isLocalDataResetRunning)
    guard cancelDuringCleanup else {
      #expect(failure == nil)
      #expect(try await store.core.loadSearchIndexTasks().isEmpty)
      #expect(store.cloudSyncMode == .off)
      #expect(!store.isSetupCompleted)
      #expect(store.errorMessage?.contains("system search") == true, "the person learns what is not done yet")
      return
    }
    #expect(failure != nil)
    #expect(try await store.core.loadSearchIndexTasks().map(\.title) == ["Return a book"])
    #expect(store.cloudSyncMode == .live)
    #expect(MobileSetupPreferences(defaults: defaults).setupCompleted)
  }
}
