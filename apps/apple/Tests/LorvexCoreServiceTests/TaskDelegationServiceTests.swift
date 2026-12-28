import GRDB
import XCTest

@testable import LorvexCore

/// A task can be handed to the person's assistant, handed back with a result,
/// and taken back. Each real change writes one sync envelope for the
/// `task_delegation` edge and one changelog row; a restated one writes nothing.
final class TaskDelegationServiceTests: XCTestCase {
  private func counts(_ service: SwiftLorvexCoreService) throws
    -> (rows: Int, outbox: Int, changelog: Int)
  {
    try service.read { db in
      (
        try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM task_delegations") ?? -1,
        try Int.fetchOne(
          db, sql: "SELECT COUNT(*) FROM sync_outbox WHERE entity_type = 'task_delegation'") ?? -1,
        try Int.fetchOne(
          db,
          sql: """
            SELECT COUNT(*) FROM ai_changelog
            WHERE operation IN ('delegate_task', 'return_task', 'clear_task_delegation')
            """) ?? -1
      )
    }
  }

  func testRepliesCrossTheBacklogAndHonorVisibilityUntilExplicitlyRead() async throws {
    let service = try SwiftLorvexCoreService.inMemory()
    for i in 0..<11 { _ = try await service.createTask(.init(title: "Priority \(i)", priority: .p1)) }
    let waiting = try await service.createTask(title: "Still with assistant", notes: "")
    _ = try await service.delegateTask(id: waiting.id, request: nil)
    let hidden = try await service.createTask(
      .init(title: "Hidden", availableFrom: PlannedDayBridge.storageDate(forLogicalDay: "2090-01-01")))
    _ = try await service.delegateTask(id: hidden.id, request: nil)
    _ = try await service.returnDelegatedTask(id: hidden.id, result: "Later")
    let task = try await service.createTask(.init(title: "Catering quote", priority: .p3))
    _ = try await service.delegateTask(id: task.id, request: "Find options")
    _ = try await service.returnDelegatedTask(id: task.id, result: "Two options")

    let first = try await service.listTasks(query: .assistantReplies())
    XCTAssertEqual(first.totalMatching, 1)
    XCTAssertEqual(first.tasks.map(\.id), [task.id])
    let reread = try await service.loadTask(id: task.id)
    XCTAssertEqual(reread.delegation?.state, .returned)
    let read = try await service.performDelegationAction(.markRead, reviewing: reread)
    XCTAssertEqual(read.status, .open)
    XCTAssertEqual(read.aiNotes, "Two options")
    let after = try await service.listTasks(query: .assistantReplies())
    XCTAssertEqual(after.totalMatching, 0)
  }

  func testReplyPagesIncludeStartedTasksAndDropFinishedWork() async throws {
    let service = try SwiftLorvexCoreService.inMemory()
    let count = TaskListQueryRequest.assistantReplies().limit + 2
    var ids: [LorvexTask.ID] = []
    for i in 0..<count {
      let task = try await service.createTask(title: "Question \(i)", notes: "")
      _ = try await service.delegateTask(id: task.id, request: nil)
      _ = try await service.returnDelegatedTask(id: task.id, result: "Answer")
      ids.append(task.id)
    }
    _ = try await service.startTask(id: ids[0])
    _ = try await service.completeTask(id: ids[1])
    let first = try await service.listTasks(query: .assistantReplies())
    let next = try XCTUnwrap(first.nextOffset)
    let last = try await service.listTasks(query: .assistantReplies(offset: next))
    XCTAssertEqual(first.totalMatching, count - 1)
    XCTAssertEqual((first.tasks + last.tasks).count, count - 1)
    XCTAssertEqual(Set((first.tasks + last.tasks).map(\.id)), Set(ids).subtracting([ids[1]]))
    XCTAssertNil(last.nextOffset)
  }

