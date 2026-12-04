import Darwin
import Foundation
import GRDB
import LorvexDomain
import LorvexRuntime

struct LorvexRecoverableBackupTask: Identifiable, Sendable {
  let id: LorvexTask.ID
  let title: String
  fileprivate let source: RecoveryBackupSource
}

/// One intentional copy. Retry the same request to keep the copy's identity.
struct LorvexBackupTaskRecoveryRequest: Sendable {
  let taskID: LorvexTask.ID
  let copyID: LorvexTask.ID
  fileprivate let source: RecoveryBackupSource

  init(task: LorvexRecoverableBackupTask) {
    self.taskID = task.id
    self.copyID = EntityID.newEntityIDString()
    self.source = task.source
  }

  func matches(_ task: LorvexRecoverableBackupTask) -> Bool {
    taskID == task.id && source == task.source
  }
}

protocol LorvexBackupTaskRecovering: Sendable {
  func recoverableBackupTasks(day: String) async throws -> [LorvexRecoverableBackupTask]

  /// Returns false when the original is present again. A retry of an already
  /// committed request returns true with the same copy identity.
  func recoverBackupTask(_ request: LorvexBackupTaskRecoveryRequest) async throws -> Bool
}

extension SwiftLorvexCoreService: LorvexBackupTaskRecovering {
  func recoverableBackupTasks(day: String) async throws -> [LorvexRecoverableBackupTask] {
    guard let path = try onDiskDatabasePath(),
      let backup = try dailyBackups().first(where: { $0.day == day })
    else { throw RecoveryBackupSource.unavailable }
    let source = try RecoveryBackupSource(databasePath: path, backup: backup)
    let payload = try source.readPayload()
    // Include Trash. Archived tasks can still be restored through their own UI.
    let liveIDs = try read { db in
      try source.checkAvailable(in: db)
      return try Set(String.fetchAll(db, sql: "SELECT id FROM tasks"))
    }
    return (payload.tasks ?? [])
      .filter { !liveIDs.contains($0.id) }
      .map { LorvexRecoverableBackupTask(id: $0.id, title: $0.title, source: source) }
  }

  func recoverBackupTask(_ request: LorvexBackupTaskRecoveryRequest) async throws -> Bool {
    // A committed request can be retried even after its source was pruned.
    if try read({ try Self.recoveryTaskExists(request.copyID, in: $0) }) { return true }
    let payload = try request.source.readPayload()
    guard var task = payload.tasks?.first(where: { $0.id == request.taskID }),
      let priority = LorvexTask.Priority(rawValue: task.priority)
    else {
      throw LorvexCoreError.validation(
        field: "task", message: "This backup has no recoverable task with that ID.")
    }
    let dueDate = try task.dueDate.map { raw in
      guard
        let date = LorvexDateFormatters.iso8601Fractional.date(from: raw)
          ?? LorvexDateFormatters.iso8601.date(from: raw)
      else {
        throw LorvexCoreError.validation(
          field: "due date", message: "The backup's due date is invalid.")
      }
      return date
    }
    // Recover a new open task. Old reminder dates, recurrence, dependencies,
    // and planned times belong to the deleted task's original identity.
    task.id = request.copyID
    task.status = LorvexTask.Status.open.rawValue
    task.plannedStartTime = nil
    task.plannedEndTime = nil
    task.reminders = nil
    task.recurrence = nil
    task.checklist = task.checklist?.map {
      ExportChecklistItem(position: $0.position, text: $0.text, completed: $0.completed)
    }

    return try Self.$currentInitiator.withValue(Self.ChangelogInitiator.importAttribution) {
      try withWrite { db, hlc, deviceID in
        if try Self.recoveryTaskExists(request.copyID, in: db) { return true }
        // Decode off the write lock, then make sure this is still the source
        // the user selected. A reset or a new file on the same day invalidates it.
        try request.source.checkAvailable(in: db)
        if try Self.recoveryTaskExists(request.taskID, in: db) { return false }
        var copy = task
        if let listID = copy.listID,
          try Int.fetchOne(
            db, sql: "SELECT 1 FROM lists WHERE id = ? AND archived_at IS NULL",
            arguments: [listID]) == nil
        {
          copy.listID = nil
        }
        guard
          try self.importTaskRecordInTx(
            db, hlc: hlc, deviceId: deviceID, task: copy,
            priority: priority, dueDate: dueDate, plannedDate: nil, availableFrom: nil,
            dependenciesToApply: [])
        else {
          throw LorvexCoreError.validation(
            field: "task", message: "This recovery copy is no longer available.")
        }
        return true
      }
    }
  }

