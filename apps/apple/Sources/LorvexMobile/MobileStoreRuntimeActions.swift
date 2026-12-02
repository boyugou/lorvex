import LorvexCore
import LorvexWidgetKitSupport

extension MobileStore {
  /// Open what the user requested even when the foreground sync is waiting for iCloud.
  public func refreshOnActivation() async {
    applyPendingIntentHandoff()
    await refresh()
  }

  /// Runs the full refresh fan-out under the shared `refreshFlight`, coalescing
  /// concurrent triggers.
  ///
  /// A trigger arriving while a refresh is in flight (scene-active, a CloudKit
  /// push, a DB-change signal, a notification action — each from its own stream)
  /// arms one trailing rerun and awaits the loop instead of running a parallel
  /// body; the in-flight refresh then reruns exactly once after it completes.
  /// Serializing the bodies prevents an older read that completes last from
  /// clobbering the snapshot a newer refresh committed, and any number of pending
  /// triggers collapse into a single rerun. Coalesced callers are resumed with
  /// the final rerun's result, so a caller's `await` still means "a body that saw
  /// my trigger has finished" — the app delegate's background-fetch completion
  /// stays honest. Re-entrancy-safe on `@MainActor`.
  @discardableResult
  public func refresh() async -> MobileCloudSyncLifecycleResult {
    explicitCloudFetchRequested = true
    return await refreshAfterDatabaseChange()
  }

  func refreshAfterDatabaseChange() async -> MobileCloudSyncLifecycleResult {
    await refreshFlight.run(body: { await performRefresh() })
  }

  private func performRefresh() async -> MobileCloudSyncLifecycleResult {
    // The store is closed while the app is in the background; the refresh that
    // runs as the app returns, or one that takes the store back first
    // (`refreshAdoptingBackgroundWrite`), does the work.
    let fetchFromCloud = explicitCloudFetchRequested
    explicitCloudFetchRequested = false
    guard !DatabaseSuspension.isSuspended else { return .noData }
    let signpost = LorvexSignpost.begin(.refreshTotal)
    defer { LorvexSignpost.end(signpost) }

    // Run retention before any fallible local read or network gate. The
    // always-safe subset must continue while live sync is unavailable/paused;
    // only a non-live mode may shed an oversized active outbox backlog.
    await runLocalRetentionMaintenance()

    // Publish the local snapshot FIRST — before any network work — so the UI
    // shows on-disk data without waiting on the network at all. The loading indicator only appears while
    // the snapshot is still empty (the root view gates on `isLoading && today ==
    // .empty`), so a cold launch shows the spinner until this fast local load lands
    // and a later reload over populated data is silent.
    guard await loadLocalSurfaces(clearOnFailure: true) else { return .failed }

    // Local writes since the last pass (this app's own mutations, an MCP or App
    // Intent write that raised the change signal) have already changed the
    // outbox depth. Read it before the network so Settings reflects the queue as
    // it stands, rather than only after a cycle gets to run.
    await refreshSyncStatus()
    startDailyBackupIfDue()

    // Now the network. A confirmed import's own refresh stays local; the
    // import finishes with one explicit pass.
    guard !isDataImportRunning else { return .noData }
    if !fetchFromCloud {
      if cloudSyncMode == .live { await cloudSyncController?.scheduleLocalChanges() }
      return .noData
    }
    let syncResult = await runCloudSyncCycle()
    await reloadInboundSurfacesIfNeeded(after: syncResult)
    return syncResult
  }

  /// Adopt what a completed sync cycle changed: the outbox depth it moved, and
  /// any canonical rows it committed — without starting another sync cycle.
  ///
  /// This is the shared tail of every pass (the full refresh, the
  /// post-mutation drain, a pass the engine ran on its own), so it is where a
  /// pass's effects reach the UI. The queue-status re-read is skipped for
  /// `.noData`, which is a pass that moved nothing or a gate (sync off, no
  /// account, paused) that ran no work.
  ///
  /// Surface adoption itself needs `.newData` and a pass that changed
  /// canonical rows: both the refresh path and the drain can pull peer writes
  /// after their visible surfaces were last read. A bounded applied-kind set
  /// gets the selective executor; a change no domain bounds (a diffuse
  /// preference, or one with no attributed kind) falls back to a best-effort
  /// full local reload. A push conflict reports the exact kinds its server
  /// winner changed, while an ordinary confirmed push, or a fetched batch of
  /// records already held (this device's own pushes coming back), performs no
  /// local reload. Neither branch calls CloudKit, so adoption cannot form a
  /// sync loop.
  func reloadInboundSurfacesIfNeeded(after syncResult: MobileCloudSyncLifecycleResult) async {
    if syncResult != .noData { await refreshSyncStatus() }
    guard syncResult == .newData else { return }
    guard let report = lastCloudSyncCycleReport, report.inbound.canonicalStateChanged else {
      return
    }
    if let domains = InboundReloadScope.domains(for: report.inbound.appliedEntityTypes) {
      await reloadInboundDomains(domains)
    } else {
      // Best-effort — preserve the already-published UI if any local read fails.
      _ = await loadLocalSurfaces(clearOnFailure: false)
    }
    // Inbound apply bypasses the ordinary local-write funnel, so notify any
    // independent same-process store here; the origin guard in the
    // database-change observer keeps this already-reconciled store from
    // reloading itself.
    DatabaseChangeSignal.broadcastCommittedChangeInProcess(origin: self)
  }

