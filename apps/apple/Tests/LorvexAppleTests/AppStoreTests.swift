import Foundation
import LorvexCore
import LorvexWidgetKitSupport
import Testing
import LorvexCloudSync

@testable import LorvexApple

@MainActor
@Test
func appStoreLoadsPreviewToday() async throws {
  let indexer = RecordingTaskSearchIndexer()
  let publisher = RecordingWidgetSnapshotPublisher()
  // Keep the fixed May 2026 event inside Spotlight's rolling calendar window.
  let fixtureDay = try #require(LorvexDateFormatters.iso8601.date(from: "2026-05-22T16:00:00Z"))
  let store = AppStore(
    core: try await makeSeededInMemoryCore(wallClock: { fixtureDay }),
    taskSearchIndexer: indexer,
    widgetSnapshotPublisher: publisher,
    now: { fixtureDay }
  )

  await store.refresh()
  await store.systemSearchUpdate?.value

  #expect(!store.today.tasks.isEmpty)
  #expect(store.weeklyReview != nil)
  #expect(store.lists?.lists.isEmpty == false)
  #expect(store.habits?.habits.isEmpty == false)
  // Spotlight indexes the task corpus minus abandoned work: 6 seeded tasks,
  // someday and completed included, the cancelled one dropped. The Today
  // snapshot carries only the open top-by-priority pool (3).
  #expect(store.lastSpotlightIndexedTaskCount == 5)
  #expect(store.today.tasks.count == 3)
  #expect(store.lastSpotlightIndexedCalendarEventCount > 0)
  #expect(store.lastPublishedWidgetSnapshot?.version == WidgetSnapshot.supportedVersion)
  #expect(store.lastPublishedWidgetSnapshot?.tasks.isEmpty == false)
  #expect(store.lastPublishedWidgetSnapshot?.lists.map(\.id) == store.lists?.lists.map(\.id))
  // Sync runs invisibly through the engine coordinator; with the preview core
  // (no envelope-sync support) and no CK container, no cycle report is produced.
  #expect(store.lastCloudSyncCycleReport == nil)
  let indexedCalendarEvents = store.lastSpotlightIndexedCalendarEventCount
  let diagnostics = store.appleSurfaceDiagnostics
  #expect(
    diagnostics.spotlight.value
      == "5 tasks, \(indexedCalendarEvents) calendar event\(indexedCalendarEvents == 1 ? "" : "s")"
  )
  #expect(diagnostics.taskReminders.value == "Disabled")
  // No EventKit coordinator is wired in this preview store, so no ingest runs
  // and the import status stays at its initial "Not started".
  #expect(diagnostics.calendarImport.value == "Not started")
  #expect(diagnostics.widget.value == "Published")
  #expect(diagnostics.widgetTodayTaskCount == 3)
  #expect(diagnostics.widgetGeneratedAt == LorvexDateFormatters.iso8601.date(from: "2026-05-22T16:00:00Z"))
  #expect(await indexer.lastIndexedIDs().count == store.lastSpotlightIndexedTaskCount)
  #expect(publisher.publishedSnapshots().count == 1)
}

@MainActor
@Test
func appStoreCreateTaskInListLandsInListWithoutNavigating() async throws {
  let core = try await makeSeededInMemoryCore()
  // Isolated defaults: `selection` persists, and writing it through `.standard`
  // would leak into every parallel test that reads the restored navigation.
  let suiteName = "AppStoreCreateTaskInList.\(UUID().uuidString)"
  let defaults = try #require(UserDefaults(suiteName: suiteName))
  defaults.removePersistentDomain(forName: suiteName)
  defer { defaults.removePersistentDomain(forName: suiteName) }
  let store = AppStore(core: core, defaults: defaults)
  await store.refresh()
  store.selection = .lists
  let targetList = try #require(store.lists?.lists.first)
  store.selectedListID = targetList.id
  try await store.loadSelectedListDetail()

  await store.createInlineTask("  Inline quick add  ", destination: .list(targetList.id))

  #expect(store.errorMessage == nil)
  #expect(store.selection == .lists, "inline add must not navigate away")
  let detail = try #require(store.selectedListDetail)
  #expect(detail.tasks.contains { $0.title == "Inline quick add" })

  // Whitespace-only input is a silent no-op.
  let countBefore = store.selectedListDetail?.tasks.count
  await store.createInlineTask("   ", destination: .list(targetList.id))
  #expect(store.selectedListDetail?.tasks.count == countBefore)
}

