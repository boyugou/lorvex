@testable import LorvexCore
import XCTest

/// "What did I finish on Monday" asks about Monday where the person is. The store
/// keeps instants in UTC, where a late evening in California is the next day.
final class TaskListRangeTests: XCTestCase {
  private func finish(_ title: String, at instant: String, in core: SwiftLorvexCoreService) async throws -> String {
    let task = try await core.createTask(title: title, notes: "")
    _ = try await core.completeTask(id: task.id)
    try core.write { db in
      try db.execute(
        sql: "UPDATE tasks SET completed_at = ?, created_at = ?, updated_at = ? WHERE id = ?",
        arguments: [instant, instant, instant, task.id])
    }
    return task.id
  }

  func testADayIsThePersonsDay() async throws {
    let core = try SwiftLorvexCoreService.inMemory()
    _ = try await core.setPreference(key: "timezone", value: "America/Los_Angeles")
    // Monday, December 21, in Los Angeles runs from 08:00 UTC to 08:00 UTC.
    let sundayEvening = try await finish("Sunday, 11:30 pm", at: "2026-12-21T07:30:00.000Z", in: core)
    let monday = try await finish("Monday, 9 am", at: "2026-12-21T17:00:00.000Z", in: core)
    let mondayEvening = try await finish("Monday, 11:59 pm", at: "2026-12-22T07:59:59.999Z", in: core)
    let tuesday = try await finish("Tuesday, midnight", at: "2026-12-22T08:00:00.000Z", in: core)

    func ids(_ query: TaskListQueryRequest) async throws -> Set<String> {
      Set(try await core.listTasks(query: query).tasks.map(\.id))
    }
    let day = "2026-12-21"
    for query in [
      TaskListQueryRequest(status: "completed", completedFrom: day, completedTo: day),
      TaskListQueryRequest(status: "completed", createdFrom: day, createdTo: day),
      TaskListQueryRequest(status: "completed", updatedFrom: day, updatedTo: day),
    ] {
      let found = try await ids(query)
      XCTAssertEqual(found, [monday, mondayEvening])
    }
    let until = try await ids(.init(status: "completed", completedTo: "2026-12-20"))
    XCTAssertEqual(until, [sundayEvening])
    let from = try await ids(.init(status: "completed", completedFrom: "2026-12-22"))
    XCTAssertEqual(from, [tuesday])
    // A time names its instant, whatever offset it is written in.
    let times = try await ids(
      .init(
        status: "completed", completedFrom: "2026-12-21T09:00:00-08:00", completedTo: "2026-12-22T08:00:00Z"))
    XCTAssertEqual(times, [monday, mondayEvening, tuesday])
  }

  func testABoundThatIsNoDayIsRefused() async throws {
    let core = try SwiftLorvexCoreService.inMemory()
    for query in [
      TaskListQueryRequest(status: "all", dueFrom: "tomorrow"),
      TaskListQueryRequest(status: "all", plannedTo: "2026-02-30"),
      TaskListQueryRequest(status: "all", completedFrom: "last week"),
    ] {
      do {
        _ = try await core.listTasks(query: query)
        XCTFail("a bound that is no day was read as one")
      } catch LorvexCoreError.validation(let field, _) {
        XCTAssertTrue(["due_from", "planned_to", "completed_from"].contains(field ?? ""))
      }
    }
  }
}