  /// Load and publish every local surface from the on-disk store, managing
  /// `isLoading` across the load. Returns `false` — after surfacing the error, and
  /// (only for a non-transient failure when `clearOnFailure` is true) clearing the loaded snapshots — when a
  /// load throws. A post-sync reload passes `clearOnFailure: false` so a failed
  /// reload does not blank an already-populated UI.
  private func loadLocalSurfaces(clearOnFailure: Bool) async -> Bool {
    isLoading = true
    defer { isLoading = false }
    do {
      let loadedToday = try await core.loadToday()
      await adoptToday(loadedToday, reloadingJournal: true)
      let date = logicalTodayString
      let journalRead = weekJournal.beginRead(endingOn: weeklyReviewAnchor ?? date)
      let reviewDate = selectedReviewDate
      let reviewBeforeRead = dailyReview
      async let loadedDailyReview = core.loadDailyReview(date: reviewDate)
      async let loadedDayEvidence = try? core.loadDaySummary(date: reviewDate)
      async let loadedWeeklyReview = core.getWeeklyReviewSnapshot(weekOf: weeklyReviewAnchor)
      async let loadedWeekDigest = try? journalRead.load(from: core)
      snapshot.weeklyReview = try await loadedWeeklyReview
      // The initial Today view can appear while protected storage is still closed.
      // Read the working hours alongside the day they govern, including after sync.
      await loadWorkdayWindow()
      rescheduleLogicalDayBoundaryWake()
      // The load above opened the on-disk store, so surface any quarantine
      // recovery now — before the rest of the fan-out — rather than letting a
      // set-aside database be silent if a later load fails. A fatal open instead
      // throws into `catch` and is presented via the `unrecoverable` category.
      await surfaceDatabaseRecoveryNoticeIfNeeded()
      // The reads above suspend the main actor, so the editor may have moved or
      // been typed in since they started; adoption checks both.
      let loadedEntry = try await loadedDailyReview
      if dailyReview == reviewBeforeRead { adoptLoadedDailyReview(loadedEntry, readFor: reviewDate) }
      adoptDayReviewEvidence(await loadedDayEvidence, readFor: reviewDate)
      let rows = await loadedWeekDigest
      weekJournal.finish(journalRead, with: rows)
      let planningError = await loadPlanningSnapshotsPreservingLoadedState(date: date)
      // Keep an already-open Memory workspace fresh after an out-of-band write
      // that reaches the full refresh rather than the selective `.memory` inbound
      // path — an in-process App Intent / Shortcut or an MCP edit. Only when
      // already loaded; mirror the inbound reconcile (adopt the snapshot, prune a
      // selection/edit whose entry is gone) while leaving the composer draft the
      // user may be typing.
      if memory != nil, let loadedMemory = try? await core.loadMemory() {
        memory = loadedMemory
        let liveKeys = Set(loadedMemory.entries.map(\.key))
        if let selectedMemoryKey, !liveKeys.contains(selectedMemoryKey) {
          self.selectedMemoryKey = nil
        }
        if let memoryEditingKey, !liveKeys.contains(memoryEditingKey) {
          self.memoryEditingKey = nil
        }
      }
      await reloadArchivedHabitsIfLoaded()
      await reloadArchivedListsIfLoaded()
      if selectedTaskID == nil {
        selectedTaskID = snapshot.today.tasks.first?.id
      }
      _ = try? await publishWidgetSnapshot()
      await rescheduleReminders()
      await updateBadge()
      if let planningError {
        await presentRefreshFailure(planningError)
      } else {
        clearRefreshFailure()
      }
      invalidateAllViewOwnedData()
      return true
    } catch {
      // The store is closed while the app is in the background, and a reload
      // caught by that fails on its next read. Nothing is wrong with the data:
      // what is on screen stays, no error is raised, and the refresh that runs
      // as the app returns reads everything again.
      if DatabaseSuspension.isSuspended { return false }
      // A recovering open may have set aside a database before this failure;
      // surface the recovery notice so it isn't lost, then present the failure —
      // which, for a fatal open, is the `unrecoverable` fatal copy.
      await surfaceDatabaseRecoveryNoticeIfNeeded(readingStoredNotice: false)
      if clearOnFailure && !UserFacingError.isTemporaryDatabaseReadFailure(error) {
        clearLoadedSnapshots()
      }
      await presentRefreshFailure(error)
      return false
    }
  }

