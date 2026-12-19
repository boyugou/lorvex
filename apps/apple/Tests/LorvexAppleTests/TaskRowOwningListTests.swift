#if os(macOS)
  import Foundation
  import LorvexCore
  import Observation
  import Testing
  import os
  @testable import LorvexApple

  /// What a task row shows of its list is observed apart from the list
  /// catalogs, whose counts change with every task: a row is told when a list
  /// would be drawn differently and not when a count moves.
  @MainActor
  struct TaskRowOwningListTests {
    @Test("A change of a list's counts notifies no reader of what rows show of it")
    func countsLeaveRowsAlone() async throws {
      let store = try await seededStore()
      let catalog = try #require(store.lists)
      let list = try #require(catalog.lists.first)
      #expect(store.taskRowList(list.id)?.name == store.taskListDisplayName(list))
      #expect(store.taskRowList(list.id)?.isArchived == false)

      var counted = catalog
      counted.lists[0].openCount += 1
      counted.lists[0].totalCount += 1
      let notified = notifies(reading: { _ = store.taskRowList(list.id) }) { store.lists = counted }
      #expect(!notified)
      #expect(store.lists?.lists.first?.openCount == list.openCount + 1)
    }

    @Test("A renamed, recoloured or archived list notifies the readers of what rows show of it")
    func whatRowsDrawNotifies() async throws {
      let store = try await seededStore()
      let catalog = try #require(store.lists)
      let list = try #require(catalog.lists.last)
      let index = catalog.lists.count - 1

      var renamed = catalog
      renamed.lists[index].name = "Renamed"
      #expect(notifies(reading: { _ = store.taskRowList(list.id) }) { store.lists = renamed })
      #expect(store.taskRowList(list.id)?.name == store.taskListDisplayName(renamed.lists[index]))

      var recoloured = renamed
      recoloured.lists[index].color = "#123456"
      #expect(notifies(reading: { _ = store.taskRowList(list.id) }) { store.lists = recoloured })
      #expect(store.taskRowList(list.id)?.color == "#123456")

      var archived = recoloured.lists[index]
      archived.archivedAt = "2026-12-12T00:00:00Z"
      var active = recoloured
      active.lists.remove(at: index)
      var retired = store.archivedLists ?? active
      retired.lists = [archived]
      store.lists = active
      #expect(notifies(reading: { _ = store.taskRowList(list.id) }) { store.archivedLists = retired })
      let row = try #require(store.taskRowList(list.id))
      #expect(row.isArchived)
      #expect(row.icon == "archivebox")
      #expect(row.name == store.taskListDisplayName(archived))
    }

    @Test("A list in both catalogs reads as the active one")
    func activeCatalogWins() async throws {
      let store = try await seededStore()
      let catalog = try #require(store.lists)
      let task = try #require(store.today.tasks.first { $0.listID != nil })
      let list = try #require(catalog.lists.first { $0.id == task.listID })
      var stale = list
      stale.name = "Stale copy"
      stale.archivedAt = "2026-12-12T00:00:00Z"
      var retired = store.archivedLists ?? catalog
      retired.lists = [stale]
      store.archivedLists = retired
      let row = try #require(store.taskRowList(list.id))
      #expect(!row.isArchived)
      #expect(row.name == store.taskListDisplayName(list))
      #expect(store.taskOwningList(task)?.archivedAt == nil)
    }

    private func seededStore() async throws -> AppStore {
      let core = try await LorvexPreviewCoreFactory.makeUIPreviewSeeded(todaySchedule: true, plannedDay: true)
      let suite = "com.lorvex.tests.taskRowOwningList.\(UUID().uuidString)"
      let defaults = try #require(UserDefaults(suiteName: suite))
      defaults.removePersistentDomain(forName: suite)
      let store = AppStore(core: core, defaults: defaults)
      await store.refresh()
      return store
    }

    /// Whether `write` notifies an observer of what `read` reads.
    private func notifies(reading read: () -> Void, _ write: () -> Void) -> Bool {
      let fired = OSAllocatedUnfairLock(initialState: false)
      withObservationTracking(read) { fired.withLock { $0 = true } }
      write()
      return fired.withLock { $0 }
    }
  }
#endif
