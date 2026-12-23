import Foundation
import LorvexCore
import LorvexMobile
import LorvexStore
import Testing

@testable import LorvexApple
@testable import LorvexCore
@testable import LorvexMobile

/// After a local write, reading again only the surfaces its tables name must
/// show what a full refresh would. Each write here is made behind the store's
/// back, as an App Intent or another window makes it.
@MainActor
struct ScopedRefreshTests {
  private struct Write {
    var name: String
    var run: (SwiftLorvexCoreService) async throws -> Void
  }

  private static let today = seedToday()

  private static let writes: [Write] = [
    Write(name: "complete a task") {
      _ = try await $0.completeTask(id: LorvexPreviewSeedID.agendaTask)
    },
    Write(name: "create a planned task") {
      _ = try await $0.createTask(
        TaskCreateDraft(
          title: "Call the caterer", plannedDate: LorvexDateFormatters.utcMidnight(ofDayKey: today), tags: ["food"]))
    },
    Write(name: "move a task") {
      _ = try await $0.moveTask(id: LorvexPreviewSeedID.venueTask, toListID: LorvexPreviewSeedID.appleNativeList)
    },
    Write(name: "add a checklist item") {
      _ = try await $0.addTaskChecklistItem(taskID: LorvexPreviewSeedID.venueTask, text: "Ask about parking")
    },
    Write(name: "create a list") { _ = try await $0.createList(name: "Wedding", description: nil) },
    Write(name: "archive a list") { _ = try await $0.archiveList(id: LorvexPreviewSeedID.appleNativeList) },
    Write(name: "create an event") {
      _ = try await $0.createCalendarEvent(
        title: "Tasting", startDate: today, endDate: nil, startTime: "15:00", endTime: "16:00", allDay: false,
        location: nil, notes: nil)
    },
    Write(name: "create a habit") { _ = try await $0.createHabit(name: "Stretch", cue: nil, targetCount: 1) },
    Write(name: "check in a habit") { core in
      let habit = try #require(try await core.loadHabits(date: today).habits.last)
      _ = try await core.completeHabit(id: habit.id, date: today)
    },
    Write(name: "write a review") {
      _ = try await $0.upsertDailyReviewPreservingLinks(
        date: today, summary: "A calm day", mood: 4, energyLevel: 3, wins: nil, blockers: nil, learnings: nil)
    },
    Write(name: "write a memory") { _ = try await $0.upsertMemory(key: "routines", content: "Deep work first") },
    Write(name: "delete a task") { _ = try await $0.permanentlyDeleteTask(id: LorvexPreviewSeedID.venueTask) },
  ]

  /// The write's scope as its change signal carries it.
  private func scope(of write: Write, on core: SwiftLorvexCoreService) async throws -> LocalChangeScope? {
    _ = try core.takeChangeScope()
    try await write.run(core)
    let scope = try core.takeChangeScope()
    #expect(scope?.domains.isEmpty != true, "\(write.name)")
    return scope
  }

  /// Today without the database's change sequence, which every write advances.
  private static func shown(_ today: TodaySnapshot?) -> TodaySnapshot? {
    var today = today
    today?.localChangeSequence = 0
    return today
  }

  @Test
  func theMacShowsWhatAFullRefreshWould() async throws {
    let core = try await makeSeededInMemoryCore()
    func open() async -> AppStore {
      let store = AppStore(core: core)
      store.selection = .tasks
      await store.refresh()
      await store.loadTaskWorkspace()
      await store.loadMemory()
      return store
    }
    let store = await open()
    var scoped = 0
    for write in Self.writes {
      let scope = try await scope(of: write, on: core)
      if scope != nil { scoped += 1 }
      await store.refreshAfterDatabaseChange(scope)
      let fresh = await open()
      func compare<Value: Equatable>(_ surface: String, _ value: (AppStore) -> Value) {
        #expect(value(store) == value(fresh), "\(write.name): \(surface)")
      }
      compare("today") { Self.shown($0.today) }
      compare("lists") { $0.lists }
      compare("archived lists") { $0.archivedLists }
      compare("list detail") { $0.selectedListDetail }
      compare("workspace") { store in
        let pools = store.taskWorkspaceStorage
        return [
          pools.openTasks, pools.deferredTasks, pools.scheduledTasks, pools.completedTasks, pools.cancelledTasks,
          pools.somedayTasks,
        ]
      }
      compare("calendar") { $0.calendarTimeline?.events }
      compare("tasks on the calendar") { $0.calendarScheduledTasks }
      compare("habits") { $0.habits }
      compare("habit stats") { store in
        store.habits?.habits.map { store.habitStats(for: $0.id) }
      }
      compare("review") { $0.dailyReview }
      compare("day evidence") { $0.dayReviewEvidence }
      compare("week") { $0.weeklyReview }
      compare("memory") { $0.memory }
      compare("badge") { $0.menuBarAttentionCount }
    }
    #expect(scoped >= 10)
  }

