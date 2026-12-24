import CoreSpotlight
import Foundation
import LorvexCore
import Testing

@testable import LorvexMobile

/// The system's search on a phone that is busy with something else.
private struct SilentSearch: TaskSearchIndexing {
  func replaceIndexedTasks(_ tasks: [TaskSearchIndexEntry]) async throws {
    try await Task.sleep(for: .seconds(3600))
  }
}

private actor SearchRecorder: TaskSearchIndexing, ContentSearchIndexing {
  private let eventGate: ReviewGate?
  private let taskEraseGate: ReviewGate?
  private(set) var eventWrites = 0

  init(eventGate: ReviewGate? = nil, taskEraseGate: ReviewGate? = nil) {
    self.taskEraseGate = taskEraseGate
    self.eventGate = eventGate
  }

  private(set) var tasks: [String] = []
  private(set) var lists: [String] = []
  private(set) var habits: [String] = []
  private(set) var events: [String] = []

  func replaceIndexedTasks(_ tasks: [TaskSearchIndexEntry]) async {
    if tasks.isEmpty { await taskEraseGate?.hold() }
    self.tasks = tasks.map(\.title)
  }
  func replaceIndexedLists(_ lists: [LorvexList]) { self.lists = lists.map(\.name) }
  func replaceIndexedHabits(_ habits: [LorvexHabit]) { self.habits = habits.map(\.name) }
  func replaceIndexedDailyReview(_ review: DailyReviewEntry?) {}
  func replaceIndexedCalendarEvents(_ events: [CalendarSearchIndexEntry]) async {
    eventWrites += 1
    await eventGate?.hold()
    self.events = events.map(\.title)
  }

  func sawTasks(_ expected: [String]) async throws -> Bool {
    let deadline = ContinuousClock.now + .seconds(3)
    while tasks != expected && ContinuousClock.now < deadline {
      try await Task.sleep(for: .milliseconds(10))
    }
    return tasks == expected
  }
}

@Suite("The iPhone app in the system's search")
@MainActor
struct MobileSystemSearchTests {
  private let recorder = SearchRecorder()

  private func makeStore() throws -> MobileStore {
    MobileStore(
      core: try SwiftLorvexCoreService.inMemory(), taskSearchIndexer: recorder, contentSearchIndexer: recorder)
  }

  private func addDentist(_ store: MobileStore) async throws -> CalendarTimelineEvent {
    try await store.core.createCalendarEvent(
      title: "Dentist", startDate: store.logicalTodayString, endDate: nil, startTime: "09:00", endTime: "09:30",
      allDay: false, location: nil, notes: nil, recurrence: nil, timezone: nil, url: nil, color: nil,
      eventType: nil, personName: nil, attendees: nil)
  }

  @Test("Tasks, lists, habits and events become findable, and what was cancelled does not")
  func update() async throws {
    let store = try makeStore()
    _ = try await store.core.createTask(TaskCreateDraft(title: "Book the ferry"))
    let cancelled = try await store.core.createTask(TaskCreateDraft(title: "Call the plumber"))
    _ = try await store.core.cancelTask(id: cancelled.id)
    _ = try await store.core.createHabit(
      name: "Stretch", cue: "After breakfast", icon: nil, color: nil, targetCount: 1, cadence: .daily,
      milestoneTarget: nil)
    _ = try await addDentist(store)
    await store.updateSystemSearch()
    #expect(await recorder.tasks == ["Book the ferry"])
    #expect(await recorder.events == ["Dentist"])
    #expect(await recorder.habits == ["Stretch"])
    #expect(await !recorder.lists.isEmpty)
  }

  @Test(
    "Leaving the app replaces a cancelled task while the launch calendar write is still pending",
    .timeLimit(.minutes(1)))
  func slowCalendar() async throws {
    let gate = ReviewGate()
    let index = SearchRecorder(eventGate: gate)
    let store = MobileStore(
      core: try SwiftLorvexCoreService.inMemory(), taskSearchIndexer: index, contentSearchIndexer: index)
    let old = try await store.core.createTask(TaskCreateDraft(title: "Book the ferry"))
    _ = try await addDentist(store)
    let launch = Task { await store.updateSystemSearch() }
    await gate.waitUntilHeld()
    try #require(await index.sawTasks(["Book the ferry"]))

    _ = try await store.core.cancelTask(id: old.id)
    _ = try await store.core.createTask(TaskCreateDraft(title: "Book the train"))
    let leaving = Task { await store.updateSystemSearch() }
    #expect(try await index.sawTasks(["Book the train"]))
    #expect(await index.eventWrites == 1)

    await gate.release()
    await launch.value
    await leaving.value
    #expect(await index.tasks == ["Book the train"])
    #expect(await index.events == ["Dentist"])
    #expect(await index.eventWrites == 2)
  }

