import LorvexCloudSync
import LorvexCore
import LorvexWidgetKitSupport

extension MobileStore {
  /// Open what the user requested even when the foreground sync is waiting for iCloud.
  public func refreshOnActivation() async {
    applyPendingIntentHandoff()
    await refresh()
    #if DEBUG
      restoreSuggestionReceiver()
      await refreshSharedSuggestions()
    #endif
  }

  @discardableResult
  public func refresh() async -> MobileCloudSyncLifecycleResult {
    await refreshFlight.run {
      guard !DatabaseSuspension.isSuspended else { return .noData }
      let signpost = LorvexSignpost.begin(.refreshTotal)
      defer { LorvexSignpost.end(signpost) }
      guard await readLocalSurfaces(.workspace) else { return .failed }
      guard !DatabaseSuspension.isSuspended, !isDataImportRunning else { return .noData }
      return await runCloudSyncCycle(adoptingInbound: true)
    }
  }

  /// Reads again the surfaces that show a committed write, or every surface
  /// when `scope` is nil, then hands the write to iCloud.
  func refreshAfterDatabaseChange(
    _ scope: LocalChangeScope? = nil
  ) async -> MobileCloudSyncLifecycleResult {
    guard !DatabaseSuspension.isSuspended else { return .noData }
    // A shortcut or another process can commit a task without going
    // through this store's capture or edit actions.
    if scope?.changesSearchedTasks != false { scheduleTaskSearchUpdate() }
    // A failed refresh may have left any surface empty.
    if let scope, surfacedRefreshFailureMessage == nil {
      await runLocalRetentionMaintenance()
      _ = await readLocalSurfaces(.inbound(scope.domains))
      await refreshSyncStatus()
    } else {
      guard await readLocalSurfaces(.workspace) else { return .failed }
    }
    if !DatabaseSuspension.isSuspended, !isDataImportRunning, cloudSyncMode == .live {
      await cloudSyncController?.scheduleLocalChanges()
    }
    return .noData
  }