@MainActor
@Test
func appStoreClearsSelectedTaskAssistantContext() async throws {
  let core = try await makeSeededInMemoryCore()
  let task = try await core.createTask(title: "Context task", notes: "")
  _ = try await core.setTaskAINotes(taskID: task.id, notes: "Temporary assistant context")
  let store = AppStore(core: core)

  await store.refresh()
  store.selectTaskFromList(task.id)
  await store.loadSelectedTaskDetail()
  #expect(store.selectedTask?.aiNotes == "Temporary assistant context")

  let reviewed = try #require(store.selectedTask)
  await store.clearTaskAINotes(reviewing: reviewed)

  #expect(store.selectedTask?.aiNotes == nil)
  let reloaded = try await core.loadTask(id: task.id)
  #expect(reloaded.aiNotes == nil)
}

@MainActor
@Test
func appStoreClearsOnlyTheAssistantContextConfirmedInTheInspector() async throws {
  let core = try await makeSeededInMemoryCore()
  let first = try await core.createTask(title: "Draft", notes: "Personal note")
  let reviewed = try await core.setTaskAINotes(taskID: first.id, notes: "Original draft")
  let second = try await core.createTask(title: "Other task", notes: "")
  _ = try await core.setTaskAINotes(taskID: second.id, notes: "Other context")
  let store = AppStore(core: core)
  await store.refresh()
  store.selectTaskFromList(second.id)
  await store.loadSelectedTaskDetail()
  await store.clearTaskAINotes(reviewing: reviewed)
  #expect(try await core.loadTask(id: first.id).aiNotes == "Original draft")
  #expect(try await core.loadTask(id: second.id).aiNotes == "Other context")

  store.selectTaskFromList(first.id)
  await store.loadSelectedTaskDetail()
  // The database can be ahead of the inspector while confirmation is open.
  let revision = try await core.setTaskAINotes(taskID: first.id, notes: "New draft")
  await store.clearTaskAINotes(reviewing: reviewed)
  #expect(store.errorMessage != nil)
  #expect(try await core.loadTask(id: first.id).aiNotes == "New draft")

  _ = try await core.delegateTask(id: first.id, request: "Check prices")
  let returned = try await core.returnDelegatedTask(id: first.id, result: nil)
  await #expect(throws: LorvexCoreError.self) {
    try await core.clearReviewedTaskAINotes(revision)
  }
  #expect(try await core.loadTask(id: first.id).aiNotes == "New draft")
  let cleared = try await core.clearReviewedTaskAINotes(returned)
  #expect(cleared.aiNotes == nil)
  #expect(cleared.notes == "Personal note")
  #expect(cleared.delegation?.state == .returned)
}

@MainActor
@Test
func appStoreCreateTaskPlannedTodayLandsInTodayWithoutNavigating() async throws {
  let core = try await makeSeededInMemoryCore()
  let suiteName = "AppStoreCreateTaskPlannedToday.\(UUID().uuidString)"
  let defaults = try #require(UserDefaults(suiteName: suiteName))
  defaults.removePersistentDomain(forName: suiteName)
  defer { defaults.removePersistentDomain(forName: suiteName) }
  let store = AppStore(core: core, defaults: defaults)
  await store.refresh()
  store.selection = .today

  await store.createInlineTask("  Plan my morning  ", destination: .today)

  #expect(store.errorMessage == nil)
  #expect(store.selection == .today, "inline add must not navigate away")
  let created = try #require(store.today.tasks.first { $0.title == "Plan my morning" })
  #expect(created.plannedDate != nil, "the quick-added task is planned for today")
}

