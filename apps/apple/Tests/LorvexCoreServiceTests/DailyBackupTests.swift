import Foundation
import GRDB
import LorvexDomain
import LorvexRuntime
import XCTest

@testable import LorvexCore

/// The daily backups a device keeps: the keep rule, the writer's outcomes on
/// an on-disk store, turning backups off, and an erase that lands while a
/// backup is being prepared.
final class DailyBackupTests: XCTestCase {
  private var directory: URL!

  override func setUpWithError() throws {
    directory = FileManager.default.temporaryDirectory.appendingPathComponent(
      "lorvex-daily-backup-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
  }

  override func tearDownWithError() throws {
    try? FileManager.default.removeItem(at: directory)
  }

  // MARK: - Keep rule

  func testKeepsTheNewestSevenAndTheEarliestOfEachOfFourWeeksBefore() {
    // Thirty consecutive days, Saturday 2026-10-31 to Sunday 2026-11-29.
    // 2026-11-23 is a Monday; weeks run Monday to Sunday.
    let days = (0..<30).compactMap { LorvexDateFormatters.ymdUTCAddingDays("2026-10-31", days: $0) }
    XCTAssertEqual(days.count, 30)
    XCTAssertEqual(
      LorvexDailyBackups.daysToKeep(days),
      [
        // The newest seven.
        "2026-11-23", "2026-11-24", "2026-11-25", "2026-11-26", "2026-11-27", "2026-11-28",
        "2026-11-29",
        // The earliest present day of each of the four weeks before them.
        "2026-11-16", "2026-11-09", "2026-11-02", "2026-10-31",
      ])
  }

  /// Pruning day after day keeps exactly what the rule keeps over every day
  /// ever written, so no pass removes a backup a later pass would have kept,
  /// whether the app runs every day or skips days.
  func testPruningDayByDayNeverRemovesWhatALaterPassKeeps() {
    for stride in [1, 2, 3] {
      var kept: [String] = []
      var everWritten: [String] = []
      for offset in Swift.stride(from: 0, to: 120, by: stride) {
        guard let day = LorvexDateFormatters.ymdUTCAddingDays("2026-08-01", days: offset) else {
          return XCTFail("day arithmetic")
        }
        everWritten.append(day)
        kept = Array(LorvexDailyBackups.daysToKeep(kept + [day]))
        XCTAssertEqual(
          Set(kept), LorvexDailyBackups.daysToKeep(everWritten), "stride \(stride), \(day)")
      }
    }
  }

  func testOnlyBackupFileNamesCount() {
    XCTAssertEqual(LorvexDailyBackups.fileName(forDay: "2026-11-23"), "lorvex-backup-2026-11-23.zip")
    XCTAssertEqual(LorvexDailyBackups.day(fromFileName: "lorvex-backup-2026-11-23.zip"), "2026-11-23")
    XCTAssertNil(LorvexDailyBackups.day(fromFileName: "lorvex-backup-2026-02-30.zip"))
    XCTAssertNil(LorvexDailyBackups.day(fromFileName: "lorvex-export.zip"))
    XCTAssertNil(LorvexDailyBackups.day(fromFileName: "lorvex-backup-2026-11-23.zip.tmp"))
    XCTAssertEqual(LorvexDailyBackups.daysToKeep(["not a day", "2026-11-23"]), ["2026-11-23"])
  }

  // MARK: - Writer

  func testEmptyStoreWritesNothingAndATaskMakesTheFirstBackup() async throws {
    let core = try makeCore()
    let empty = try await core.writeDailyBackupIfDue(day: "2026-11-23", appVersion: "1.0.0", now: Date())
    XCTAssertEqual(empty, .emptyStore)
    XCTAssertEqual(try core.dailyBackups(), [])

    _ = try await core.createTask(title: "Keep me", notes: "a note")
    let first = try await core.writeDailyBackupIfDue(day: "2026-11-23", appVersion: "1.0.0", now: Date())
    guard case .written(let backup) = first else { return XCTFail("\(first)") }
    XCTAssertEqual(backup.url.lastPathComponent, "lorvex-backup-2026-11-23.zip")
    XCTAssertEqual(try core.dailyBackups().map(\.day), ["2026-11-23"])
    XCTAssertGreaterThan(try core.dailyBackups().first?.byteCount ?? 0, 0)

    let payload = try core.dailyBackupPayload(day: "2026-11-23")
    XCTAssertEqual(payload.tasks?.map(\.title), ["Keep me"])
    XCTAssertNotNil(payload.nativeTaskGraph, "a backup is the complete ZIP export")

    let again = try await core.writeDailyBackupIfDue(day: "2026-11-23", appVersion: "1.0.0", now: Date())
    XCTAssertEqual(again, .alreadyPresent)

    let folder = LorvexDailyBackups.directory(forDatabasePath: databasePath)
    XCTAssertEqual(
      try folder.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup, true)
  }

  func testDailyBackupKeepsTaskDataWhenASupersededAuthorizationBlocksExactRestore() async throws {
    let core = try makeCore()
    let first = try await core.createTask(title: "Water plants", notes: "")
    _ = try await core.setTaskRecurrence(taskID: first.id, rule: .init(freq: .daily))
    _ = try await core.completeTask(id: first.id)
    let (second, lifecycleVersion) = try core.read { db in
      let row = try XCTUnwrap(
        try Row.fetchOne(
          db,
          sql: "SELECT recurrence_successor_id, lifecycle_version FROM tasks WHERE id = ?",
          arguments: [first.id]))
      return (row[0] as String, row[1] as String)
    }
    _ = try await core.writeDailyBackupIfDue(day: "2026-11-22", appVersion: nil, now: Date())
    _ = try await core.removeTaskRecurrence(taskID: second)
    try core.write { db in
      try db.execute(
        sql: """
          UPDATE tasks SET recurrence_rollover_state = 'authorized',
            recurrence_successor_id = ?, lifecycle_version = ? WHERE id = ?
          """,
        arguments: [second, lifecycleVersion, first.id])
    }

    let outcome = try await core.writeDailyBackupIfDue(day: "2026-11-23", appVersion: nil, now: Date())

    guard case .written = outcome else { return XCTFail("\(outcome)") }
    let latest = try core.dailyBackupPayload(day: "2026-11-23")
    XCTAssertNil(latest.nativeTaskGraph)
    let tasks = try XCTUnwrap(latest.tasks)
    XCTAssertEqual(Set(tasks.map(\.id)), [first.id, second])
    XCTAssertEqual(tasks.first { $0.id == first.id }?.status, "completed")
    XCTAssertEqual(tasks.first { $0.id == second }?.status, "open")
    XCTAssertNotNil(try core.dailyBackupPayload(day: "2026-11-22").nativeTaskGraph)
  }

  func testAWrittenBackupPrunesOlderOnesByTheKeepRule() async throws {
    let core = try makeCore()
    _ = try await core.createTask(title: "Keep me", notes: "")
    guard
      case .written(let seed) = try await core.writeDailyBackupIfDue(
        day: "2026-10-01", appVersion: nil, now: Date())
    else { return XCTFail("seed backup") }
    let folder = seed.url.deletingLastPathComponent()
    let following = (1..<60).compactMap {
      LorvexDateFormatters.ymdUTCAddingDays("2026-10-01", days: $0)
    }
    for day in following {
      try FileManager.default.copyItem(
        at: seed.url,
        to: folder.appendingPathComponent(LorvexDailyBackups.fileName(forDay: day)))
    }
    _ = try await core.writeDailyBackupIfDue(day: "2026-12-01", appVersion: nil, now: Date())
    let present = Set(try core.dailyBackups().map(\.day))
    XCTAssertEqual(present, LorvexDailyBackups.daysToKeep(["2026-10-01"] + following + ["2026-12-01"]))
    XCTAssertEqual(present.count, 11)
    XCTAssertTrue(present.contains("2026-12-01"))
  }

  func testTurningBackupsOffDeletesThemAndStopsNewOnes() async throws {
    let core = try makeCore()
    _ = try await core.createTask(title: "Keep me", notes: "")
    _ = try await core.writeDailyBackupIfDue(day: "2026-11-22", appVersion: nil, now: Date())
    XCTAssertEqual(try core.dailyBackups().count, 1)
    let enabledByDefault = try await core.dailyBackupsEnabled()
    XCTAssertTrue(enabledByDefault)

    try await core.setDailyBackupsEnabled(false)
    XCTAssertEqual(try core.dailyBackups(), [])
    let off = try await core.writeDailyBackupIfDue(day: "2026-11-23", appVersion: nil, now: Date())
    XCTAssertEqual(off, .disabled)
    XCTAssertFalse(
      FileManager.default.fileExists(
        atPath: LorvexDailyBackups.directory(forDatabasePath: databasePath).path))

    try await core.setDailyBackupsEnabled(true)
    let on = try await core.writeDailyBackupIfDue(day: "2026-11-23", appVersion: nil, now: Date())
    guard case .written = on else { return XCTFail("\(on)") }
  }

  func testEraseRemovesTheBackups() async throws {
    let core = try makeCore()
    _ = try await core.createTask(title: "Keep me", notes: "")
    _ = try await core.writeDailyBackupIfDue(day: "2026-11-23", appVersion: nil, now: Date())
    let folder = LorvexDailyBackups.directory(forDatabasePath: databasePath)
    XCTAssertTrue(FileManager.default.fileExists(atPath: folder.path))

    core.closeStoreForCutover()
    try SwiftLorvexCoreService.resetManagedStorage(at: URL(fileURLWithPath: databasePath))
    XCTAssertFalse(FileManager.default.fileExists(atPath: folder.path))
  }

  /// An erase that lands after the export and before the publish bumps the
  /// storage generation; the prepared backup is discarded, so the erased data
  /// never reappears as a backup.
  func testABackupPreparedBeforeAnEraseIsDiscarded() async throws {
    let core = try makeCore()
    _ = try await core.createTask(title: "Erase me", notes: "")
    let path = databasePath
    let outcome = try await SwiftLorvexCoreService.$beforeDailyBackupPublishForTesting.withValue({
      core.closeStoreForCutover()
      _ = try? SwiftLorvexCoreService.resetManagedStorage(at: URL(fileURLWithPath: path))
    }) {
      try await core.writeDailyBackupIfDue(day: "2026-11-23", appVersion: nil, now: Date())
    }
    XCTAssertEqual(outcome, .superseded)
    XCTAssertFalse(
      FileManager.default.fileExists(
        atPath: LorvexDailyBackups.directory(forDatabasePath: path).path))
  }

  /// A backup left on disk while the switch is off (a failed delete, or a
  /// pass that raced the switch) is removed by the next pass.
  func testAPassWhileOffRemovesBackupsLeftBehind() async throws {
    let core = try makeCore()
    _ = try await core.createTask(title: "Keep me", notes: "")
    _ = try await core.writeDailyBackupIfDue(day: "2026-11-22", appVersion: nil, now: Date())
    _ = try await core.setPreference(key: PreferenceKeys.prefDailyBackups, value: "false")
    XCTAssertEqual(try core.dailyBackups().count, 1, "the preference alone deletes nothing")

    let outcome = try await core.writeDailyBackupIfDue(day: "2026-11-23", appVersion: nil, now: Date())
    XCTAssertEqual(outcome, .disabled)
    XCTAssertFalse(
      FileManager.default.fileExists(
        atPath: LorvexDailyBackups.directory(forDatabasePath: databasePath).path))
  }

  /// A file a pass left unfinished goes at the next pass; a backup dated more
  /// than two days after today (a clock set ahead) goes when today's is
  /// written, and one dated a day ahead stays.
  func testUnfinishedAndFarFutureFilesAreRemoved() async throws {
    let core = try makeCore()
    _ = try await core.createTask(title: "Keep me", notes: "")
    guard
      case .written(let seed) = try await core.writeDailyBackupIfDue(
        day: "2026-11-20", appVersion: nil, now: Date())
    else { return XCTFail("seed backup") }
    XCTAssertNotNil(seed.takenAt)
    XCTAssertNotNil(try core.dailyBackups().first?.takenAt)
    let folder = seed.url.deletingLastPathComponent()
    let unfinished = folder.appendingPathComponent(
      LorvexDailyBackups.unfinishedFileName(forDay: "2026-11-21"))
    try Data("partial".utf8).write(to: unfinished)
    for day in ["2026-11-24", "2027-01-01"] {
      try FileManager.default.copyItem(
        at: seed.url, to: folder.appendingPathComponent(LorvexDailyBackups.fileName(forDay: day)))
    }

    _ = try await core.writeDailyBackupIfDue(day: "2026-11-23", appVersion: nil, now: Date())
    XCTAssertFalse(FileManager.default.fileExists(atPath: unfinished.path))
    XCTAssertEqual(try core.dailyBackups().map(\.day), ["2026-11-24", "2026-11-23", "2026-11-20"])
  }

  func testAnInMemoryCoreKeepsNoBackups() async throws {
    let core = try SwiftLorvexCoreService.inMemory()
    _ = try await core.createTask(title: "Preview", notes: "")
    let outcome = try await core.writeDailyBackupIfDue(day: "2026-11-23", appVersion: nil, now: Date())
    XCTAssertEqual(outcome, .unavailable)
    XCTAssertEqual(try core.dailyBackups(), [])
  }

  func testAFailedPassWaitsBeforeTheNextAndIsLogged() async throws {
    let scheduler = LorvexDailyBackupScheduler()
    let core = try makeCore()
    _ = try await core.createTask(title: "Keep me", notes: "")
    let start = Date()
    let written = await scheduler.runIfDue(core: core, day: "2026-11-23", appVersion: nil, now: start)
    guard case .written = written else { return XCTFail("\(String(describing: written))") }

    // A file where the backup folder belongs makes the next publish throw.
    let folder = LorvexDailyBackups.directory(forDatabasePath: databasePath)
    try FileManager.default.removeItem(at: folder)
    try Data().write(to: folder)
    let failed = await scheduler.runIfDue(core: core, day: "2026-11-24", appVersion: nil, now: start)
    XCTAssertNil(failed)
    let soon = await scheduler.runIfDue(
      core: core, day: "2026-11-24", appVersion: nil, now: start.addingTimeInterval(60))
    XCTAssertNil(soon, "no second attempt inside the retry interval")

    let asked = await scheduler.runIfDue(
      core: core, day: "2026-11-24", appVersion: nil, now: start.addingTimeInterval(60),
      ignoringBackoff: true)
    XCTAssertNil(asked, "a pass the person asks for runs at once; this one still fails")
    let logs = try await core.loadRecentLogs(
      limit: 50, offset: 0, since: nil, levels: nil, sources: ["error_log"], redact: false)
    XCTAssertEqual(
      logs.entries.filter { $0.origin == "daily_backup" }.count, 2,
      "the first failure and the asked-for one; the pass held back by the wait logs nothing")

    // The asked-for failure starts the wait again.
    try FileManager.default.removeItem(at: folder)
    let later = await scheduler.runIfDue(
      core: core, day: "2026-11-24", appVersion: nil,
      now: start.addingTimeInterval(60 + LorvexDailyBackupScheduler.retryInterval + 1))
    guard case .written = later else { return XCTFail("\(String(describing: later))") }
  }

  // MARK: - Task recovery

  func testRecoversOnlyMissingTasksAsAnAtomicCopy() async throws {
    let core = try makeCore()
    let list = try await core.createList(name: "Studio", description: nil)
    let prerequisite = try await core.createTask(title: "Get the door code", notes: "")
    let day = "2026-11-23"
    let date = try XCTUnwrap(LorvexDateFormatters.ymdUTC.date(from: day))
    let task = try await core.createTask(
      TaskCreateDraft(
        title: "Book the studio", notes: "Keep the booking reference", listID: list.id,
        priority: .p1, estimatedMinutes: 20, dueDate: date, plannedDate: date, plannedTime: 600..<620,
        tags: ["Music"], dependsOn: [prerequisite.id]))
    let checklist = try await core.addTaskChecklistItem(taskID: task.id, text: "Check availability")
    let item = try XCTUnwrap(checklist.checklistItems.first)
    _ = try await core.toggleTaskChecklistItem(itemID: item.id, completed: true)
    _ = try await core.addTaskReminder(taskID: task.id, reminderAt: "2027-01-23T10:00:00Z")
    let backup = try await core.writeDailyBackupIfDue(day: day, appVersion: nil, now: Date())
    guard case .written = backup else { return XCTFail("Expected a written backup, received \(backup)") }

    _ = try await core.archiveTask(id: task.id)
    let trashed = try await core.recoverableBackupTasks(day: day)
    XCTAssertTrue(trashed.isEmpty, "Trash is still live storage")
    try await core.permanentlyDeleteTask(id: task.id)
    let missing = try await core.recoverableBackupTasks(day: day)
    XCTAssertEqual(missing.map(\.id), [task.id])
    let request = LorvexBackupTaskRecoveryRequest(task: try XCTUnwrap(missing.first))
    async let first = core.recoverBackupTask(request)
    async let retry = core.recoverBackupTask(request)
    let results = try await [first, retry]
    XCTAssertEqual(results, [true, true])
    let copy = try await core.loadTask(id: request.copyID)
    XCTAssertNotEqual(copy.id, task.id)
    XCTAssertEqual(copy.title, task.title)
    XCTAssertEqual(copy.notes, task.notes)
    XCTAssertEqual(copy.priority, task.priority)
    XCTAssertEqual(copy.estimatedMinutes, task.estimatedMinutes)
    XCTAssertEqual(copy.dueDate, task.dueDate)
    XCTAssertEqual(copy.listID, list.id)
    XCTAssertEqual(copy.tags, task.tags)
    XCTAssertEqual(copy.status, .open)
    XCTAssertNil(copy.plannedDate)
    XCTAssertNil(copy.plannedTime)
    XCTAssertTrue(copy.reminders.isEmpty)
    XCTAssertTrue(copy.dependsOn.isEmpty)
    XCTAssertEqual(copy.checklistItems.map(\.text), [item.text])
    XCTAssertNotEqual(copy.checklistItems.first?.id, item.id)
    XCTAssertNotNil(copy.checklistItems.first?.completedAt)

    try await core.setDailyBackupsEnabled(false)
    let repeated = try await core.recoverBackupTask(request)
    XCTAssertTrue(repeated)
    let repeatedCopy = try await core.loadTask(id: request.copyID)
    XCTAssertEqual(repeatedCopy.checklistItems.first?.id, copy.checklistItems.first?.id)
    do {
      _ = try await core.loadTask(id: task.id)
      XCTFail("Recovery must leave the original task deleted")
    } catch LorvexCoreError.taskNotFound {}
  }

  func testCannotRecoverAfterTheSelectedBackupWasRemoved() async throws {
    let core = try makeCore()
    let task = try await core.createTask(title: "A missing task", notes: "")
    let day = "2026-11-23"
    _ = try await core.writeDailyBackupIfDue(day: day, appVersion: nil, now: Date())
    try await core.permanentlyDeleteTask(id: task.id)
    let candidates = try await core.recoverableBackupTasks(day: day)
    XCTAssertEqual(candidates.map(\.id), [task.id])
    let request = LorvexBackupTaskRecoveryRequest(task: try XCTUnwrap(candidates.first))
    try await core.setDailyBackupsEnabled(false)
    do {
      _ = try await core.recoverBackupTask(request)
      XCTFail("The selected backup no longer exists")
    } catch LorvexCoreError.validation {}
    do {
      _ = try await core.loadTask(id: request.copyID)
      XCTFail("Recovery from a removed backup must create nothing")
    } catch LorvexCoreError.taskNotFound {}
  }

  func testSameDayReplacementInvalidatesRecoverySelection() async throws {
    let core = try makeCore()
    let task = try await core.createTask(title: "Removed task", notes: "")
    _ = try await core.createTask(title: "Kept task", notes: "")
    let day = "2026-11-23"
    _ = try await core.writeDailyBackupIfDue(day: day, appVersion: nil, now: Date())
    try await core.permanentlyDeleteTask(id: task.id)
    let candidates = try await core.recoverableBackupTasks(day: day)
    let request = LorvexBackupTaskRecoveryRequest(task: try XCTUnwrap(candidates.first))
    try await core.setDailyBackupsEnabled(false)
    try await core.setDailyBackupsEnabled(true)
    let replacement = try await core.writeDailyBackupIfDue(day: day, appVersion: nil, now: Date())
    guard case .written = replacement else { return XCTFail("Expected a backup at the same path") }
    do {
      _ = try await core.recoverBackupTask(request)
      XCTFail("A candidate from the old backup must not be recovered")
    } catch let LorvexCoreError.validation(field, _) {
      XCTAssertEqual(field, "backup")
    }
  }

  func testBackupReplacementBetweenDecodeAndWritePreventsRecovery() async throws {
    let core = try makeCore()
    let task = try await core.createTask(title: "Removed task", notes: "")
    let day = "2026-11-23"
    let backup = try await core.writeDailyBackupIfDue(day: day, appVersion: nil, now: Date())
    guard case .written(let original) = backup else { return XCTFail("Expected a written backup") }
    try await core.permanentlyDeleteTask(id: task.id)
    let candidates = try await core.recoverableBackupTasks(day: day)
    let request = LorvexBackupTaskRecoveryRequest(task: try XCTUnwrap(candidates.first))
    let replacement = directory.appendingPathComponent("replacement.zip")
    try FileManager.default.copyItem(at: original.url, to: replacement)

    do {
      _ = try await SwiftLorvexCoreService.$afterWriteStateBarrierForTesting.withValue({
        XCTAssertEqual(rename(replacement.path, original.url.path), 0)
      }) {
        try await core.recoverBackupTask(request)
      }
      XCTFail("A write must check the file again even after it has decoded successfully")
    } catch let LorvexCoreError.validation(field, _) {
      XCTAssertEqual(field, "backup")
    }
  }

  // MARK: - Fixture

  private var databasePath: String { directory.appendingPathComponent("lorvex.sqlite").path }

  private func makeCore() throws -> SwiftLorvexCoreService {
    let schemaURL = URL(fileURLWithPath: #filePath)
      .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
      .deletingLastPathComponent().deletingLastPathComponent()
      .appendingPathComponent("schema/schema.sql")
    return SwiftLorvexCoreService(
      databasePath: databasePath, schemaSQL: try String(contentsOf: schemaURL, encoding: .utf8))
  }
}
