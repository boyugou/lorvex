import XCTest

@testable import LorvexCore

/// A batch of an assistant is one entry of its activity, and each task in it can be compared and put
/// back alone.
final class AssistantBatchTests: XCTestCase {
  private func assist<Value: Sendable>(
    _ tool: String, _ write: @Sendable () async throws -> Value
  ) async throws -> Value {
    try await SwiftLorvexCoreService.$currentInitiator.withValue(
      SwiftLorvexCoreService.ChangelogInitiator.assistant
    ) {
      try await SwiftLorvexCoreService.$currentMCPTool.withValue(tool) { try await write() }
    }
  }

  private func day(_ key: String) throws -> Date {
    try XCTUnwrap(LorvexDateFormatters.ymdUTC.date(from: key))
  }

  func testEachTaskOfABatchUpdateCanBePutBack() async throws {
    let service = try SwiftLorvexCoreService.inMemory()
    let first = try await service.createTask(title: "Call Anna", notes: "")
    let second = try await service.createTask(title: "Buy milk", notes: "")
    let same = try await service.createTask(title: "Water plants", notes: "")
    _ = try await assist("batch_update_tasks") {
      try await service.batchUpdateTasks([
        .init(id: second.id, title: "Buy oat milk"), .init(id: first.id, title: "Call Anna back"),
        .init(id: same.id, title: "Water plants"),
      ])
    }

    let page = try await service.loadAssistantActivity(limit: 10)
    XCTAssertEqual(page.entries.map(\.action), [.changed])
    let items = try XCTUnwrap(page.entries.first?.items)
    XCTAssertEqual(items.map(\.name), ["Buy oat milk", "Call Anna back"], "in the order asked for")
    let review = try await service.previewAssistantEdit(id: XCTUnwrap(items[0].changeID))
    XCTAssertEqual(review.fields, ["title"])
    XCTAssertEqual(review.before.task?.title, "Buy milk")

    let undone = try await service.undoAssistantEdit(review)
    XCTAssertEqual(undone?.reverted, ["title"])
    let titles = try await [service.loadTask(id: first.id).title, service.loadTask(id: second.id).title]
    XCTAssertEqual(titles, ["Call Anna back", "Buy milk"])
    let edits = try await service.recentAssistantTaskEdits(taskID: first.id)
    XCTAssertEqual(edits.map(\.id), [try XCTUnwrap(items[1].changeID)])
  }

  func testEachTaskOfABatchDeferralGoesBackToItsDay() async throws {
    let service = try SwiftLorvexCoreService.inMemory()
    let first = try await service.createTask(
      TaskCreateDraft(title: "Call Anna", plannedDate: try day("2027-01-04")))
    let second = try await service.createTask(title: "Buy milk", notes: "")
    let done = try await service.createTask(title: "Water plants", notes: "")
    _ = try await service.completeTask(id: done.id)
    let later = try day("2027-01-06")
    let moved = try await assist("batch_defer_tasks") {
      try await service.batchDeferTasks(
        [.init(ids: [first.id, done.id, "missing", second.id], until: later)], reason: "low_energy", note: "Busy")
    }
    XCTAssertEqual(moved.changedIDs, [first.id, second.id])
    XCTAssertEqual(moved.skipped, [done.id, "missing"])

    let entries = try await service.loadAssistantActivity(limit: 10).entries
    XCTAssertEqual(entries.map(\.action), [.rescheduled])
    XCTAssertEqual(entries.first?.items.map(\.id), [first.id, second.id])
    for task in [first, second] {
      let history = try await service.deferHistory(taskID: task.id, limit: 5)
      XCTAssertEqual(history.map(\.note), ["Busy"])
      XCTAssertEqual(history.map(\.structuredReason), ["low_energy"])
    }

    let change = try XCTUnwrap(entries.first?.items.first?.changeID)
    let undone = try await service.undoAssistantEdit(service.previewAssistantEdit(id: change))
    XCTAssertEqual(undone?.task?.plannedDate, try day("2027-01-04"))
    let other = try await service.loadTask(id: second.id)
    XCTAssertEqual(other.plannedDate, later)
  }