@MainActor
@Test
func appStorePlansScheduledTaskOnAnotherDay() async throws {
  let core = try await makeSeededInMemoryCore()
  let suiteName = "AppStoreRescheduleScheduledTask.\(UUID().uuidString)"
  let defaults = try #require(UserDefaults(suiteName: suiteName))
  defaults.removePersistentDomain(forName: suiteName)
  defer { defaults.removePersistentDomain(forName: suiteName) }
  let store = AppStore(core: core, defaults: defaults)
  await store.refresh()
  await store.createInlineTask("Drag me elsewhere", destination: .today)
  let task = try #require(store.calendarScheduledTasks?.first { $0.title == "Drag me elsewhere" })

  let tomorrow = try #require(Calendar.current.date(byAdding: .day, value: 1, to: Date()))
  await store.planTasks(ids: [task.id], on: tomorrow, time: .dayOnly)

  #expect(store.errorMessage == nil)
  let tomorrowYmd = LorvexDateFormatters.ymdUTC.string(from: PlannedDayBridge.storageDate(forLocalInstant: tomorrow))
  let onTomorrow = try await core.getScheduledTasks(from: tomorrowYmd, to: tomorrowYmd, limit: 50)
  #expect(onTomorrow.contains { $0.id == task.id })
}

@MainActor
@Test
func appStoreWeeklyReviewNavigationAnchorsAndClamps() async throws {
  let suiteName = "AppStoreWeeklyReviewNavigation.\(UUID().uuidString)"
  let defaults = try #require(UserDefaults(suiteName: suiteName))
  defaults.removePersistentDomain(forName: suiteName)
  defer { defaults.removePersistentDomain(forName: suiteName) }
  let store = AppStore(core: try await makeSeededInMemoryCore(), defaults: defaults)
  await store.refresh()
  #expect(store.isViewingCurrentWeek)
  let currentTitle = store.weeklyReview?.windowTitle

  await store.stepWeeklyReview(byWeeks: -1)
  #expect(!store.isViewingCurrentWeek)
  let anchor = try #require(store.weeklyReviewAnchor)
  #expect(store.weeklyReview?.windowTitle.contains(anchor) == true)
  #expect(store.weeklyReview?.windowTitle != currentTitle)

  // A full refresh keeps the viewed week.
  await store.refresh()
  #expect(store.weeklyReviewAnchor == anchor)

  // Stepping forward from one week back clamps to the live week.
  await store.stepWeeklyReview(byWeeks: 1)
  #expect(store.isViewingCurrentWeek)
}

@MainActor
@Test
func appStoreEditsRecentDailyReviewWithinWindow() async throws {
  let suiteName = "AppStoreEditsRecentDailyReview.\(UUID().uuidString)"
  let defaults = try #require(UserDefaults(suiteName: suiteName))
  defaults.removePersistentDomain(forName: suiteName)
  defer { defaults.removePersistentDomain(forName: suiteName) }
  let core = try await makeSeededInMemoryCore()
  let yesterday = try #require(
    LorvexDateFormatters.ymdUTCAddingDays(seedToday(), days: -1))
  _ = try await core.importDailyReview(
    date: yesterday, summary: "Yesterday's reflection", mood: 2, energyLevel: 2,
    wins: nil, blockers: nil, learnings: nil)
  let store = AppStore(core: core, defaults: defaults)
  await store.refresh()

  await store.beginEditingDailyReview(date: yesterday)
  #expect(store.dailyReviewEditingDate == yesterday)
  #expect(store.dailyReviewSummaryDraft == "Yesterday's reflection")

  // Edits save onto the anchored day, not today.
  store.dailyReviewSummaryDraft = "Amended later"
  await store.saveDailyReviewDraft()
  #expect(store.errorMessage == nil)
  let saved = try await core.loadDailyReview(date: yesterday)
  #expect(saved?.summary == "Amended later")

  // A full refresh keeps the anchor; returning home clears it.
  await store.refresh()
  #expect(store.dailyReviewEditingDate == yesterday)
  await store.endEditingDailyReview()
  #expect(store.dailyReviewEditingDate == nil)

  // Days outside the write window never anchor.
  await store.beginEditingDailyReview(date: "2020-01-01")
  #expect(store.dailyReviewEditingDate == nil)
}

