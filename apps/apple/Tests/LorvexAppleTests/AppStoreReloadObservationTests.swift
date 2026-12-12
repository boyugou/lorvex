import Foundation
import LorvexCore
import Observation
import Testing

@testable import LorvexApple

/// A reload that changes nothing must tell no view to draw again. Every task
/// change is followed by several reloads of the lists, the habits and the
/// selections, and every visible task row reads them, so a reload that
/// notified its readers would rebuild all of those rows. These tests read
/// through `withObservationTracking`, the mechanism SwiftUI uses, and check
/// which reads a write reaches.

/// Whether a tracked read was told that one of its inputs changed. The change
/// callback is `@Sendable`, so the flag is a class instead of a captured `var`.
private final class ChangeFlag: @unchecked Sendable {
  private let lock = NSLock()
  private var value = false
  var fired: Bool { lock.withLock { value } }
  func set() { lock.withLock { value = true } }
}

/// Runs `read` under observation tracking and returns the flag its change
/// callback sets on the first change to anything `read` touched.
@MainActor
private func track(_ read: () -> Void) -> ChangeFlag {
  let flag = ChangeFlag()
  withObservationTracking(read, onChange: { flag.set() })
  return flag
}

@MainActor
private func makeStore() async throws -> (store: AppStore, cleanup: () -> Void) {
  let suiteName = "lorvexReloadObservationTests.\(UUID().uuidString)"
  let defaults = try #require(UserDefaults(suiteName: suiteName))
  defaults.removePersistentDomain(forName: suiteName)
  let store = AppStore(core: try await makeSeededInMemoryCore(), defaults: defaults)
  return (store, { defaults.removePersistentDomain(forName: suiteName) })
}

@MainActor
@Test("Reloading the same lists leaves the rows that name a task's list alone")
func reloadingUnchangedListsNotifiesNoOne() async throws {
  let (store, cleanup) = try await makeStore()
  defer { cleanup() }
  store.lists = try await store.core.loadLists()
  let catalog = try #require(store.lists)
  #expect(!catalog.lists.isEmpty)

  let rows = track {
    _ = store.orderedLists
    _ = store.orderedArchivedLists
  }
  store.lists = try await store.core.loadLists()
  let archived = store.archivedLists
  store.archivedLists = archived
  #expect(!rows.fired)

  var renamed = catalog
  renamed.lists[0].name = "Renamed"
  store.lists = renamed
  #expect(rows.fired)
}

@MainActor
@Test("A list's selection, drafts and paging do not reach readers of the catalog")
func listCatalogReadersOnlySeeTheCatalog() async throws {
  let (store, cleanup) = try await makeStore()
  defer { cleanup() }
  store.lists = try await store.core.loadLists()
  let listID = try #require(store.orderedLists.first?.id)
  let catalog = track { _ = store.orderedLists }
  let detail = track { _ = store.selectedListDetail }
  let selection = track { _ = store.selectedListTaskIDs }

  store.selectedListID = listID
  store.draftListName = "Errands"
  store.isLoadingMoreSelectedListTasks = true
  store.selectedListTaskIDs = ["one"]
  #expect(selection.fired)
  #expect(!catalog.fired)
  #expect(!detail.fired)

  try await store.loadSelectedListDetail()
  #expect(detail.fired)
  #expect(!catalog.fired)
}

@MainActor
@Test("Reloading a list that is not selected leaves its empty selection alone")
func clearingAnEmptyListSelectionNotifiesNoOne() async throws {
  let (store, cleanup) = try await makeStore()
  defer { cleanup() }
  #expect(store.selectedListID == nil)
  let readers = track {
    _ = store.selectedListDetail
    _ = store.selectedListTaskIDs
  }

  try await store.loadSelectedListDetail()
  #expect(!readers.fired)
}

@MainActor
@Test("Reloading the same habits leaves Today's habit strip alone")
func reloadingUnchangedHabitsNotifiesNoOne() async throws {
  let (store, cleanup) = try await makeStore()
  defer { cleanup() }
  let date = store.logicalTodayDateString
  let firstRead = track { _ = store.habits }
  store.habits = try await store.core.loadHabits(date: date)
  #expect(firstRead.fired)

  let strip = track { _ = store.habits }
  store.habits = try await store.core.loadHabits(date: date)
  store.draftHabitName = "Stretch"
  store.habitsStorage.detailReadSerial += 1
  store.habitsStorage.habitStatsByID = [:]
  store.habitNameFocusRequest = "habit-1"
  #expect(!strip.fired)
}

@MainActor
@Test("Pruning Today's selection writes only when a selected task has left the day")
func pruningTodaySelectionNotifiesOnlyOnALoss() async throws {
  let (store, cleanup) = try await makeStore()
  defer { cleanup() }
  store.today = try await store.core.loadToday()
  let shown = try #require(store.todayOrderedTasks.first?.id)
  store.todayStorage.selectedTaskIDs = [shown]

  let kept = track { _ = store.todaySelectedTaskIDs }
  store.pruneTodaySelection()
  #expect(!kept.fired)
  #expect(store.todaySelectedTaskIDs == [shown])

  store.todayStorage.selectedTaskIDs = [shown, "no-longer-on-today"]
  let lost = track { _ = store.todaySelectedTaskIDs }
  store.pruneTodaySelection()
  #expect(lost.fired)
  #expect(store.todaySelectedTaskIDs == [shown])
}

@MainActor
@Test("Publishing the visible task order writes the selection only when it drops a task")
func pruningTheTaskWorkspaceSelectionNotifiesOnlyOnALoss() async throws {
  let (store, cleanup) = try await makeStore()
  defer { cleanup() }
  store.taskWorkspaceStorage.selectedTaskIDs = ["one", "two"]

  let kept = track { _ = store.taskWorkspaceStorage.selectedTaskIDs }
  store.setTaskWorkspaceVisibleOrderedTaskIDs(["one", "two", "three"])
  #expect(!kept.fired)
  #expect(store.taskWorkspaceStorage.selectedTaskIDs == ["one", "two"])

  let lost = track { _ = store.taskWorkspaceStorage.selectedTaskIDs }
  store.setTaskWorkspaceVisibleOrderedTaskIDs(["two", "three"])
  #expect(lost.fired)
  #expect(store.taskWorkspaceStorage.selectedTaskIDs == ["two"])
}