  @Test("Erase waits for outstanding calendar writes even after the tasks are current", .timeLimit(.minutes(1)))
  func outstandingCalendarAtReset() async throws {
    let gate = ReviewGate()
    let index = SearchRecorder(eventGate: gate)
    let store = MobileStore(
      core: try SwiftLorvexCoreService.inMemory(), taskSearchIndexer: index, contentSearchIndexer: index)
    _ = try await store.core.createTask(TaskCreateDraft(title: "Book the ferry"))
    _ = try await addDentist(store)
    let launch = Task { await store.updateSystemSearch() }
    await gate.waitUntilHeld()
    try #require(await index.sawTasks(["Book the ferry"]))
    store.isLocalDataResetRunning = true
    await #expect(throws: MobileStore.SearchCleanupFailure.unresponsive) {
      try await store.clearSystemSearch(deadline: .milliseconds(50))
    }
    #expect(await index.tasks == ["Book the ferry"])
    await gate.release()
    await launch.value
    try await store.clearSystemSearch()
    #expect(await index.tasks.isEmpty)
    #expect(await index.events.isEmpty)
  }

  @Test("A change shows without waiting for the system's search", .timeLimit(.minutes(1)))
  func readingAChangeDoesNotWaitForTheSearch() async throws {
    let store = MobileStore(core: try SwiftLorvexCoreService.inMemory(), taskSearchIndexer: SilentSearch())
    _ = try await store.core.createTask(
      TaskCreateDraft(
        title: "Book the ferry", plannedDate: LorvexDateFormatters.ymdUTC.date(from: store.logicalTodayString)))
    _ = await store.refreshAfterDatabaseChange()
    #expect(store.snapshot.today.tasks.map(\.title) == ["Book the ferry"])
    await store.reloadInboundDomains([.tasks, .lists, .habits, .calendar])
  }

  @Test("A slow task erase lets the other indexes clear but keeps the wipe waiting", .timeLimit(.minutes(1)))
  func independentCleanup() async throws {
    let gate = ReviewGate()
    let index = SearchRecorder(taskEraseGate: gate)
    let store = MobileStore(
      core: try SwiftLorvexCoreService.inMemory(), taskSearchIndexer: index, contentSearchIndexer: index)
    _ = try await store.core.createTask(TaskCreateDraft(title: "Return a book"))
    _ = try await addDentist(store)
    await store.updateSystemSearch()
    try #require(await index.events == ["Dentist"])
    store.isLocalDataResetRunning = true
    var finished = false
    let cleanup = Task {
      try await store.clearSystemSearch()
      finished = true
    }
    await gate.waitUntilHeld()
    let deadline = ContinuousClock.now + .seconds(3)
    while await !index.events.isEmpty && ContinuousClock.now < deadline {
      try await Task.sleep(for: .milliseconds(10))
    }
    #expect(await index.events.isEmpty)
    #expect(await index.tasks == ["Return a book"])
    #expect(!finished)
    await gate.release()
    try await cleanup.value
    #expect(await index.tasks.isEmpty)
    #expect(finished)
  }

  @Test("Erasing this device's data empties the system's search too")
  func clear() async throws {
    let store = try makeStore()
    _ = try await store.core.createTask(TaskCreateDraft(title: "Book the ferry"))
    _ = try await addDentist(store)
    await store.updateSystemSearch()
    try await store.clearSystemSearch()
    #expect(await recorder.tasks.isEmpty)
    #expect(await recorder.lists.isEmpty)
    #expect(await recorder.habits.isEmpty)
    #expect(await recorder.events.isEmpty)
  }

  @Test("An unresponsive search service aborts cleanup instead of trapping Settings", .timeLimit(.minutes(1)))
  func cleanupTimesOut() async throws {
    let store = MobileStore(core: try SwiftLorvexCoreService.inMemory(), taskSearchIndexer: SilentSearch())
    await #expect(throws: MobileStore.SearchCleanupFailure.unresponsive) {
      try await store.clearSystemSearch(deadline: .milliseconds(50))
    }
  }

  @Test("A background trigger during an erase cannot republish the old workspace")
  func searchStaysEmptyUntilCutover() async throws {
    let store = try makeStore()
    _ = try await store.core.createTask(TaskCreateDraft(title: "Return a book"))
    _ = try await addDentist(store)
    store.isLocalDataResetRunning = true
    await store.updateSystemSearch()
    #expect(await recorder.tasks.isEmpty)
    #expect(await recorder.events.isEmpty)
    #expect(await recorder.lists.isEmpty)
    store.isLocalDataResetRunning = false
    await store.updateSystemSearch()
    #expect(await recorder.tasks == ["Return a book"])
  }

  @Test("A chosen result opens its task")
  func open() async throws {
    let store = try makeStore()
    let task = try await store.core.createTask(TaskCreateDraft(title: "Book the ferry"))
    let activity = NSUserActivity(activityType: CSSearchableItemActionType)
    activity.userInfo = [CSSearchableItemActivityIdentifier: "lorvex-task:\(task.id)"]
    store.continueSearchResultActivity(activity)
    #expect(store.routePath == [.task(task.id)])
  }

  @Test("Going on in the app opens the Tasks home on the same words")
  func searchInApp() async throws {
    let store = try makeStore()
    store.tasksRoutePath = [.workspace(.habits)]
    store.openTaskSearch(for: " ")
    #expect(store.selectedTab == .today)
    store.openTaskSearch(for: "ferry")
    #expect(store.selectedTab == .tasks)
    #expect(store.tasksRoutePath.isEmpty)
    #expect(store.pendingTaskSearch == "ferry")
  }

  @Test("A chosen event opens over its day in the calendar")
  func openEvent() async throws {
    let store = try makeStore()
    let event = try await addDentist(store)
    let load = store.applyRouteNavigation(.event(event.eventID))
    #expect(store.selectedTab == .calendar)
    await load?()
    #expect(store.calendarPendingDayKey == event.startDate)
    #expect(store.calendarLinkedEvent?.title == "Dentist")
  }

  @Test("A missing event offers search without leaving the previous event open")
  func missingEvent() async throws {
    let store = try makeStore()
    let event = try await addDentist(store)
    await store.applyRouteNavigation(.event(event.eventID))?()
    try #require(store.calendarLinkedEvent != nil)
    await store.applyRouteNavigation(.event("no-longer-here"))?()
    #expect(store.calendarLinkedEvent == nil)
    #expect(store.calendarLinkFailure == .missing)
    store.openPrimaryShortcutTab(.today)
    #expect(store.calendarLinkFailure == nil)
  }

  @Test("A failed calendar read can retry the same event rather than reporting it missing")
  func retryEvent() async throws {
    let core = StubCoreService(preview: try await makeSeededInMemoryCore())
    core.forwardsCalendarCreates = true
    let store = MobileStore(core: core)
    let event = try await addDentist(store)
    core.loadCalendarTimelineError = .unsupportedOperation("Injected timeline failure")
    await store.applyRouteNavigation(.event(event.eventID))?()
    #expect(store.calendarLinkFailure == .unavailable(event.eventID))
    core.loadCalendarTimelineError = nil
    await store.applyRouteNavigation(.event(event.eventID))?()
    #expect(store.calendarLinkFailure == nil)
    #expect(store.calendarLinkedEvent?.eventID == event.eventID)
  }

  @Test("An older event read cannot take over a second link into Calendar", .timeLimit(.minutes(1)))
  func slowEvent() async throws {
    let core = StubCoreService(preview: try await makeSeededInMemoryCore())
    core.forwardsCalendarCreates = true
    let store = MobileStore(core: core)
    let event = try await addDentist(store)
    let gate = ReviewGate()
    core.loadCalendarTimelineGate = { _, _ in await gate.hold() }
    let first = store.applyRouteNavigation(.event(event.eventID))
    let reading = Task { await first?() }
    await gate.waitUntilHeld()
    core.loadCalendarTimelineGate = nil
    await store.applyRouteNavigation(.event("missing"))?()
    await gate.release()
    await reading.value
    #expect(store.calendarLinkFailure == .missing)
    #expect(store.calendarLinkedEvent == nil)
    #expect(store.calendarPendingDayKey == nil)
  }

  @Test("Leaving Calendar cancels an older link even after returning")
  func leaveCalendar() async throws {
    let store = try makeStore()
    let load = store.applyRouteNavigation(.event("missing"))
    store.selectedTab = .today
    store.selectedTab = .calendar
    await load?()
    #expect(store.calendarLinkFailure == nil)
  }

  @Test("An incoming event waits for the open draft, then only the newest link opens")
  func draftSurvivesEventLink() async throws {
    let store = try makeStore()
    let event = try await addDentist(store)
    store.beginCalendarEditing()
    store.calendarDraft.title = "Keep my changes"
    await store.applyRouteNavigation(.event("old"))?()
    await store.applyRouteNavigation(.event(event.eventID))?()
    #expect(store.calendarDraft.title == "Keep my changes")
    #expect(store.calendarLinkedEvent == nil)
    #expect(store.calendarLinkFailure == nil)
    #expect(store.selectedTab == .today)
    store.endCalendarEditing()
    #expect(try await waitForUIState { store.calendarLinkedEvent?.eventID == event.eventID })
    #expect(store.calendarDraft.title == event.title)
  }
}
