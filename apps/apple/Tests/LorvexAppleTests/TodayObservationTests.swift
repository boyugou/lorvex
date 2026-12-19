#if os(macOS)
  import Foundation
  import LorvexCore
  import Observation
  import Testing
  import os
  @testable import LorvexApple

  /// The store replaces its Today snapshot when a new one shows something
  /// different, and observes the product day and time zone apart from the day's
  /// tasks. A view is then redrawn for what it reads: not for a write that
  /// changed nothing Today shows, and not for a task when it reads only the day.
  @MainActor
  struct TodayObservationTests {
    @Test("A snapshot that differs only in its change sequence is not adopted")
    func sequenceAloneNotifiesNoReader() async throws {
      let store = try await seededStore()
      let held = store.today
      var later = held
      later.localChangeSequence += 3
      #expect(!notifies(reading: { _ = store.today }) { store.today = later })
      #expect(store.today == held)
    }

    @Test("A change to the day's tasks notifies Today's readers, not the day's or the zone's")
    func tasksLeaveDayAndZoneReadersAlone() async throws {
      let store = try await seededStore()
      var changed = store.today
      changed.summary += " More."
      changed.localChangeSequence += 1
      let today = tracker { _ = store.today }
      let day = tracker { _ = store.logicalTodayDateString }
      let zone = tracker { _ = (store.logicalTimeZone, store.logicalTimezoneName) }
      store.today = changed
      #expect(today.fired)
      #expect(!day.fired)
      #expect(!zone.fired)
      #expect(store.today == changed)
    }

    @Test("A new day or a new zone notifies its own readers")
    func dayAndZoneNotifyTheirReaders() async throws {
      let store = try await seededStore()
      #expect(store.logicalTodayDateString == store.today.logicalDay)
      #expect(store.logicalTimezoneName == store.today.timezone)

      var nextDay = store.today
      nextDay.logicalDay = "2031-02-03"
      let day = tracker { _ = store.logicalTodayDateString }
      let zone = tracker { _ = store.logicalTimeZone }
      store.today = nextDay
      #expect(day.fired)
      #expect(!zone.fired)
      #expect(store.logicalTodayDateString == "2031-02-03")

      var moved = store.today
      moved.timezone = moved.timezone == "Asia/Tokyo" ? "Europe/Paris" : "Asia/Tokyo"
      let zoneAgain = tracker { _ = store.logicalTimeZone }
      store.today = moved
      #expect(zoneAgain.fired)
      #expect(store.logicalTimeZone.identifier == moved.timezone)
      #expect(store.logicalTimezoneName == moved.timezone)
    }

    @Test("Clearing the store clears the day and the zone with the snapshot")
    func resetClearsDayAndZone() async throws {
      let store = try await seededStore()
      #expect(store.todayStorage.logicalDay != nil && store.todayStorage.timezone != nil)
      store.todayStorage.reset()
      #expect(store.today == .empty)
      #expect(store.todayStorage.logicalDay == nil && store.todayStorage.timezone == nil)
    }

    @Test("The refresh that follows a completed task notifies no reader of Today")
    func refreshAfterCompletionIsQuiet() async throws {
      let store = try await seededStore()
      let before = store.today
      let task = try #require(before.tasks.first { $0.status == .open })
      await store.completeTask(id: task.id)
      #expect(store.today != before)

      let shown = store.today
      let today = tracker { _ = store.today }
      await store.refreshLocalSurfaces()
      #expect(!today.fired)
      #expect(store.today == shown)
    }

    private func seededStore() async throws -> AppStore {
      let core = try await LorvexPreviewCoreFactory.makeUIPreviewSeeded(todaySchedule: true, plannedDay: true)
      let suite = "com.lorvex.tests.todayObservation.\(UUID().uuidString)"
      let defaults = try #require(UserDefaults(suiteName: suite))
      defaults.removePersistentDomain(forName: suite)
      let store = AppStore(core: core, defaults: defaults)
      await store.refresh()
      return store
    }

    /// Records whether anything `read` reads is written afterwards.
    private final class Tracker: Sendable {
      private let state = OSAllocatedUnfairLock(initialState: false)
      var fired: Bool { state.withLock { $0 } }
      func fire() { state.withLock { $0 = true } }
    }

    private func tracker(_ read: () -> Void) -> Tracker {
      let tracker = Tracker()
      withObservationTracking(read) { tracker.fire() }
      return tracker
    }

    private func notifies(reading read: () -> Void, _ write: () -> Void) -> Bool {
      let tracker = tracker(read)
      write()
      return tracker.fired
    }
  }
#endif
