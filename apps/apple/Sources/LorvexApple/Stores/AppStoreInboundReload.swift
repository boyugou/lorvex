import Foundation
import LorvexCore

extension AppStore {
  /// Reload only the surfaces an inbound sync's applied entity kinds can affect,
  /// after the last local pass loaded every surface from the PRE-apply state.
  /// A completed sync cycle calls this when no local pass is running (see
  /// `reconcileSurfacesAfterCompletedCloudSyncCycle`) instead of a full reload,
  /// so a habits-only push re-reads habits without touching the task workspace
  /// / lists / calendar / reviews.
  ///
  /// Contracts it honors:
  /// - **Best-effort per surface.** A transient read failure keeps the value the
  ///   fan-out loaded moments ago rather than blanking it — unlike
  ///   `performLocalRefresh`, whose full reload owns the clear-on-failure
  ///   semantics.
  /// - **No re-entrant cycle.** It runs INSIDE `runCloudSyncCycle`, so it must
  ///   not itself run or await one; it republishes the widget, and the badge
  ///   with it, without starting a sync pass.
  /// - **Single-flight task reload.** Task reloads route through
  ///   `reloadTaskWorkspaceIfLoaded()`, preserving the workspace's coalescing
  ///   guard so a concurrent local mutation's awaited reload still wins.
  ///
  /// Derived surfaces (reminders, badge, widget, task Spotlight) are recomputed
  /// from whichever primary domains reloaded. Content Spotlight (lists / habits /
  /// reviews / the wide calendar horizon) is deliberately left to the next full
  /// refresh: it is a background search index whose lag never shows stale UI, and
  /// reindexing it here would re-read the whole calendar horizon on every push.
  func performSelectiveInboundReload(_ domains: Set<InboundReloadDomain>) async {
    // Capture editor cleanliness before ANY awaited read can replace a
    // task-bearing surface. Otherwise a clean draft is compared against the
    // peer-updated task and falsely becomes "dirty", suppressing adoption of
    // the very remote change this reload is meant to surface.
    let taskDetailReload = taskDetailReloadSnapshot()

    // Refresh Today first when requested because it carries the authoritative
    // product logical day/timezone used by every later day-scoped read.
    if domains.contains(.today), let loaded = try? await core.loadToday() {
      await flushDailyReviewDraftBeforeLogicalDayChange(to: loaded.logicalDay)
      today = loaded
    }
    let date = logicalTodayDateString
    let reloadsTaskBearingDomain =
      !domains.isDisjoint(with: [.today, .tasks, .lists, .calendar])
    // Exhaustive per-domain dispatch. The `switch` has no `default`, so a new
    // `InboundReloadDomain` case fails to compile until this executor handles it
    // (a real reload or a documented no-op). Iterating `allCases` keeps every case
    // present in the switch regardless of the requested set; `where` skips the
    // domains this reload didn't touch.
    for domain in InboundReloadDomain.allCases where domains.contains(domain) {
      switch domain {
      case .today:
        break  // Loaded above so dependent domains share its exact logical day.
      case .tasks:
        await reloadTaskWorkspaceIfLoaded()
      case .lists:
        let scopeAtRead = taskWorkspaceListScopeID
        let active = try? await core.loadLists()
        let archived = try? await core.loadArchivedLists()
        if let active { lists = active }
        if let archived { archivedLists = archived }
        reconcileTaskWorkspaceListScope(scopeAtRead, active: active, archived: archived)
        // An archived list stays a valid selection; reconcile against active +
        // archived before falling back to the first active list.
        let knownListIDs = (lists?.lists ?? []).map(\.id) + orderedArchivedLists.map(\.id)
        if selectedListID == nil || !knownListIDs.contains(where: { $0 == selectedListID }) {
          selectedListID = lists?.lists.first?.id
        }
        try? await loadSelectedListDetail(
          preservingTaskSelection: taskDetailReload.selectedTaskID)
      case .calendar:
        // Reload whatever window is on screen at its own span (day/week/month).
        // Neither a synced record nor a local write changes the system calendars;
        // the EventKit observer fetches them when they change.
        try? await refreshCurrentCalendarTimeline(ingestingEventKit: false)
      case .reviews:
        // Merge fresh values into the untouched fields of the daily-review draft.
        let reviewDate = dailyReviewEditorDate
        let reviewBeforeRead = dailyReview
        // do/catch, not `try?`: the read returns an optional whose `nil` is a
        // legitimate remote CLEAR that must be reflected. `try?` would fold that
        // nil into the failure case and keep a stale review. Only a thrown read
        // error keeps the old value.
        do {
          let loaded = try await core.loadDailyReview(date: reviewDate)
          if DailyReviewEntry.canAdoptRead(loaded, over: dailyReview, startedFrom: reviewBeforeRead) {
            adoptLoadedDailyReview(loaded, readFor: reviewDate)
          }
        } catch {}
        await reloadViewedWeekActivity()
        let evidenceDate = selectedReviewDate
        if let loaded = try? await core.loadDaySummary(date: evidenceDate) {
          adoptDayReviewEvidence(loaded, readFor: evidenceDate)
        }
        await reloadWeekReviewDigestKeepingOnFailure()
      case .habits:
        if let loaded = try? await core.loadHabits(date: date) { habits = loaded }
        await loadAllHabitStats()
        await reloadArchivedHabitsIfLoaded()
        closeHabitInspectorIfHabitIsGone()
        await reloadSelectedHabitDetailIfLoaded()
      case .memory:
        if let loaded = try? await core.loadMemory() {
          adoptReloadedMemoryPreservingDraft(loaded)
        }
      case .diagnostics:
        runtimeDiagnostics = (try? await core.loadRuntimeDiagnostics()) ?? runtimeDiagnostics
      }
    }
    // Drop an inspector selection a remote change made invalid, the same way the
    // full fan-out does — only when a task-bearing surface actually reloaded.
    if reloadsTaskBearingDomain {
      await refreshSelectedTaskRecord()
      reconcileSelectedTaskAfterRefresh(
        preservingDirtyTaskID: dirtyTaskIDToPreserve(after: taskDetailReload))
    }

    // Derived surfaces, each from its own read as in the refresh fan-out, so a
    // failed read leaves only that surface as it was.
    if domains.contains(.tasks) {
      await reindexTasksForSpotlight()
    }
    if InboundReloadScope.recomputesReminders(domains) {
      await rescheduleReminders()
    }
    // The badge's domains are a subset of the widget's, so a reload that
    // recounts the badge also republishes the widget and shares its read.
    if InboundReloadScope.recomputesBadge(domains) {
      await publishWidgetSnapshotAndUpdateBadge()
    } else if InboundReloadScope.republishesWidget(domains) {
      try? await publishWidgetSnapshot()
    }
    // A clean inspector adopts changed peer fields. Re-evaluate dirtiness after
    // all derived-surface awaits so typing begun mid-reload is never clobbered.
    if reloadsTaskBearingDomain,
      dirtyTaskIDToPreserve(after: taskDetailReload) != selectedTaskID
    {
      syncSelectedTaskDraft(force: true)
    }
    if reloadsTaskBearingDomain {
      taskDataGeneration &+= 1
    }
    if InboundReloadScope.refreshesReviewReads(domains) {
      reviewReadGeneration &+= 1
    }
  }
}
