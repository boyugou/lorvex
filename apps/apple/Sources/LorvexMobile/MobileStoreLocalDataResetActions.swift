import Foundation
import LorvexCore
import LorvexWidgetKitSupport

private enum ResetFailure: Error { case widgetDestinationMismatch, reminderCleanup }

extension MobileStore {
  /// Hermetic override for the destructive reset lifecycle. Production leaves
  /// this nil so the reset resolves the real managed store; tests bind a
  /// temporary database URL so they can drive the irreversible branch without
  /// erasing the developer's own App-Group store.
  struct LocalDataResetDependencies: Sendable {
    let databaseURL: URL
  }

  @TaskLocal static var localDataResetDependencies: LocalDataResetDependencies?

  /// The managed database file this reset erases: the injected test URL when one
  /// is bound, else the App-Group path the running core actually opened.
  ///
  /// `nil` when the managed path fails closed — a sandboxed build whose App
  /// Group container is unresolvable. The reset treats that as "cannot safely
  /// erase" and aborts with the storage untouched rather than deleting a
  /// per-process fallback file the core never used.
  static func localDataResetDatabaseURL() -> URL? {
    if let override = localDataResetDependencies { return override.databaseURL }
    guard let path = try? SwiftLorvexCoreService.managedDatabasePath() else { return nil }
    return URL(fileURLWithPath: path)
  }

  /// Erase all Lorvex data and settings on this device and return it to a
  /// first-launch state.
  ///
  /// Deliberately local-only, mirroring the macOS reset: records already synced
  /// stay in the CloudKit zone and download again when the user re-enables sync
  /// (the confirmation says so). ``deleteCloudDataEverywhere()`` is the separate,
  /// explicit action that removes the iCloud copy. It never touches EventKit —
  /// the erased `provider_calendar_events` rows are a disposable device-local
  /// mirror whose real events live in the system Calendar and are re-ingested on
  /// demand, and Lorvex's write-back calendar is left in place.
  ///
  /// Returns `nil` on success, or a localized message if the reset could not finish.
  public func performLocalDataReset() async -> String? {
    guard !isSettingCloudSyncMode, !isDataImportRunning, !isCloudDataDeletionRunning,
      !isLocalDataResetRunning, !isSettingEventKitEnabled, !isApplyingEventKitSettings,
      !isMutatingTask, !isCapturing, !isSavingReview, !isSavingMemory
    else {
      return String(
        localized: "settings.reset_device.error.busy",
        defaultValue: "Lorvex is busy. Try again in a moment.", table: "Localizable",
        bundle: MobileL10n.bundle)
    }
    // A nil managed path means the App Group container could not be resolved, so
    // there is no store this process actually opened. Abort with the data intact
    // rather than deleting a per-process fallback file the core never used.
    guard let url = Self.localDataResetDatabaseURL() else {
      return String(
        localized: "settings.reset_device.error.failed",
        defaultValue: "Couldn’t finish erasing this device’s data. Reopen Lorvex and try again.",
        table: "Localizable", bundle: MobileL10n.bundle)
    }
    isLocalDataResetRunning = true

    // Stop sync before touching the files: turning the runtime mode off keeps
    // the reset's own refresh from starting a pass, and stopping the
    // controller cancels the engine's operations, so no fetched batch lands in
    // the fresh database and repopulates what the user just erased.
    let previousCloudSyncMode = cloudSyncMode
    cloudSyncMode = .off
    await cloudSyncController?.stop()

    // Finish any old reads before the last writes to the system surfaces.
    // The reset flag blocks new publishers until the replacement is ready.
    await localSurfaceFlight.waitForCurrentRun()
    let coreToClose = core
    let resetStorage: @Sendable () throws -> Int = {
      (coreToClose as? SwiftLorvexCoreService)?.closeStoreForCutover()
      LorvexCoreRuntimeFactory.invalidateCachedServices()
      return try SwiftLorvexCoreService.resetManagedStorage(at: url)
    }

    let searchIsEmpty: Bool
    let widgetReset: WidgetSnapshotFactoryResetOutcome?
    do {
      let target = widgetSnapshotPublisher.factoryResetTarget
      if let target, target.managedDatabasePath != url.path {
        throw ResetFailure.widgetDestinationMismatch
      }
      searchIsEmpty = await clearSystemSearch()
      try Task.checkCancellation()
      try await clearNotificationSurfacesForLocalDataReset()
      if let target {
        // The first refresh replaces this empty barrier with the new workspace.
        // Until then an old projection cannot put erased titles back.
        widgetReset = try await target.replaceWithEmptyBarrier(
          logicalDay: logicalTodayString, resetStorage: resetStorage)
      } else {
        _ = try resetStorage()
        widgetReset = nil
      }
    } catch {
      // The erase did not report a completed wipe. Restore the runtime sync mode
      // and rebuild from whatever canonical database remains before reporting.
      cloudSyncMode = previousCloudSyncMode
      isLocalDataResetRunning = false
      _ = await refresh()
      // The message does not wait for the index.
      Task { await self.updateSystemSearch() }
      return String(
        localized: "settings.reset_device.error.failed",
        defaultValue: "Couldn’t finish erasing this device’s data. Reopen Lorvex and try again.",
        table: "Localizable", bundle: MobileL10n.bundle)
    }

    // The erased database took the engine state with it; drop the cached
    // record versions too, so turning sync back on fetches the zone afresh.
    await cloudSyncController?.forgetCachedRecordState()
    let preferences = MobileSetupPreferences(defaults: defaults)
    preferences.resetToDefaults()
    eventKitEnabled = preferences.eventKitEnabled
    eventKitCalendarFilterMode = preferences.eventKitCalendarFilterMode
    eventKitIncludedCalendarIDs = preferences.eventKitIncludedCalendarIDs
    eventKitExcludedCalendarIDs = preferences.eventKitExcludedCalendarIDs
    clearEventKitSettingsRecovery()
    badgeEnabled = preferences.badgeEnabled
    calendarDuplicateGrouping = .strict
    clearNavigationForLocalDataReset()
    clearLoadedSnapshots()
    isSetupCompleted = false
    isLocalDataResetRunning = false
    _ = await refresh()
    if !searchIsEmpty {
      // The first write for the new workspace also removes what is left of the old one.
      Task { await self.updateSystemSearch() }
      errorMessage = String(
        localized: "settings.reset.search_warning",
        defaultValue: "Local data was erased. Some titles may still appear in system search for a while.",
        table: "Localizable", bundle: MobileL10n.bundle)
    }
    if widgetReset?.publicationSucceeded == false, (try? await publishWidgetSnapshot()) == nil {
      errorMessage = String(
        localized: "settings.reset.widget_cache_warning",
        defaultValue:
          "Local data was erased, but Lorvex couldn’t clear the widget cache. Restart Lorvex and erase local data again.",
        table: "Localizable", bundle: MobileL10n.bundle)
    }
    return nil
  }