@MainActor
@Test
func appStoreWorkingHoursPreferenceRoundTripsAndValidates() async throws {
  let suiteName = "AppStoreWorkingHoursPreference.\(UUID().uuidString)"
  let defaults = try #require(UserDefaults(suiteName: suiteName))
  defaults.removePersistentDomain(forName: suiteName)
  defer { defaults.removePersistentDomain(forName: suiteName) }
  let core = try await makeSeededInMemoryCore()
  let store = AppStore(core: core, defaults: defaults)

  #expect(await store.saveWorkingHoursPreference(start: "08:30", end: "16:15"))
  let loaded = await store.loadWorkingHoursPreference()
  #expect(loaded.start == "08:30")
  #expect(loaded.end == "16:15")

  // Suggested times fill the saved window.
  let proposal = try await core.proposeDayTimes(date: seedToday(addingDays: 7))
  #expect(proposal.workingHours.lowerBound == 8 * 60 + 30)

  // An inverted window is rejected and never persisted.
  #expect(await store.saveWorkingHoursPreference(start: "18:00", end: "09:00") == false)
  #expect(store.errorMessage != nil)
  let unchanged = await store.loadWorkingHoursPreference()
  #expect(unchanged.start == "08:30")
}

@MainActor
@Test
func appStoreMirrorsWizardCompletionIntoCoreSetupState() async throws {
  let suiteName = "AppStoreSetupCompletion.\(UUID().uuidString)"
  let defaults = try #require(UserDefaults(suiteName: suiteName))
  defaults.removePersistentDomain(forName: suiteName)
  defer { defaults.removePersistentDomain(forName: suiteName) }
  let core = try await makeSeededInMemoryCore()
  let store = AppStore(core: core, defaults: defaults)

  _ = try await core.setPreference(key: "timezone", value: "Pacific/Kiritimati")
  await store.markCoreSetupComplete()
  #expect(store.errorMessage == nil)
  #expect(try await core.getPreference(key: "setup_completed") == "true")
  #expect(try await core.getPreference(key: "timezone") == #""Pacific/Kiritimati""#)
  // The seeded preview core already carries working hours; completion must
  // not overwrite an existing window.
  #expect(
    try await core.getPreference(key: "working_hours")
      == #"{"end":"17:00","start":"09:00"}"#)

  // With no stored window, completion seeds the engine default.
  _ = try await core.deletePreference(key: "working_hours")
  await store.markCoreSetupComplete()
  #expect(
    try await core.getPreference(key: "working_hours")
      == #"{"end":"18:00","start":"09:00"}"#)
}

actor RecordingHabitReminderScheduler: HabitReminderScheduling {
  private var occurrences: [[DueHabitReminderOccurrence]] = []
  func replacements() -> [[DueHabitReminderOccurrence]] { occurrences }
  func replaceScheduledHabitReminders(
    for occurrences: [DueHabitReminderOccurrence]
  ) async -> TaskReminderScheduleReport {
    self.occurrences.append(occurrences)
    return .scheduled(occurrences.count)
  }
}

@MainActor
@Test
func appStoreRefreshReplansHabitReminders() async throws {
  let suiteName = "AppStoreHabitReminders.\(UUID().uuidString)"
  let defaults = try #require(UserDefaults(suiteName: suiteName))
  defaults.removePersistentDomain(forName: suiteName)
  defer { defaults.removePersistentDomain(forName: suiteName) }
  let core = try await makeSeededInMemoryCore()
  let habit = try await core.createHabit(name: "Hydrate", cue: nil, targetCount: 1)
  _ = try await core.upsertHabitReminderPolicy(
    id: habit.id,
    // An empty policy id is the create form; a non-empty id must already exist.
    policy: HabitReminderPolicy(
      id: "", habitID: habit.id, habitName: habit.name,
      reminderTime: "08:00", enabled: true, createdAt: "", updatedAt: ""))
  let scheduler = RecordingHabitReminderScheduler()
  let store = AppStore(core: core, habitReminderScheduler: scheduler, defaults: defaults)

  await store.refresh()

  let last = try #require(await scheduler.replacements().last)
  #expect(last.contains { $0.policy.habitID == habit.id && $0.policy.reminderTime == "08:00" })
  #expect(store.lastHabitReminderScheduleReport.scheduledCount == last.count)
}