  @Test
  func theIPhoneShowsWhatAFullRefreshWould() async throws {
    let core = try await makeSeededInMemoryCore()
    func open() async -> MobileStore {
      let store = MobileStore(core: core)
      await store.refresh()
      await store.loadMemorySnapshot()
      return store
    }
    let store = await open()
    for write in Self.writes {
      let revision = store.taskWorkspaceRevision
      let scope = try await scope(of: write, on: core)
      _ = await store.refreshAfterDatabaseChange(scope)
      let fresh = await open()
      func compare<Value: Equatable>(_ surface: String, _ value: (MobileStore) -> Value) {
        #expect(value(store) == value(fresh), "\(write.name): \(surface)")
      }
      compare("today") { Self.shown($0.snapshot.today) }
      compare("week") { $0.snapshot.weeklyReview }
      compare("lists") { $0.lists }
      compare("calendar") { $0.calendarTimeline?.events }
      compare("tasks on the calendar") { $0.calendarScheduledTasks }
      compare("habits") { $0.habits }
      compare("review") { $0.dailyReview }
      compare("day evidence") { $0.dayReviewEvidence }
      compare("memory") { $0.memory }
      if scope?.domains.contains(.tasks) != false {
        #expect(store.taskWorkspaceRevision != revision, "\(write.name)")
      }
    }
  }

  private static let checkIn = LocalChangeScope(changedTables: ["habit_completions", "local_counters"])

  @Test
  func aSignalReadsOnlyTheSurfacesItNames() async throws {
    let core = StubCoreService(preview: try await makeSeededInMemoryCore())
    let store = AppStore(core: core)
    await store.refresh()

    await store.refreshAfterDatabaseChange(Self.checkIn)
    #expect(core.loadHabitsCallCount == 2)
    #expect(core.loadTodayCallCount == 1)
    #expect(core.loadListsCallCount == 1)
    // A first load reads the calendar twice, the check-in not at all.
    #expect(core.loadCalendarTimelineCallCount == 2)

    await store.refreshAfterDatabaseChange(nil)
    #expect(core.loadHabitsCallCount == 3)
    #expect(core.loadTodayCallCount == 2)
    #expect(core.loadListsCallCount == 2)
  }

  @Test
  func aWriteDuringARefreshIsReadAfterIt() async throws {
    let core = StubCoreService(preview: try await makeSeededInMemoryCore())
    let store = AppStore(core: core)
    let gate = ReviewGate()
    core.loadTodayGate = { await gate.hold() }
    let refresh = Task { await store.refresh() }
    await gate.waitUntilHeld()

    let signal = Task { await store.refreshAfterDatabaseChange(Self.checkIn) }
    while !store.refreshPending { await Task.yield() }
    await gate.release()
    await refresh.value
    await signal.value

    #expect(core.loadHabitsCallCount == 2)
    #expect(core.loadListsCallCount == 1)
    #expect(!store.refreshPending)
  }

  @Test
  func aSignalAfterAFailedRefreshReadsEverything() async throws {
    let core = StubCoreService(preview: try await makeSeededInMemoryCore())
    let store = AppStore(core: core)
    core.loadTodayError = .unsupportedOperation("The store is busy.")
    await store.refresh()
    #expect(store.surfacedRefreshFailureMessage != nil)
    let reads = core.loadTodayCallCount

    core.loadTodayError = nil
    await store.refreshAfterDatabaseChange(Self.checkIn)
    #expect(core.loadTodayCallCount == reads + 1)
    #expect(store.surfacedRefreshFailureMessage == nil)
  }
}
