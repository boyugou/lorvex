import Foundation
import GRDB
import XCTest

@testable import LorvexCore

final class WidgetSnapshotSourceTests: XCTestCase {
  func testWidgetStatsAreNotTruncatedAtFiveHundredRows() async throws {
    let service = try SwiftLorvexCoreService.inMemory()
    let firstBatch = (0..<500).map { TaskCreateDraft(title: "Open \($0)") }
    let first = try await service.batchCreateTasks(firstBatch)
    let last = try await service.batchCreateTasks([TaskCreateDraft(title: "Open 500")])
    let ids = (first + last).map(\.id)

    let openStats = try await service.loadWidgetStatsSource()
    XCTAssertEqual(openStats.actionableTasks.count, 501)

    let completion = try await service.batchCompleteTasks(ids: ids)
    XCTAssertEqual(completion.changedIDs.count, 501)
    let completedStats = try await service.loadWidgetStatsSource()
    XCTAssertEqual(completedStats.actionableTasks.count, 0)
    XCTAssertEqual(completedStats.completedTodayCount, 501)
    let doneTasks = try await service.loadCompletedTodayTasks()
    XCTAssertEqual(Set(doneTasks.map(\.id)), Set(ids))
  }

  /// The stats read only the columns the counts need; what they read must match the full task.
  func testWidgetStatsTasksCarryTheFullTasksCountFacts() async throws {
    let service = try SwiftLorvexCoreService.inMemory()
    let day = 86_400.0
    let today = Calendar(identifier: .gregorian).startOfDay(for: Date())
    let tasks = try await service.batchCreateTasks([
      TaskCreateDraft(title: "Overdue", dueDate: today.addingTimeInterval(-3 * day)),
      TaskCreateDraft(title: "Planned", plannedDate: today, availableFrom: nil),
      TaskCreateDraft(title: "Both", dueDate: today.addingTimeInterval(2 * day), plannedDate: today),
      TaskCreateDraft(title: "Undated"),
    ])
    _ = try await service.startTask(id: tasks[3].id)

    let stats = try await service.loadWidgetStatsSource().actionableTasks
    XCTAssertEqual(Set(stats.map(\.id)), Set(tasks.map(\.id)))
    for task in tasks {
      let full = try await service.loadTask(id: task.id)
      let counted = try XCTUnwrap(stats.first { $0.id == task.id })
      XCTAssertEqual(counted, WidgetStatsTask(full), task.title)
    }
  }

  func testCompletedTodayUsesExactProductTimezoneSpringForwardWindow() async throws {
    let service = try SwiftLorvexCoreService.inMemory()
    _ = try await service.setPreference(key: "timezone", value: "America/Los_Angeles")
    let list = try await service.createList(name: "Work", description: nil)
    let tasks = try await service.batchCreateTasks([
      TaskCreateDraft(title: "Immediately before product day", listID: list.id),
      TaskCreateDraft(title: "At inclusive product-day start", listID: list.id),
      TaskCreateDraft(title: "At exclusive product-day end", listID: list.id),
      TaskCreateDraft(title: "Inbox completion"),
      TaskCreateDraft(title: "Trashed completion", listID: list.id),
    ])
    _ = try await service.batchCompleteTasks(ids: tasks.map(\.id))
    _ = try await service.archiveTask(id: tasks[4].id)

    // 2026-03-08 is the 23-hour spring-forward day in Los Angeles. Its exact
    // UTC interval is [08:00Z, 07:00Z next day); pin both boundaries so a
    // device-zone or unbounded query cannot satisfy this test accidentally.
    try service.write { db in
      try db.execute(
        sql: "UPDATE tasks SET completed_at = ? WHERE id = ?",
        arguments: ["2026-03-08T07:59:59.999Z", tasks[0].id])
      try db.execute(
        sql: "UPDATE tasks SET completed_at = ? WHERE id = ?",
        arguments: ["2026-03-08T08:00:00.000Z", tasks[1].id])
      try db.execute(
        sql: "UPDATE tasks SET completed_at = ? WHERE id = ?",
        arguments: ["2026-03-09T07:00:00.000Z", tasks[2].id])
      try db.execute(
        sql: "UPDATE tasks SET completed_at = ? WHERE id IN (?, ?)",
        arguments: ["2026-03-09T06:59:59.999Z", tasks[3].id, tasks[4].id])
    }

    let source = try await service.loadWidgetSnapshotSource(date: "2026-03-08")
    XCTAssertEqual(source.timezone, "America/Los_Angeles")
    let stats = try XCTUnwrap(source.stats)
    XCTAssertEqual(stats.completedTodayCount, 2)
    XCTAssertEqual(stats.completedTodayCountsByList, [list.id: 1, LorvexListNaming.inboxID: 1])
  }