@MainActor
@Test
func appStoreRefreshFailureClearsStaleLoadedState() async throws {
  let core = StubCoreService(preview: try await makeSeededInMemoryCore())
  let publisher = RecordingWidgetSnapshotPublisher()
  let suiteName = "AppStoreRefreshFailureClearsStaleLoadedState.\(UUID().uuidString)"
  let defaults = try #require(UserDefaults(suiteName: suiteName))
  defaults.removePersistentDomain(forName: suiteName)
  defer { defaults.removePersistentDomain(forName: suiteName) }
  let store = AppStore(
    core: core,
    widgetSnapshotPublisher: publisher,
    defaults: defaults
  )

  await store.refresh()
  let staleTaskID = try #require(store.today.tasks.first?.id)
  store.selectedTaskID = staleTaskID

  #expect(!store.today.tasks.isEmpty)
  #expect(store.selectedTask?.id == staleTaskID)
  #expect(store.lists != nil)
  #expect(store.selectedListID != nil)
  #expect(store.selectedListDetail != nil)
  #expect(store.habits != nil)
  #expect(store.calendarTimeline != nil)
  #expect(store.calendarScheduledTasks != nil)
  #expect(store.lastPublishedWidgetSnapshot != nil)

  core.loadTodayError = .unsupportedOperation("macOS refresh unavailable.")
  await store.refresh()

  #expect(store.today == .empty)
  #expect(store.proposedDayTimes == nil)
  #expect(store.dailyReview == nil)
  #expect(store.weeklyReview == nil)
  #expect(store.lists == nil)
  #expect(store.selectedListID == nil)
  #expect(store.selectedListDetail == nil)
  #expect(store.habits == nil)
  #expect(store.calendarTimeline == nil)
  #expect(store.calendarScheduledTasks == nil)
  #expect(store.selectedTaskID == nil)
  #expect(store.lastPublishedWidgetSnapshot == nil)
  #expect(store.errorMessage == "macOS refresh unavailable.")
}

/// A refresh runs on its own, so a failure that persists raises the alert once
/// rather than on every refresh; a success clears the latch and dismisses only
/// the refresh's own failure, never an action's error.
@MainActor
@Test
func appStoreRepeatedRefreshFailureAlertsOnce() async throws {
  let core = StubCoreService(preview: try await makeSeededInMemoryCore())
  let suiteName = "AppStoreRepeatedRefreshFailureAlertsOnce.\(UUID().uuidString)"
  let defaults = try #require(UserDefaults(suiteName: suiteName))
  defaults.removePersistentDomain(forName: suiteName)
  defer { defaults.removePersistentDomain(forName: suiteName) }
  let store = AppStore(core: core, defaults: defaults)

  core.loadTodayError = .unsupportedOperation("macOS refresh unavailable.")
  await store.refresh()
  #expect(store.errorMessage == "macOS refresh unavailable.")

  store.errorMessage = nil
  await store.refresh()
  #expect(store.errorMessage == nil)

  core.loadTodayError = nil
  await store.refresh()
  #expect(store.errorMessage == nil)

  store.errorMessage = "Couldn't save the task."
  await store.refresh()
  #expect(store.errorMessage == "Couldn't save the task.")

  store.errorMessage = nil
  core.loadTodayError = .unsupportedOperation("macOS refresh unavailable.")
  await store.refresh()
  #expect(store.errorMessage == "macOS refresh unavailable.")
}

@MainActor
@Test
func appStoreRefreshClearsStaleTodayInspectorSelection() async throws {
  let core = StubCoreService(preview: try await makeSeededInMemoryCore())
  let suiteName = "AppStoreRefreshClearsStaleTodayInspectorSelection.\(UUID().uuidString)"
  let defaults = try #require(UserDefaults(suiteName: suiteName))
  defaults.removePersistentDomain(forName: suiteName)
  defer { defaults.removePersistentDomain(forName: suiteName) }
  let store = AppStore(core: core, defaults: defaults)

  await store.refresh()
  let staleTask = try #require(store.today.tasks.first)
  store.taskDetailStorage.loadedTasksByID[staleTask.id] = staleTask
  store.selectedTaskID = staleTask.id

  core.todayOverride = TodaySnapshot(
    summary: "All clear for today",
    tasks: [],
    localChangeSequence: 42
  )

  await store.refresh()

  #expect(store.selection == .today)
  #expect(store.today.tasks.isEmpty)
  #expect(store.selectedTaskID == nil)
}

@MainActor
@Test
func reviewsNavigationClearsTaskInspectorSelection() async throws {
  let suiteName = "ReviewsNavigationClearsTaskInspectorSelection.\(UUID().uuidString)"
  let defaults = try #require(UserDefaults(suiteName: suiteName))
  defaults.removePersistentDomain(forName: suiteName)
  defer { defaults.removePersistentDomain(forName: suiteName) }
  let store = AppStore(core: try await makeSeededInMemoryCore(), defaults: defaults)

  await store.refresh()
  store.selectedTaskID = try #require(store.today.tasks.first?.id)

  store.selection = .reviews

  #expect(store.selectedTaskID == nil)
}