  func testEachTaskOfABatchMoveGoesBackToItsList() async throws {
    let service = try SwiftLorvexCoreService.inMemory()
    let home = try await service.createList(name: "Home", description: nil)
    let work = try await service.createList(name: "Work", description: nil)
    let first = try await service.createTask(title: "Call Anna", notes: "")
    let second = try await service.createTask(title: "Buy milk", notes: "")
    let there = try await service.createTask(title: "Send invoice", notes: "")
    _ = try await service.moveTask(id: second.id, toListID: home.id)
    _ = try await service.moveTask(id: there.id, toListID: work.id)
    let result = try await assist("batch_move_tasks") {
      try await service.batchMoveTasks(ids: [second.id, there.id, "missing", first.id], toListID: work.id)
    }
    XCTAssertEqual(result.moved.map(\.id), [second.id, first.id])
    XCTAssertEqual(result.skipped, ["missing"])

    let entries = try await service.loadAssistantActivity(limit: 10).entries
    XCTAssertEqual(entries.map(\.action), [.movedToList])
    let items = try XCTUnwrap(entries.first).items
    XCTAssertEqual(items.map(\.id), [second.id, first.id])
    for item in items {
      let review = try await service.previewAssistantEdit(id: XCTUnwrap(item.changeID))
      XCTAssertEqual(review.fields, ["list_id"])
      XCTAssertEqual(review.listNames[work.id], "Work")
      _ = try await service.undoAssistantEdit(review)
    }
    let lists = try await [service.loadTask(id: first.id).listID, service.loadTask(id: second.id).listID]
    XCTAssertEqual(lists, [first.listID, home.id])
    let edits = try await service.recentAssistantTaskEdits(taskID: first.id)
    XCTAssertEqual(edits.map(\.id), [try XCTUnwrap(items[1].changeID)])
    XCTAssertEqual(edits.first?.summary, "Moved task 'Call Anna' to list 'Work'")
  }

  func testADeferralOfATaskWithLongNotesCanBePutBack() async throws {
    let service = try SwiftLorvexCoreService.inMemory()
    let long = try await service.createTask(title: "Read the contract", notes: String(repeating: "clause ", count: 900))
    let later = try day("2027-01-06")
    _ = try await assist("batch_defer_tasks") {
      try await service.batchDeferTasks(
        [.init(ids: [long.id], until: later)], reason: "blocked", note: "Waiting for Sam")
    }
    let history = try await service.deferHistory(taskID: long.id, limit: 5)
    XCTAssertEqual(history.map(\.note), ["Waiting for Sam"])
    XCTAssertEqual(history.map(\.structuredReason), ["blocked"])
    let item = try await service.loadAssistantActivity(limit: 1).entries.first?.items.first
    XCTAssertEqual(item?.name, "Read the contract")
    let undone = try await service.undoAIChange(changelogID: XCTUnwrap(item?.changeID))
    XCTAssertNil(undone.task?.plannedDate)
    XCTAssertEqual(undone.task?.notes, long.notes)
  }

  func testLongNotesAnAssistantWroteOverComeBack() async throws {
    let service = try SwiftLorvexCoreService.inMemory()
    let notes = String(repeating: "条", count: 40_000)
    let long = try await service.createTask(title: "Read the contract", notes: notes)
    _ = try await assist("update_task") {
      try await service.updateTask(.init(id: long.id, notes: "Read it"))
    }
    let change = try await service.loadAssistantActivity(limit: 1).entries.first?.items.first?.changeID
    let undone = try await service.undoAIChange(changelogID: XCTUnwrap(change))
    XCTAssertEqual(undone.reverted, ["notes"])
    XCTAssertEqual(undone.task?.notes, notes)

    // What a person types is saved often and never undone from the log, so it stays small there.
    _ = try await service.updateTask(.init(id: long.id, notes: "Mine"))
    let largest = try service.read { db in
      try Int.fetchOne(
        db, sql: "SELECT max(length(before_json)) FROM ai_changelog WHERE initiated_by IS NOT 'assistant'")
    }
    XCTAssertLessThanOrEqual(try XCTUnwrap(largest), 4_000)
  }

  func testATaskMadeWithAChecklistIsOneItem() async throws {
    let service = try SwiftLorvexCoreService.inMemory()
    _ = try await assist("batch_create_tasks") {
      try await service.batchCreateTaskRecordsForMcp(
        [
          .init(reference: "a", title: "Pack", checklistTexts: ["Passport", "Charger", "Tickets"]),
          .init(reference: "b", title: "Book a taxi"),
        ], includeAdvice: false)
    }
    let entries = try await service.loadAssistantActivity(limit: 10).entries
    for entry in entries {
      XCTAssertEqual(Set(entry.items.map(\.id)).count, entry.items.count)
    }
    XCTAssertEqual(entries.first { $0.action == .changed }?.items.map(\.name), ["Pack"])
  }