  func testRequestedLogicalDayAnchorsTodayAndEveryWidgetSubdomain() async throws {
    let service = try SwiftLorvexCoreService.inMemory()
    // Keep this safely in the future so the fixture exercises an actual
    // unavailable-until boundary regardless of when the suite is run.
    let nextDay = try XCTUnwrap(LorvexDateFormatters.ymdUTC.date(from: "2099-05-24"))
    // Planned on the earlier day so the task is in *both* days' pools on date
    // alone; `available_from` is then the single variable the two reads differ
    // on, which is exactly the boundary under test.
    let firstDay = try XCTUnwrap(LorvexDateFormatters.ymdUTC.date(from: "2099-05-23"))
    let hiddenUntilNextDay = try await service.createTask(
      TaskCreateDraft(
        title: "Hidden until the next logical day",
        plannedDate: firstDay,
        availableFrom: nextDay))

    let before = try await service.loadWidgetSnapshotSource(date: "2099-05-23")
    let after = try await service.loadWidgetSnapshotSource(date: "2099-05-24")

    XCTAssertEqual(before.logicalDay, "2099-05-23")
    XCTAssertFalse(before.today.tasks.contains { $0.id == hiddenUntilNextDay.id })
    XCTAssertFalse(before.stats?.actionableTasks.contains { $0.id == hiddenUntilNextDay.id } == true)
    XCTAssertEqual(after.logicalDay, "2099-05-24")
    XCTAssertTrue(after.today.tasks.contains { $0.id == hiddenUntilNextDay.id })
    XCTAssertTrue(after.stats?.actionableTasks.contains { $0.id == hiddenUntilNextDay.id } == true)
  }

  func testProductionLogicalDayComesFromPersistedProductTimezone() async throws {
    let service = try SwiftLorvexCoreService.inMemory()
    _ = try await service.setPreference(key: "timezone", value: "Pacific/Kiritimati")
    let formatter = DateFormatter()
    formatter.calendar = Calendar(identifier: .gregorian)
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.timeZone = try XCTUnwrap(TimeZone(identifier: "Pacific/Kiritimati"))
    formatter.dateFormat = "yyyy-MM-dd"
    let before = formatter.string(from: Date())

    let source = try await service.loadWidgetSnapshotSource(date: nil)

    let after = formatter.string(from: Date())
    XCTAssertTrue(
      source.logicalDay == before || source.logicalDay == after,
      "production source should use the persisted product timezone, not the caller's system day")
  }

  func testTodayAndWidgetCanReadWhileAnotherConnectionOwnsTheWriter() async throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let path = directory.appendingPathComponent("lorvex.sqlite").path
    let source = SwiftLorvexCoreService(databasePath: path, schemaSQL: try schemaSQL())
    _ = try await source.createList(name: "Visible during sync", description: nil)
    let before = try await source.loadToday()
    var config = Configuration()
    config.allowsUnsafeTransactions = true
    let peer = try DatabaseQueue(path: path, configuration: config)

    // Reserve SQLite's writer until both projections return. A reader that
    // still requests a write transaction fails with SQLITE_BUSY.
    try await peer.writeWithoutTransaction { try $0.execute(sql: "BEGIN IMMEDIATE") }
    let today = try await source.loadToday()
    let widget = try await source.loadWidgetSnapshotSource(date: nil)
    try await peer.writeWithoutTransaction { try $0.execute(sql: "ROLLBACK") }

    XCTAssertEqual(today.workspaceInstanceID, before.workspaceInstanceID)
    XCTAssertEqual(widget.today, today)
    XCTAssertTrue(widget.lists?.lists.contains { $0.name == "Visible during sync" } == true)
  }

  func testAllWidgetProjectionInputsComeFromOneSQLiteSnapshot() async throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(
      "lorvex-widget-source-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let databasePath = directory.appendingPathComponent("lorvex.sqlite").path
    let schema = try schemaSQL()
    let source = SwiftLorvexCoreService(databasePath: databasePath, schemaSQL: schema)
    let peer = SwiftLorvexCoreService(databasePath: databasePath, schemaSQL: schema)
    _ = try await source.createList(name: "Before snapshot", description: nil)

    _ = try await source.loadToday()
    _ = try await peer.loadToday()

    let afterTodayRead = expectation(description: "widget source read Today")
    let continueProjection = DispatchSemaphore(value: 0)
    // Pause between the Today and list reads while another connection commits.
    let sourceTask = Task(executorPreference: SerialQueueTaskExecutor()) {
      try await SwiftLorvexCoreService.$afterWidgetTodayReadForTesting.withValue({
        afterTodayRead.fulfill()
        XCTAssertEqual(continueProjection.wait(timeout: .now() + 15), .success)
      }) {
        try await source.loadWidgetSnapshotSource(date: "2026-05-23")
      }
    }

    await fulfillment(of: [afterTodayRead], timeout: 5)
    let committed = try await peer.createList(name: "Committed during projection", description: nil)
    continueProjection.signal()
    let projected = try await sourceTask.value

    XCTAssertEqual(projected.logicalDay, "2026-05-23")
    XCTAssertFalse(projected.lists?.lists.contains { $0.id == committed.id } == true)
    let fresh = try await source.loadWidgetSnapshotSource(date: "2026-05-23")
    XCTAssertEqual(fresh.logicalDay, "2026-05-23")
    XCTAssertTrue(fresh.lists?.lists.contains { $0.id == committed.id } == true)
  }

  private func schemaSQL() throws -> String {
    let schemaURL = URL(fileURLWithPath: #filePath)
      .deletingLastPathComponent()
      .deletingLastPathComponent()
      .deletingLastPathComponent()
      .deletingLastPathComponent()
      .deletingLastPathComponent()
      .appendingPathComponent("schema/schema.sql")
    return try String(contentsOf: schemaURL, encoding: .utf8)
  }
}