  private func readLocalSurfaces(_ request: MobileSurfaceRead) async -> Bool {
    guard !isLocalDataResetRunning else { return false }
    pendingSurfaceRead = pendingSurfaceRead?.merged(with: request) ?? request
    return await localSurfaceFlight.run {
      let next = pendingSurfaceRead ?? request
      pendingSurfaceRead = nil
      switch next {
      case .workspace:
        guard !DatabaseSuspension.isSuspended else { return true }
        await runLocalRetentionMaintenance()
        guard await loadLocalSurfaces(clearOnFailure: true) else { return false }
        await refreshSyncStatus()
        startDailyBackupIfDue()
        return true
      case .inbound(let domains?):
        await reloadInboundDomains(domains)
        return true
      case .inbound(nil):
        return await loadLocalSurfaces(clearOnFailure: false)
      }
    }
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
  func reloadInboundSurfacesIfNeeded(
    after syncResult: MobileCloudSyncLifecycleResult, report: CloudSyncCycleReport? = nil
  ) async {
    if syncResult != .noData { await refreshSyncStatus() }
    guard syncResult == .newData, let report, report.inbound.canonicalStateChanged else { return }
    let domains = InboundReloadScope.domains(for: report.inbound.appliedEntityTypes)
    // Publish committed peer tasks even if the app never leaves the
    // foreground. An unattributed repair can also affect search results.
    if domains == nil || report.inbound.appliedEntityTypes.contains(.task) {
      scheduleTaskSearchUpdate()
    }
    _ = await readLocalSurfaces(.inbound(domains))
    // Inbound apply bypasses the ordinary local-write funnel, so notify any
    // independent same-process store here; the origin guard in the
    // database-change observer keeps this already-reconciled store from
    // reloading itself.
    DatabaseChangeSignal.broadcastCommittedChangeInProcess(origin: self)
  }

  /// Reads and shows what Today draws around its tasks, right before the tasks
  /// appear. Whatever another read brought meanwhile is newer and stays.
  private func firstRead(on day: String?) async -> TodayFirstRead? {
    guard let day else { return nil }
    let (hadHabits, hadLists) = (habits != nil, lists != nil)
    let read = await core.loadTodayFirstRead(day: day)
    await loadWorkdayWindow()
    if habits == nil { habits = read.habits }
    if lists == nil { lists = read.lists }
    if doneTodayTasks.isEmpty, let done = read.doneToday {
      doneTodayTasks = done
      doneTodayCount = done.count
    }
    let window = calendarWindowToReload
    if calendarTimeline == nil, let timeline = read.timeline, let tasks = read.scheduledTasks,
      window == nil || (window?.from == read.from && window?.to == read.to)
    {
      calendarTimeline = timeline
      calendarScheduledTasks = tasks
    }
    return read.leavingOut(habits: hadHabits, lists: hadLists)
  }

  /// When an empty day fills in, present the first tappable tasks together
  /// with the appointment above them. Waiting for the full calendar window
  /// would move the rows under a finger. Never move the browsed window.
  func adoptReloadedToday(
    _ updated: TodaySnapshot, refreshingCalendar: Bool, reloadingJournal: Bool = false
  ) async {
    if refreshingCalendar, snapshot.today.tasks.isEmpty, !updated.tasks.isEmpty, let day = updated.logicalDay {
      let previous = snapshot.today
      let token = calendarTimelineLoadToken
      let agenda = try? await core.loadCalendarTimeline(from: day, to: day)
      guard snapshot.today == previous else { return }
      if let agenda, token == calendarTimelineLoadToken {
        separateTodayTimeline = agenda
      }
    }
    await adoptToday(updated, reloadingJournal: reloadingJournal)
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
      let first = snapshot.today == .empty ? await firstRead(on: loadedToday.logicalDay) : nil
      await adoptReloadedToday(loadedToday, refreshingCalendar: first == nil, reloadingJournal: true)
      if todayLoadFailure != nil { todayLoadFailure = nil }
      let date = logicalTodayString
      let weeklyAnchor = weeklyReviewAnchor
      let journalRead = weekJournal.beginRead(endingOn: weeklyAnchor ?? date)
      let reviewDate = selectedReviewDate
      let reviewBeforeRead = dailyReview
      async let loadedDailyReview = core.loadDailyReview(date: reviewDate)
      async let loadedDayEvidence = try? core.loadDaySummary(date: reviewDate)
      async let loadedWeeklyReview = core.getWeeklyReviewSnapshot(weekOf: weeklyAnchor)
      async let loadedWeekDigest = try? journalRead.load(from: core)
      let weeklyActivity = try await loadedWeeklyReview
      if weeklyReviewAnchor == weeklyAnchor { snapshot.weeklyReview = weeklyActivity }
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
      if DailyReviewEntry.canAdoptRead(loadedEntry, over: dailyReview, startedFrom: reviewBeforeRead) {
        adoptLoadedDailyReview(loadedEntry, readFor: reviewDate)
      }
      adoptDayReviewEvidence(await loadedDayEvidence, readFor: reviewDate)
      let rows = await loadedWeekDigest
      weekJournal.finish(journalRead, with: rows)
      let planningError = await loadPlanningSnapshotsPreservingLoadedState(date: date, after: first)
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
          self.memoryDraftOriginal = nil
        }
      }
      await reloadArchivedHabitsIfLoaded()
      await reloadArchivedListsIfLoaded()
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
      todayLoadFailure = holdsNoDay ? userFacingMessage(for: error) : nil
      await presentRefreshFailure(error)
      return false
    }
  }

  /// True until Today has been read, and again when a failed load cleared it.
  /// The page then draws no day: an unread one would say nothing is planned.
  var holdsNoDay: Bool { snapshot.today == .empty }

  @discardableResult
  func publishWidgetSnapshot() async throws -> WidgetSnapshot {
    guard let sourceCore = core as? any LorvexWidgetSnapshotSourceServicing else {
      throw WidgetSnapshotPublisherError.atomicSourceUnavailable
    }
    let source = try await sourceCore.loadWidgetSnapshotSource(
      date: nil, includesNextDay: widgetSnapshotPublisher.wantsNextDay)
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
    dismissSuggestedDayTimes()
    selectedTaskID = nil
    captureReceipt = nil
    invalidateAllViewOwnedData()
  }

  /// Empties ``captureDraft`` and closes the capture sheet, which shows the
  /// draft as it stood (``closingCaptureDraft``) until it is gone.
  func closeCaptureEmptyingDraft() {
    closingCaptureDraft = captureDraft
    captureDraft = MobileCaptureDraft()
    isPresentingCapture = false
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
    closeCaptureEmptyingDraft()
    captureReceipt = MobileCaptureReceipt(tasks: tasks, lists: lists?.lists ?? [])
    isCapturing = false
    feedbackProvider.playFeedback(.captureSubmitted)
    await refreshAfterTaskCreation()
  }

  private func submitCaptureDraftTasks() async throws -> [LorvexTask] {
    let plan = captureDraft.plan
    let lines = plan.titles
    let drafts = try (lines.isEmpty ? [captureDraft.trimmedTitle] : lines).map {
      try captureTaskDraft(line: $0, notes: plan.notes, keepOriginalTitle: captureDraft.keepsOriginalTitle)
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
    changesSearch: Bool = false,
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
      let fresh = try await operation()
      // Finishing or reopening a series can also create or remove its next task.
      if changesSearch { scheduleTaskSearchUpdate() }
      if let fresh { await adoptToday(fresh) }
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
    onFailure: ((any Error) -> Void)? = nil,
    _ operation: () async throws -> LorvexTask?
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
      let previous = taskID.flatMap(resolveTask)
      guard let updated = try await operation() else { return false }
      if previous?.title != updated.title || previous?.dueDate != updated.dueDate {
        scheduleTaskSearchUpdate()
      }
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
      if let onFailure {
        onFailure(error)
        await recordActionFailure(error)
      } else {
        await presentUserFacingError(error)
      }
      return false
    }
  }
}

/// A workspace read covers every inbound domain and also runs local maintenance.
/// Unknown inbound kinds require a full best-effort read.
enum MobileSurfaceRead {
  case workspace
  case inbound(Set<InboundReloadDomain>?)

  func merged(with other: Self) -> Self {
    switch (self, other) {
    case (.workspace, _), (_, .workspace): .workspace
    case (.inbound(let lhs?), .inbound(let rhs?)): .inbound(lhs.union(rhs))
    default: .inbound(nil)
    }
  }
}
