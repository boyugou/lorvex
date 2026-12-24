import Foundation
import Testing

@testable import LorvexApple
@testable import LorvexCore
@testable import LorvexMobile

/// An unreadable database is set aside and replaced by an empty one. The
/// notice about it offers the last daily backup from before, and one button
/// brings it back.
@Suite("Restoring a backup after a database was set aside")
struct DatabaseRecoveryRestoreTests {
  /// The core over the fresh database that replaced a damaged one, beside the
  /// damaged file and, when asked for, a backup from before.
  private struct Replaced {
    let directory: URL
    let core: SwiftLorvexCoreService
  }

  private func replacedStore(hasBackup: Bool = true) async throws -> Replaced {
    let directory = FileManager.default.temporaryDirectory
      .appendingPathComponent("lorvex-restore-offer-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    let database = directory.appendingPathComponent("db.sqlite")
    let before = SwiftLorvexCoreService(databasePath: database.path)
    let list = try await before.createList(name: "Trip", description: nil)
    _ = try await before.createTask(.init(title: "Book the ferry", listID: list.id))
    let now = Date()
    if hasBackup {
      _ = try await before.writeDailyBackupIfDue(
        day: "2026-12-20", appVersion: nil, now: now.addingTimeInterval(-7_200))
    }
    before.closeStoreForCutover()

    // The backup's date is its file's.
    for file in LorvexDailyBackups.list(in: LorvexDailyBackups.directory(forDatabasePath: database.path)) {
      try FileManager.default.setAttributes(
        [.modificationDate: now.addingTimeInterval(-7_200)], ofItemAtPath: file.url.path)
    }

    for suffix in ["-wal", "-shm"] {
      try? FileManager.default.removeItem(atPath: database.path + suffix)
    }
    try Data(repeating: 0x5A, count: 8_192).write(to: database)
    let core = SwiftLorvexCoreService(databasePath: database.path)
    _ = try core.store()
    #expect(await core.pendingDatabaseRecoveryNotice() != nil)
    return Replaced(directory: directory, core: core)
  }

  @Test("the backup offered is the newest from before the database was set aside")
  func offersTheBackupFromBefore() async throws {
    let replaced = try await replacedStore()
    defer { try? FileManager.default.removeItem(at: replaced.directory) }
    // The fresh database has been used and backed up since.
    _ = try await replaced.core.createTask(.init(title: "Added since"))
    _ = try await replaced.core.writeDailyBackupIfDue(day: "2026-12-21", appVersion: nil, now: Date())
    #expect(try replaced.core.dailyBackups().map(\.day) == ["2026-12-21", "2026-12-20"])

    let notice = try #require(await replaced.core.pendingDatabaseRecoveryNotice())
    #expect(try await replaced.core.backup(before: notice)?.day == "2026-12-20")
    let unknown = DatabaseRecoveryNotice(backupPath: "/elsewhere/other.bak", reason: "")
    #expect(try await replaced.core.backup(before: unknown) == nil)
  }

  @Test("on the Mac, the notice names the backup and the button brings its tasks back")
  @MainActor
  func restoresOnTheMac() async throws {
    let replaced = try await replacedStore()
    defer { try? FileManager.default.removeItem(at: replaced.directory) }
    let added = try await replaced.core.createTask(.init(title: "Added since"))
    let store = AppStore(
      core: replaced.core, taskSearchIndexer: RecordingTaskSearchIndexer(),
      widgetSnapshotPublisher: RecordingWidgetSnapshotPublisher())
    await store.refresh()
    let backup = try #require(store.databaseRecoveryBackup)
    #expect(store.databaseRecoveryMessage?.contains(DatabaseRecoveryOffer.message(for: backup)) == true)

    await store.restoreDatabaseRecoveryBackup()
    #expect(store.errorMessage == nil)
    #expect(store.databaseRecoveryMessage == nil)
    let titles = try await replaced.core.loadSearchIndexTasks().map(\.title)
    #expect(Set(titles) == ["Book the ferry", "Added since"])
    #expect(try await replaced.core.loadTask(id: added.id).title == "Added since")
    #expect(try await replaced.core.loadLists().lists.contains { $0.name == "Trip" })
    #expect(await replaced.core.pendingDatabaseRecoveryNotice() == nil)
  }

  @Test("on iPhone, the notice names the backup and the button brings its tasks back")
  @MainActor
  func restoresOnIPhone() async throws {
    let replaced = try await replacedStore()
    defer { try? FileManager.default.removeItem(at: replaced.directory) }
    let store = MobileStore(core: replaced.core)
    await store.refresh()
    let backup = try #require(store.databaseRecoveryBackup)
    #expect(store.databaseRecoveryMessage?.contains(DatabaseRecoveryOffer.message(for: backup)) == true)

    await store.restoreDatabaseRecoveryBackup()
    #expect(store.errorMessage == nil)
    #expect(try await replaced.core.loadSearchIndexTasks().map(\.title) == ["Book the ferry"])
    #expect(await replaced.core.pendingDatabaseRecoveryNotice() == nil)
  }

  @Test("a backup that cannot be read says so, and the notice stays for the next launch")
  @MainActor
  func aDamagedBackupKeepsTheNotice() async throws {
    let replaced = try await replacedStore()
    defer { try? FileManager.default.removeItem(at: replaced.directory) }
    let store = AppStore(
      core: replaced.core, taskSearchIndexer: RecordingTaskSearchIndexer(),
      widgetSnapshotPublisher: RecordingWidgetSnapshotPublisher())
    await store.refresh()
    let backup = try #require(store.databaseRecoveryBackup)
    try Data("not a zip".utf8).write(to: backup.url)
    // The alert closes as its button is pressed, before the restore begins.
    store.showsDatabaseRecoveryNotice = false
    await store.restoreDatabaseRecoveryBackup()
    #expect(store.errorMessage != nil)
    #expect(await replaced.core.pendingDatabaseRecoveryNotice() != nil)
  }

  @Test("without a backup from before, the notice offers none")
  @MainActor
  func offersNothingWithoutABackup() async throws {
    let replaced = try await replacedStore(hasBackup: false)
    defer { try? FileManager.default.removeItem(at: replaced.directory) }
    let store = MobileStore(core: replaced.core)
    await store.refresh()
    #expect(store.databaseRecoveryMessage != nil)
    #expect(store.databaseRecoveryBackup == nil)
  }
}
