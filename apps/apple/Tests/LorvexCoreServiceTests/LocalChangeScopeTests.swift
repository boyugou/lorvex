import Foundation
import GRDB
import LorvexStore
import Testing

@testable import LorvexCore

/// The surfaces a local write reloads, from the tables it changed.
struct LocalChangeScopeTests {
  @Test
  func everyTableOfTheSchemaIsKnown() async throws {
    let core = try SwiftLorvexCoreService.inMemory()
    let tables = try core.read { db in
      try String.fetchAll(db, sql: "SELECT name FROM sqlite_master WHERE type = 'table'")
    }
    #expect(tables.count > 40)
    // A preference, a merge and the device's own state reach any surface.
    let reachEverything: Set = ["preferences", "device_state", "sync_entity_redirects"]
    for table in tables where !reachEverything.contains(table) {
      #expect(LocalChangeScope(changedTables: [table]) != nil, "\(table)")
    }
    for table in reachEverything { #expect(LocalChangeScope(changedTables: ["tasks", table]) == nil) }
    #expect(LocalChangeScope(changedTables: ["a_table_added_later"]) == nil)
  }

  @Test
  func writesNameTheSurfacesThatShowThem() async throws {
    let core = try SwiftLorvexCoreService.inMemory()
    func scope(_ write: () async throws -> Void) async throws -> LocalChangeScope {
      _ = try core.withStoreCutoverLease { $0.changedTables.take() }
      try await write()
      let tables = try core.withStoreCutoverLease { $0.changedTables.take() }
      return try #require(LocalChangeScope(changedTables: tables), "\(tables.sorted())")
    }

    let task = try await core.createTask(TaskCreateDraft(title: "Order the cake"))
    let completion = try await scope { _ = try await core.completeTask(id: task.id) }
    #expect(completion.domains.isSuperset(of: [.today, .tasks, .lists, .calendar, .reviews]))
    #expect(completion.domains.isDisjoint(with: [.habits, .memory]))
    #expect(!completion.changesSearchedContent)
    #expect(completion.changesSearchedTasks)

    var habit: LorvexHabit?
    let creation = try await scope {
      habit = try await core.createHabit(name: "Stretch", cue: nil, targetCount: 1)
    }
    #expect(creation.domains.contains(.habits))
    #expect(creation.changesSearchedContent)

    let id = try #require(habit?.id)
    let day = try await core.loadToday().logicalDay ?? ""
    let checkIn = try await scope { _ = try await core.completeHabit(id: id, date: day) }
    #expect(checkIn.domains.isSuperset(of: [.habits, .reviews]))
    #expect(checkIn.domains.isDisjoint(with: [.today, .tasks, .lists, .calendar, .memory]))

    let list = try await scope { _ = try await core.createList(name: "Wedding", description: nil) }
    #expect(list.domains.isSuperset(of: [.lists, .tasks]))
    #expect(list.changesSearchedContent)
  }

  @Test
  func aWriteThatRollsBackChangesNothing() async throws {
    let core = try SwiftLorvexCoreService.inMemory()
    try core.withStoreCutoverLease { store in
      _ = store.changedTables.take()
      try? store.writer.write { db in
        try db.execute(sql: "DELETE FROM lists")
        throw CancellationError()
      }
      #expect(store.changedTables.take().isEmpty)
      try store.writer.write { try $0.execute(sql: "UPDATE lists SET name = name") }
      #expect(store.changedTables.take() == ["lists"])
    }
  }

  @Test
  func scopesMerge() throws {
    let habits = try #require(LocalChangeScope(changedTables: ["habits"]))
    let reminders = try #require(LocalChangeScope(changedTables: ["task_reminders"]))
    let merged = reminders.merged(with: habits)
    #expect(merged.domains == habits.domains.union(reminders.domains))
    #expect(merged.changesSearchedContent)
    #expect(!reminders.changesSearchedContent)
    #expect(!merged.changesSearchedTasks)
    let tasks = try #require(LocalChangeScope(changedTables: ["tasks"]))
    #expect(merged.merged(with: tasks).changesSearchedTasks)
    #expect(tasks.merged(with: merged).changesSearchedTasks)
  }
}