  /// Drop every scheduled reminder and snooze this device owns. Runs before the
  /// wipe, while the rows the schedulers key off are still readable.
  private func clearNotificationSurfacesForLocalDataReset() async throws {
    await reminderReplanFlight.waitForCurrentRun()
    let tasks = await taskReminderScheduler.scheduleReminders([])
    let habits = await habitReminderScheduler.replaceScheduledHabitReminders(for: [])
    guard [tasks, habits].allSatisfy({ $0.status == .scheduled || $0.status == .disabled }) else {
      throw ResetFailure.reminderCleanup
    }
    await taskReminderScheduler.cancelAllSnoozes()
    await clearDeliveredNotifications()
    await setBadge(0)
    lastTaskReminderScheduleReport = tasks
    lastHabitReminderScheduleReport = habits
  }

  /// A successful device erase invalidates all tabs, including the hidden ones.
  /// Capture receipts carry task titles even after their rows have gone.
  private func clearNavigationForLocalDataReset() {
    dismissUndoOffer()
    pendingTaskSearch = nil
    memory = nil
    milestoneCelebration = nil
    doneTodayCount = 0
    doneTodayTasks = []
    calendarTimelineLoadToken &+= 1
    calendarRequestedWindow = nil
    selectedTab = .today
    routePath = []
    tasksRoutePath = []
    calendarRoutePath = []
    reviewRoutePath = []
    calendarPendingDayKey = nil
    calendarLinkedEvent = nil
    isPresentingCapture = false
    captureDraft = MobileCaptureDraft()
    closingCaptureDraft = nil
    captureReceipt = nil
    memoryKeyDraft = ""
    memoryContentDraft = ""
    listDraft = MobileListDraft()
    habitDraft = MobileHabitDraft()
    calendarDraft = MobileCalendarDraft(now: now)
    reviewDraftLoadToken &+= 1
    reviewDraftDate = nil
    selectedReviewDate = logicalTodayString
    editingPastReviewDate = nil
    focusedJournalDate = nil
    dailyReview = nil
    dailyReviewDraft = MobileDailyReviewDraft()
    selectedTaskID = nil
    selectedHabitID = nil
    selectedMemoryKey = nil
    memoryDraftOriginal = nil
    memoryDraftConflict = nil
  }
}