  func testHandOverReturnAndTakeBack() async throws {
    let service = try SwiftLorvexCoreService.inMemory()
    let task = try await service.createTask(title: "Book the dentist", notes: "")
    XCTAssertNil(task.delegation)

    let handed = try await service.delegateTask(id: task.id, request: "  Find a morning slot  ")
    XCTAssertEqual(handed.delegation?.state, .assistant)
    XCTAssertEqual(handed.delegation?.request, "Find a morning slot")
    XCTAssertNotNil(handed.delegation?.since)
    let waiting = try await service.delegatedTaskCount(state: .assistant)
    let back = try await service.delegatedTaskCount(state: .returned)
    XCTAssertEqual(waiting, 1)
    XCTAssertEqual(back, 0)
    let afterHandOver = try counts(service)
    XCTAssertEqual(afterHandOver.rows, 1)
    XCTAssertEqual(afterHandOver.changelog, 1)

    // The same hand-over again writes nothing.
    _ = try await service.delegateTask(id: task.id, request: "Find a morning slot")
    let restated = try counts(service)
    XCTAssertEqual(restated.outbox, afterHandOver.outbox)
    XCTAssertEqual(restated.changelog, afterHandOver.changelog)

    // The assistant hands it back; the result becomes the task's AI notes.
    let returned = try await service.returnDelegatedTask(
      id: task.id, result: "Tuesday 9:00 is free. Call to confirm.")
    XCTAssertEqual(returned.delegation?.state, .returned)
    XCTAssertEqual(returned.delegation?.request, "Find a morning slot")
    XCTAssertEqual(returned.aiNotes, "Tuesday 9:00 is free. Call to confirm.")
    XCTAssertEqual(returned.status, .open, "the assistant does not complete the task")
    let waitingAfterReturn = try await service.delegatedTaskCount(state: .assistant)
    let backAfterReturn = try await service.delegatedTaskCount(state: .returned)
    XCTAssertEqual(waitingAfterReturn, 0)
    XCTAssertEqual(backAfterReturn, 1)
    let afterReturn = try counts(service)
    XCTAssertEqual(afterReturn.changelog, 2)

    // Returning it again with the same result writes nothing.
    _ = try await service.returnDelegatedTask(
      id: task.id, result: "Tuesday 9:00 is free. Call to confirm.")
    XCTAssertEqual(try counts(service).changelog, 2)

    // The person takes it back: the row goes, and a delete is queued.
    let cleared = try await service.clearTaskDelegation(id: task.id)
    XCTAssertNil(cleared.delegation)
    XCTAssertEqual(cleared.aiNotes, "Tuesday 9:00 is free. Call to confirm.")
    let afterClear = try counts(service)
    XCTAssertEqual(afterClear.rows, 0)
    XCTAssertEqual(afterClear.changelog, 3)
    let deletes = try service.read { db in
      try Int.fetchOne(
        db,
        sql: """
          SELECT COUNT(*) FROM sync_outbox
          WHERE entity_type = 'task_delegation' AND operation = 'delete'
          """) ?? -1
    }
    XCTAssertEqual(deletes, 1)

    // Taking back a task that is not handed over changes nothing.
    _ = try await service.clearTaskDelegation(id: task.id)
    XCTAssertEqual(try counts(service).changelog, 3)
  }

  func testATaskHandedOverAgainStartsOver() async throws {
    let service = try SwiftLorvexCoreService.inMemory()
    let task = try await service.createTask(title: "Draft the reply", notes: "")
    _ = try await service.delegateTask(id: task.id, request: nil)
    _ = try await service.returnDelegatedTask(id: task.id, result: "Draft is in the notes.")

    let again = try await service.delegateTask(id: task.id, request: "Shorter, please")
    XCTAssertEqual(again.delegation?.state, .assistant)
    XCTAssertEqual(again.delegation?.request, "Shorter, please")
    XCTAssertEqual(try counts(service).rows, 1)
  }

  func testOnlyAnOpenTaskCanBeHandedOverAndOnlyAHandedOverTaskReturned() async throws {
    let service = try SwiftLorvexCoreService.inMemory()
    let task = try await service.createTask(title: "Send the form", notes: "")

    do {
      _ = try await service.returnDelegatedTask(id: task.id, result: "Done")
      XCTFail("a task that was never handed over was returned")
    } catch LorvexCoreError.validation(let field, _) {
      XCTAssertEqual(field, "id")
    }

    _ = try await service.completeTask(id: task.id)
    do {
      _ = try await service.delegateTask(id: task.id, request: nil)
      XCTFail("a completed task was handed over")
    } catch LorvexCoreError.validation(let field, _) {
      XCTAssertEqual(field, "id")
    }

    do {
      _ = try await service.delegateTask(
        id: task.id, request: String(repeating: "x", count: 2001))
      XCTFail("a request over the limit was accepted")
    } catch LorvexCoreError.validation(let field, _) {
      XCTAssertEqual(field, "request")
    }
  }

  /// The limit counts code points, as the table's CHECK does: 1,200 flags are
  /// 1,200 characters and 2,400 code points, and are refused with a validation
  /// error rather than by the database.
  func testTheRequestLimitCountsCodePoints() async throws {
    let service = try SwiftLorvexCoreService.inMemory()
    let task = try await service.createTask(title: "Plan the trip", notes: "")
    let flags = String(repeating: "\u{1F1EF}\u{1F1F5}", count: 1200)
    XCTAssertEqual(flags.count, 1200)

    do {
      _ = try await service.delegateTask(id: task.id, request: flags)
      XCTFail("a request over the limit in code points was accepted")
    } catch LorvexCoreError.validation(let field, _) {
      XCTAssertEqual(field, "request")
    }

    let fits = String(repeating: "\u{1F1EF}\u{1F1F5}", count: 1000)
    let handed = try await service.delegateTask(id: task.id, request: fits)
    XCTAssertEqual(handed.delegation?.request, fits)
  }

  func testDeletingATaskTombstonesItsDelegation() async throws {
    let service = try SwiftLorvexCoreService.inMemory()
    let task = try await service.createTask(title: "Cancel the trial", notes: "")
    _ = try await service.delegateTask(id: task.id, request: nil)

    _ = try await service.permanentlyDeleteTask(id: task.id)

    let (rows, deletes) = try service.read { db in
      (
        try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM task_delegations") ?? -1,
        try Int.fetchOne(
          db,
          sql: """
            SELECT COUNT(*) FROM sync_outbox
            WHERE entity_type = 'task_delegation' AND operation = 'delete'
            """) ?? -1
      )
    }
    XCTAssertEqual(rows, 0)
    XCTAssertEqual(deletes, 1)
  }
}