  private static func recoveryTaskExists(_ id: LorvexTask.ID, in db: Database) throws -> Bool {
    try Int.fetchOne(db, sql: "SELECT 1 FROM tasks WHERE id = ?", arguments: [id]) != nil
  }
}

private struct RecoveryBackupSource: Equatable, Sendable {
  let backup: LorvexDailyBackup
  private let databasePath: String
  private let generation: Int?
  private let version: FileVersion

  init(databasePath: String, backup: LorvexDailyBackup) throws {
    self.databasePath = databasePath
    self.backup = backup
    self.generation = ManagedStorageGeneration.read(forDatabase: databasePath)
    guard let version = FileVersion.at(backup.url) else { throw Self.unavailable }
    self.version = version
  }

  func readPayload() throws -> LorvexDataExportPayload {
    let descriptor = open(backup.url.path, O_RDONLY | O_NONBLOCK | O_NOFOLLOW)
    guard descriptor >= 0 else { throw Self.unavailable }
    let handle = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
    defer { try? handle.close() }
    var status = stat()
    guard fstat(descriptor, &status) == 0, FileVersion(status) == version else {
      throw Self.unavailable
    }
    let limit = LorvexImportLimits.maxSourceBytes
    guard version.size <= limit else {
      throw LorvexImportLimits.SourceTooLargeError(size: version.size, limit: limit)
    }
    let data = try handle.read(upToCount: version.size + 1) ?? Data()
    try LorvexImportLimits.assertWithinSourceBound(data)
    guard data.count == version.size,
      fstat(descriptor, &status) == 0, FileVersion(status) == version
    else { throw Self.unavailable }
    return try LorvexDataImporter.decode(data)
  }

  func checkAvailable(in db: Database) throws {
    let openPath = try String.fetchOne(
      db, sql: "SELECT file FROM pragma_database_list WHERE name = 'main'")
    guard let openPath,
      URL(fileURLWithPath: openPath).resolvingSymlinksInPath()
        == URL(fileURLWithPath: databasePath).resolvingSymlinksInPath(),
      ManagedStorageGeneration.read(forDatabase: databasePath) == generation,
      FileVersion.at(backup.url) == version,
      try String.fetchOne(
        db, sql: "SELECT value FROM preferences WHERE key = ?",
        arguments: [PreferenceKeys.prefDailyBackups]) != "false"
    else { throw Self.unavailable }
  }

  static var unavailable: LorvexCoreError {
    .validation(
      field: "backup", message: "This daily backup is no longer available on this device.")
  }

  private struct FileVersion: Equatable, Sendable {
    let device: dev_t
    let inode: ino_t
    let changeSeconds: Int
    let changeNanoseconds: Int
    let size: Int

    init?(_ status: stat) {
      guard status.st_mode & S_IFMT == S_IFREG else { return nil }
      device = status.st_dev
      inode = status.st_ino
      changeSeconds = status.st_ctimespec.tv_sec
      changeNanoseconds = status.st_ctimespec.tv_nsec
      size = Int(status.st_size)
    }

    static func at(_ url: URL) -> Self? {
      var status = stat()
      return lstat(url.path, &status) == 0 ? Self(status) : nil
    }
  }
}