@Test
func lorvexCoreRuntimeFactorySelectsSharedAppleRuntimeFromEnvironment() {
  // Production default (no/unknown override) is the on-disk Swift core.
  #expect(LorvexCoreRuntimeFactory.make(environment: [:]) is SwiftLorvexCoreService)
  #expect(
    LorvexCoreRuntimeFactory.make(environment: [
      "LORVEX_APPLE_CORE": "swift",
      "LORVEX_APPLE_DB_PATH": "/tmp/lorvex-mobile.db",
    ]) is SwiftLorvexCoreService)
  // `LORVEX_APPLE_CORE` never selects a fixture; tests construct fixtures directly.
  #expect(
    LorvexCoreRuntimeFactory.make(environment: ["LORVEX_APPLE_CORE": "inmemory"])
      is SwiftLorvexCoreService)
  #expect(
    LorvexCoreRuntimeFactory.make(environment: ["LORVEX_APPLE_CORE": "preview"])
      is SwiftLorvexCoreService)
}

@MainActor
@Test
func refreshReadsDiagnosticsOnlyWhileSettingsShowsThem() async throws {
  let core = StubCoreService(preview: try await makeSeededInMemoryCore())
  let store = AppStore(core: core)

  await store.refresh()
  #expect(core.loadRuntimeDiagnosticsCallCount == 0)
  #expect(store.runtimeDiagnostics == nil)

  store.showsRuntimeDiagnostics = true
  await store.refresh()
  #expect(core.loadRuntimeDiagnosticsCallCount == 1)
  #expect(store.runtimeDiagnostics?.setup.setupCompleted == true)
  #expect(store.runtimeDiagnostics?.sync.backend == "unknown")

  core.loadRuntimeDiagnosticsError = .unsupportedOperation("Diagnostics unavailable.")
  await store.refresh()
  #expect(store.runtimeDiagnostics != nil, "A failed read keeps what Settings shows")
}

@MainActor
@Test
func appStoreDiagnosticsReloadFailureSurfacesError() async throws {
  let core = StubCoreService(preview: try await makeSeededInMemoryCore())
  let store = AppStore(core: core)

  core.loadRuntimeDiagnosticsError = .unsupportedOperation("Diagnostics unavailable.")

  await store.loadRuntimeDiagnostics()

  #expect(store.errorMessage == "Diagnostics unavailable.")
}

@MainActor
@Test
func replaceCorePropagatesNewCoreToDetachedWindowStores() async throws {
  let store = AppStore(core: try await makeSeededInMemoryCore())
  await store.refresh()
  let first = try #require(store.today.tasks.first)

  let detached = store.makeDetachedWindowStore()
  await detached.loadDetachedTaskWindow(taskID: first.id)

  let newCore = try await makeSeededInMemoryCore()
  await store.replaceCore(newCore)

  // The detached window store adopted the new database instead of continuing to
  // write to the old one. (Identity computed outside `#expect` to avoid a
  // swift-frontend crash expanding an `as AnyObject` cast inside the macro.)
  let adoptedNewCore =
    ObjectIdentifier(detached.core as AnyObject) == ObjectIdentifier(newCore as AnyObject)
  #expect(adoptedNewCore)
}

@MainActor
@Test
func startLifetimeObserversStartsObserversOnceAndIsIdempotent() async throws {
  let store = AppStore(core: try await makeSeededInMemoryCore())
  #expect(store.lifetimeObserverTasks.isEmpty)

  store.startLifetimeObserversIfNeeded()
  // Remote-change, EventKit, notification-action-error, app-activation,
  // intent-handoff, unified database-change, CloudKit-account-change, calendar-day-change, and
  // time-zone-change observers; plus the one-shot interrupted CloudKit
  // deletion-cleanup retry.
  #expect(store.lifetimeObserverTasks.count == 10)

  // A second call (e.g. the main window reopening) must not double-start.
  store.startLifetimeObserversIfNeeded()
  #expect(store.lifetimeObserverTasks.count == 10)

  for task in store.lifetimeObserverTasks { task.cancel() }
}