  @discardableResult
  func publishWidgetSnapshot() async throws -> WidgetSnapshot {
    guard let sourceCore = core as? any LorvexWidgetSnapshotSourceServicing else {
      throw WidgetSnapshotPublisherError.atomicSourceUnavailable
    }
    let source = try await sourceCore.loadWidgetSnapshotSource(date: nil)
    return try await widgetSnapshotPublisher.publish(source: source)
  }

  func clearLoadedSnapshots() {
    if selectedReviewDate == logicalTodayString, isSavingReview || !dailyReviewDraftMatchesLoaded {
      editingPastReviewDate = selectedReviewDate
    }
    snapshot = MobileHomeSnapshot(today: .empty, weeklyReview: nil)
    lists = nil
    habits = nil
    habitDetailsByID = [:]
    latestHabitDetailRead = [:]
    archivedHabits = []
    archivedHabitsAreLoaded = false
    archivedLists = []
    archivedListsAreLoaded = false
    separateTodayTimeline = nil
    calendarTimeline = nil
    calendarScheduledTasks = []
    if dailyReviewSave == nil, dailyReviewDraftMatchesLoaded {
      dailyReview = nil
      dailyReviewDraft = MobileDailyReviewDraft()
    }
    dayReviewEvidence = nil
    weekJournal = WeekReviewJournal()
    proposedDayTimes = nil
    selectedTaskID = nil
    captureReceipt = nil
    invalidateAllViewOwnedData()
  }

  public func submitCaptureDraft() async {
    guard canSubmitCapture else { return }
    isCapturing = true
    let tasks: [LorvexTask]
    do {
      tasks = try await submitCaptureDraftTasks()
    } catch {
      isCapturing = false
      await presentUserFacingError(error)
      return
    }

    // The receipt opens the exact rows returned by the write, even when a
    // background refresh is still waiting on the network.
    cacheTasks(tasks)
    captureDraft = MobileCaptureDraft()
    isPresentingCapture = false
    captureReceipt = MobileCaptureReceipt(tasks: tasks, lists: lists?.lists ?? [])
    isCapturing = false
    feedbackProvider.playFeedback(.captureSubmitted)
    await refreshAfterTaskCreation()
  }

  /// Each captured line becomes one task with the details its words name
  /// (see `captureTaskDraft(line:notes:)`); several lines go through one batch.
  private func submitCaptureDraftTasks() async throws -> [LorvexTask] {
    let lines = captureDraft.parsedTitles
    let drafts = try (lines.isEmpty ? [captureDraft.trimmedTitle] : lines).map {
      try captureTaskDraft(line: $0, notes: captureDraft.notes, keepOriginalTitle: captureDraft.keepsOriginalTitle)
    }
    if drafts.count == 1 {
      return [try await core.createTask(drafts[0])]
    }
    return try await core.batchCreateTasks(drafts)
  }

  public func taskIsMutating(_ id: LorvexTask.ID) -> Bool {
    mutatingTaskIDs.contains(id)
  }

  /// Whether a task mutation for `taskID` (nil = an unscoped/batch mutation)
  /// could begin right now without the re-entrancy guard rejecting it: no
  /// unscoped mutation is in flight, and — for a scoped mutation — that task is
  /// not already mutating; an unscoped one additionally requires no scoped
  /// mutation in flight.
  func canBeginTaskMutation(id taskID: LorvexTask.ID?) -> Bool {
    guard unscopedTaskMutationCount == 0 else { return false }
    guard let taskID else { return mutatingTaskIDs.isEmpty }
    return !mutatingTaskIDs.contains(taskID)
  }

  private func beginTaskMutation(id taskID: LorvexTask.ID?) -> Bool {
    guard canBeginTaskMutation(id: taskID) else { return false }
    if let taskID {
      mutatingTaskIDs.insert(taskID)
    } else {
      unscopedTaskMutationCount += 1
    }
    return true
  }