  func testSaysWhereEachChangeStands() async throws {
    let service = try SwiftLorvexCoreService.inMemory()
    let list = try await service.createList(name: "Errands", description: "", color: nil, icon: nil)
    let elsewhere = try await service.createList(name: "Garden", description: "", color: nil, icon: nil)
    var ids: [LorvexTask.ID] = []
    for title in ["Call Anna", "Buy milk", "Water plants"] {
      ids.append(try await service.createTask(title: title, notes: "").id)
    }
    let all = ids
    _ = try await assist("batch_update_tasks") {
      try await service.batchUpdateTasks([
        .init(id: all[0], title: "Call Anna back"), .init(id: all[1], title: "Buy oat milk"),
        .init(id: all[2], listID: list.id),
      ])
    }
    _ = try await service.updateTask(.init(id: all[1], title: "Buy soy milk"))
    let entries = try await service.loadAssistantActivity(limit: 1).entries
    let changes = try XCTUnwrap(entries.first).items.compactMap(\.changeID)

    var states = await service.assistantEditStates(ids: changes + ["gone"])
    XCTAssertEqual(states, [changes[0]: .undoable, changes[1]: .kept, changes[2]: .undoable])
    _ = try await service.undoAssistantEdit(service.previewAssistantEdit(id: changes[0]))
    _ = try await service.updateTask(.init(id: all[1], title: "Buy milk"))
    _ = try await service.moveTask(id: all[2], toListID: elsewhere.id)
    states = await service.assistantEditStates(ids: changes)
    XCTAssertEqual(states, [changes[0]: .undone, changes[1]: .undone, changes[2]: .kept])
  }

  func testAFieldThatIsBackIsNotCalledKept() async throws {
    let service = try SwiftLorvexCoreService.inMemory()
    let task = try await service.createTask(title: "Call Anna", notes: "")
    _ = try await assist("update_task") {
      try await service.updateTask(.init(id: task.id, title: "Call Anna back", priority: .p1))
    }
    let entries = try await service.loadAssistantActivity(limit: 1).entries
    let change = try XCTUnwrap(entries.first?.items.first?.changeID)
    _ = try await service.undoAssistantEdit(service.previewAssistantEdit(id: change), fields: ["title"])

    let half = try await service.previewAssistantEdit(id: change)
    XCTAssertEqual(half.undone, ["title"])
    XCTAssertEqual(half.kept, [])
    XCTAssertEqual(half.state, .undoable)
    _ = try await service.updateTask(.init(id: task.id, priority: .p3))
    let mixed = try await service.previewAssistantEdit(id: change)
    XCTAssertEqual(mixed.kept, ["priority"])
    XCTAssertEqual(mixed.state, .partlyUndone)
  }

  /// The store refuses to have a task wait on a cancelled or archived one. Undoing the rest of the
  /// edit has to go through all the same.
  func testAWaitThatCannotComeBackLeavesTheRestUndoable() async throws {
    for closes in ["cancel", "archive", "cancel the task itself"] {
      let service = try SwiftLorvexCoreService.inMemory()
      let draft = try await service.createTask(title: "Write the draft", notes: "")
      let send = try await service.createTask(TaskCreateDraft(title: "Send it", dependsOn: [draft.id]))
      _ = try await assist("update_task") {
        try await service.updateTask(.init(id: send.id, title: "Send it today", dependsOn: []))
      }
      let entries = try await service.loadAssistantActivity(limit: 1).entries
      let change = try XCTUnwrap(entries.first?.items.first?.changeID)
      switch closes {
      case "cancel": _ = try await service.cancelTask(id: draft.id)
      case "archive": _ = try await service.archiveTask(id: draft.id)
      default: _ = try await service.cancelTask(id: send.id)
      }

      let edit = try await service.previewAssistantEdit(id: change)
      XCTAssertEqual(edit.restorable, ["title"], closes)
      let result = try await service.undoAssistantEdit(edit)
      XCTAssertEqual(result?.reverted, ["title"], closes)
      let state = try await service.previewAssistantEdit(id: change).state
      XCTAssertEqual(state, .partlyUndone, closes)
    }
  }

  func testAPageNeverCutsABatchInTwo() async throws {
    let service = try SwiftLorvexCoreService.inMemory()
    var ids: [LorvexTask.ID] = []
    for number in 1...5 { ids.append(try await service.createTask(title: "Task \(number)", notes: "").id) }
    let all = ids
    _ = try await assist("start_task") { try await service.startTask(id: all[0]) }
    _ = try await assist("batch_update_tasks") {
      try await service.batchUpdateTasks(all.map { .init(id: $0, estimatedMinutes: .set(15)) })
    }
    _ = try await assist("complete_task") { try await service.completeTask(id: all[1]) }

    let page = try await service.loadAssistantActivity(limit: 2)
    XCTAssertEqual(page.entries.map(\.items.count), [1, 5])
    XCTAssertTrue(page.hasEarlier)
    let whole = try await service.loadAssistantActivity(limit: 3)
    XCTAssertEqual(whole.entries.map(\.action), [.completed, .changed, .started])
    XCTAssertFalse(whole.hasEarlier)
  }
}