  private func endTaskMutation(id taskID: LorvexTask.ID?) {
    if let taskID {
      mutatingTaskIDs.remove(taskID)
    } else {
      unscopedTaskMutationCount = max(0, unscopedTaskMutationCount - 1)
    }
    guard canBeginTaskMutation(id: nil), !taskMutationSettleWaiters.isEmpty else { return }
    let waiters = taskMutationSettleWaiters
    taskMutationSettleWaiters = []
    for waiter in waiters { waiter.resume() }
  }

  /// Returns once no task mutation is in flight, so that work the user asked
  /// for and the re-entrancy guard would refuse (an Undo tapped while another
  /// task's write runs) can begin. Work started right after this returns, with
  /// no suspension in between, begins before any other.
  func waitUntilTaskMutationsSettle() async {
    while !canBeginTaskMutation(id: nil) {
      await withCheckedContinuation { taskMutationSettleWaiters.append($0) }
    }
  }

  /// A committed write may have no fresh Today snapshot. Keep the current
  /// snapshot in that case and still reconcile the affected tasks and views.
  @discardableResult
  func mutateTaskReturningToday(
    id taskID: LorvexTask.ID? = nil,
    affectedIDs: [LorvexTask.ID] = [],
    _ operation: () async throws -> TodaySnapshot?
  ) async -> Bool {
    guard beginTaskMutation(id: taskID) else { return false }
    var isEnded = false
    func endMutation() {
      guard !isEnded else { return }
      isEnded = true
      endTaskMutation(id: taskID)
    }
    defer { endMutation() }
    let namedIDs = stableUniqueTaskIDs(
      [taskID, selectedTaskID].compactMap { $0 } + affectedIDs)
    let placementsBefore = taskPlacements(of: namedIDs)
    do {
      if let fresh = try await operation() { await adoptToday(fresh) }
      if let taskID, let mutatedTask = try? await core.loadTask(id: taskID) {
        replaceKnownTask(mutatedTask)
      }
      // A batch mutation has no single `taskID`, so reconcile each affected task
      // into the store's cross-tab surfaces (`calendarScheduledTasks`, the task
      // cache) the same way the single-task path does — otherwise the Calendar
      // tab keeps the pre-mutation status until its own window reloads.
      for affectedID in affectedIDs where affectedID != taskID {
        if let mutated = try? await core.loadTask(id: affectedID) {
          replaceKnownTask(mutated)
        }
      }
      if let selectedTaskID, selectedTaskID != taskID,
        let selectedTask = try? await core.loadTask(id: selectedTaskID)
      {
        replaceKnownTask(selectedTask)
      }
      await reloadSurfacesAfterTaskMutation(
        ifPlacementsChangedFrom: placementsBefore, of: namedIDs)
      invalidateTaskViews()
      await reloadReviewEvidenceAfterTaskMutation()
      // The write and the reads that show it are done; the publishes below
      // reach the network and the OS, so the task's controls come back first.
      endMutation()
      await publishMobileSyncSurfaces()
      await rescheduleReminders()
      await updateBadge()
      return true
    } catch {
      await presentUserFacingError(error)
      return false
    }
  }

  @discardableResult
  func mutateTaskReturningTask(
    id taskID: LorvexTask.ID? = nil,
    _ operation: () async throws -> LorvexTask
  ) async -> Bool {
    guard beginTaskMutation(id: taskID) else { return false }
    var isEnded = false
    func endMutation() {
      guard !isEnded else { return }
      isEnded = true
      endTaskMutation(id: taskID)
    }
    defer { endMutation() }
    let namedIDs = stableUniqueTaskIDs([taskID, selectedTaskID].compactMap { $0 })
    let placementsBefore = taskPlacements(of: namedIDs)
    do {
      let updated = try await operation()
      // The write is committed. A reload that fails must not report it as
      // failed: the caller would offer the change again and apply it twice.
      if let loaded = try? await core.loadToday() { await adoptToday(loaded) }
      replaceKnownTask(updated)
      await reloadSurfacesAfterTaskMutation(
        ifPlacementsChangedFrom: placementsBefore, of: namedIDs)
      invalidateTaskViews()
      await reloadReviewEvidenceAfterTaskMutation()
      // The write and the reads that show it are done; the publishes below
      // reach the network and the OS, so the task's controls come back first.
      endMutation()
      await publishMobileSyncSurfaces()
      await rescheduleReminders()
      await updateBadge()
      return true
    } catch {
      await presentUserFacingError(error)
      return false
    }
  }
}
