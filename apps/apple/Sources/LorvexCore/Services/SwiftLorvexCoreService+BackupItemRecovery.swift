import Darwin
import Foundation
import GRDB
import LorvexDomain
import LorvexRuntime
import LorvexStore

/// Something a daily backup holds and the workspace no longer does.
struct LorvexRecoverableBackupItem: Identifiable, Sendable {
  enum Kind: CaseIterable, Sendable { case task, habit, event, memory }

  let kind: Kind
  let id: String
  let title: String
  /// The day of an event, which several events of one title differ in.
  var day: String?
  /// The day a later part of a split series begins.
  fileprivate var boundaryDay: String?
  fileprivate let source: RecoveryBackupSource
}

/// One intentional copy. Retry the same request to keep the copy's identity.
struct LorvexBackupItemRecoveryRequest: Sendable {
  let kind: LorvexRecoverableBackupItem.Kind
  let itemID: String
  let copyID: String
  /// The series an event's copy belongs to. A later part has an ID of its own in it.
  fileprivate let rootID: String
  fileprivate let source: RecoveryBackupSource

  init(item: LorvexRecoverableBackupItem) {
    self.kind = item.kind
    self.itemID = item.id
    self.rootID = EntityID.newEntityIDString()
    self.copyID = BackupEventCopy.id(rootID: rootID, boundaryDay: item.boundaryDay)
    self.source = item.source
  }

  func matches(_ item: LorvexRecoverableBackupItem) -> Bool {
    itemID == item.id && source == item.source
  }
}

protocol LorvexBackupItemRecovering: Sendable {
  func recoverableBackupItems(day: String) async throws -> [LorvexRecoverableBackupItem]

  /// Returns false when the original or an earlier copy of it is present. A retry of an already
  /// committed request returns true with the same copy identity.
  func recoverBackupItem(_ request: LorvexBackupItemRecoveryRequest) async throws -> Bool

  /// The tasks in the Trash, the last one archived first. They need no backup to come back.
  func archivedTasks() async throws -> [LorvexArchivedTask]
  func unarchiveTask(id: LorvexTask.ID) async throws -> LorvexTask
}

extension SwiftLorvexCoreService: LorvexBackupItemRecovering {
  func recoverableBackupItems(day: String) async throws -> [LorvexRecoverableBackupItem] {
    guard let path = try onDiskDatabasePath(),
      let backup = try dailyBackups().first(where: { $0.day == day })
    else { throw RecoveryBackupSource.unavailable }
    let source = try RecoveryBackupSource(databasePath: path, backup: backup)
    let payload = try source.readPayload()
    // Include Trash and archived habits, which their own pages restore, a habit
    // or memory that sync merged into another of the same name, and a memory
    // that was written again with the same text.
    let present = try read { db in
      try source.checkAvailable(in: db)
      let ids = try Set(
        String.fetchAll(
          db,
          sql: """
            SELECT id FROM tasks UNION ALL SELECT id FROM habits UNION ALL SELECT id FROM calendar_events
            UNION ALL SELECT id FROM memories
            UNION ALL SELECT source_id FROM sync_entity_redirects
            WHERE (source_type = 'habit' AND target_id IN (SELECT id FROM habits))
               OR (source_type = 'memory' AND target_id IN (SELECT id FROM memories))
            """))
      let rewritten = try (payload.memory ?? []).filter { memory in
        try Int.fetchOne(
          db, sql: "SELECT 1 FROM memories WHERE key = ? AND content = ?", arguments: [memory.key, memory.content])
          != nil
      }
      return try ids.union(Self.recoveredCopies(in: db).keys).union(rewritten.map(Self.recoveryID))
    }
    let tasks = (payload.tasks ?? []).map {
      LorvexRecoverableBackupItem(kind: .task, id: $0.id, title: $0.title, source: source)
    }
    let habits = (payload.habits ?? []).map {
      LorvexRecoverableBackupItem(kind: .habit, id: $0.id, title: $0.name, source: source)
    }
    let memories = (payload.memory ?? []).map {
      LorvexRecoverableBackupItem(
        kind: .memory, id: Self.recoveryID(of: $0), title: MemoryEntry.displayTitle(forKey: $0.key), source: source)
    }
    let boundaryDays = BackupEventCopy.boundaryDays(in: payload)
    let events = BackupEventCopy.parts(in: payload)
      .map { event in
        let boundaryDay = boundaryDays[event.id]
        // A repeating part can have begun before its boundary, where it does not show.
        let day = event.recurrence == nil ? event.startDate : max(event.startDate, boundaryDay ?? "")
        return (
          LorvexRecoverableBackupItem(
            kind: .event, id: event.id, title: event.title, day: day, boundaryDay: boundaryDay,
            source: source), (day, event.startTime)
        )
      }
      .sorted { $0.1 > $1.1 }
      .map(\.0)
    return (tasks + habits + events + memories).filter { !present.contains($0.id) }
  }

  func recoverBackupItem(_ request: LorvexBackupItemRecoveryRequest) async throws -> Bool {
    // A committed request can be retried even after its source was pruned.
    if try read({ try Self.recoveryItemExists(request.copyID, kind: request.kind, in: $0) }) { return true }
    // Decode off the write lock.
    let payload = try request.source.readPayload()
    let write = try recoveryWrite(for: request, from: payload)
    return try Self.$currentInitiator.withValue(Self.ChangelogInitiator.importAttribution) {
      try withWrite { db, hlc, deviceID in
        if try Self.recoveryItemExists(request.copyID, kind: request.kind, in: db) { return true }
        // Make sure this is still the source the user selected. A reset or a
        // new file on the same day invalidates it.
        try request.source.checkAvailable(in: db)
        var copies = try Self.recoveredCopies(in: db)
        if try copies[request.itemID] != nil
          || Self.recoveryItemExists(request.itemID, kind: request.kind, in: db)
        {
          return false
        }
        guard try write(db, hlc, deviceID) else {
          throw LorvexCoreError.validation(
            field: "backup item", message: "This recovery copy is no longer available.")
        }
        copies[request.itemID] = request.copyID
        try db.execute(
          sql: """
            INSERT INTO device_state (key, value) VALUES (?, ?)
            ON CONFLICT(key) DO UPDATE SET value = excluded.value
            """,
          arguments: [
            PreferenceKeys.devRecoveredBackupItems,
            String(decoding: try JSONEncoder().encode(copies), as: UTF8.self),
          ])
        return true
      }
    }
  }

  /// The copies this device made that are still there, by the ID of what each
  /// one copies. An item is offered again once its copy is deleted.
  private static func recoveredCopies(in db: Database) throws -> [String: String] {
    guard
      let raw = try String.fetchOne(
        db, sql: "SELECT value FROM device_state WHERE key = ?",
        arguments: [PreferenceKeys.devRecoveredBackupItems]),
      let copies = try? JSONDecoder().decode([String: String].self, from: Data(raw.utf8))
    else { return [:] }
    return try copies.filter { copy in
      try LorvexRecoverableBackupItem.Kind.allCases.contains {
        try recoveryItemExists(copy.value, kind: $0, in: db)
      }
    }
  }

  private typealias RecoveryWrite = (Database, HlcSession, String) throws -> Bool

  private func recoveryWrite(
    for request: LorvexBackupItemRecoveryRequest, from payload: LorvexDataExportPayload
  ) throws -> RecoveryWrite {
    let write: RecoveryWrite? =
      switch request.kind {
      case .task:
        try payload.tasks?.first { $0.id == request.itemID }
          .flatMap { try taskRecoveryWrite($0, copyID: request.copyID) }
      case .habit:
        payload.habits?.first { $0.id == request.itemID }
          .map { habitRecoveryWrite($0, copyID: request.copyID) }
      case .event:
        eventRecoveryWrite(request, from: payload)
      case .memory:
        try payload.memory?.first { Self.recoveryID(of: $0) == request.itemID }
          .map { try memoryRecoveryWrite($0, copyID: request.copyID) }
      }
    guard let write else {
      throw LorvexCoreError.validation(
        field: "backup item", message: "This backup has no recoverable item with that ID.")
    }
    return write
  }

  private func taskRecoveryWrite(_ backup: ExportTask, copyID: String) throws -> RecoveryWrite? {
    guard let priority = LorvexTask.Priority(rawValue: backup.priority) else { return nil }
    let dueDate = try backup.dueDate.map { raw in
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
    var task = backup
    task.id = copyID
    task.status = LorvexTask.Status.open.rawValue
    task.plannedStartTime = nil
    task.plannedEndTime = nil
    task.reminders = nil
    task.recurrence = nil
    task.checklist = task.checklist?.map {
      ExportChecklistItem(position: $0.position, text: $0.text, completed: $0.completed)
    }
    return { [task] db, hlc, deviceID in
      var copy = task
      if let listID = copy.listID,
        try Int.fetchOne(
          db, sql: "SELECT 1 FROM lists WHERE id = ? AND archived_at IS NULL",
          arguments: [listID]) == nil
      {
        copy.listID = nil
      }
      return try self.importTaskRecordInTx(
        db, hlc: hlc, deviceId: deviceID, task: copy,
        priority: priority, dueDate: dueDate, plannedDate: nil, availableFrom: nil,
        dependenciesToApply: [])
    }
  }

  /// The habit with its check-ins, skipped days and reminders. It is active,
  /// so that it is found where habits are. Active habits have different names,
  /// so the copy gets a number when its name has been used again.
  private func habitRecoveryWrite(_ backup: ExportHabit, copyID: String) -> RecoveryWrite {
    var habit = backup
    habit.id = copyID
    habit.archived = false
    for index in habit.reminderPolicies.indices {
      habit.reminderPolicies[index].id = EntityID.newEntityIDString()
    }
    return { [habit] db, hlc, deviceID in
      var copy = habit
      var number = 1
      while try Self.isActiveHabitName(copy.name, in: db) {
        number += 1
        copy.name = "\(habit.name) \(number)"
      }
      return try self.importHabitRecordInTx(db, hlc: hlc, deviceId: deviceID, habit: copy)
    }
  }

  private static func isActiveHabitName(_ name: String, in db: Database) throws -> Bool {
    try Int.fetchOne(
      db, sql: "SELECT 1 FROM habits WHERE lookup_key = ? AND archived = 0",
      arguments: [normalizeLookupKey(name)]) != nil
  }

  /// The memory with its text. Memories have different keys, so the copy gets
  /// a number when its key has been used again.
  private func memoryRecoveryWrite(_ backup: ExportMemoryEntry, copyID: String) throws -> RecoveryWrite {
    var memory = backup
    memory.id = copyID
    let original = try Self.normalizedMemoryKey(backup.key)
    let content = try Memory.normalizeContent(backup.content)
    let updatedAt = try Self.canonicalImportTimestamp(
      backup.updatedAt, field: "memory updatedAt", fallback: SyncTimestampFormat.syncTimestampNow())
    return { [memory] db, hlc, deviceID in
      var key = original
      var stem = original
      var number = 1
      while try MemoryRepo.getMemoryEntry(db, key: key) != nil {
        number += 1
        let suffix = " \(number)"
        // Keys are limited in scalars, but the copy must keep whole characters.
        let room = ValidationLimits.kvKeyMaxChars - suffix.unicodeScalars.count
        while stem.unicodeScalars.count > room { stem.removeLast() }
        key = try Self.normalizedMemoryKey(stem + suffix)
      }
      _ = try self.upsertImportedMemoryInTx(
        db, hlc: hlc, deviceId: deviceID, key: key, entry: memory, content: content, now: updatedAt)
      return true
    }
  }

  /// Backups made before memories were exported with their ID know one by its key.
  private static func recoveryID(of memory: ExportMemoryEntry) -> String { memory.id ?? memory.key }

  private func eventRecoveryWrite(
    _ request: LorvexBackupItemRecoveryRequest, from payload: LorvexDataExportPayload
  ) -> RecoveryWrite {
    let place = BackupEventCopy.place(of: request.itemID, in: payload)
    return { db, hlc, deviceID in
      let livePart = try String.fetchOne(
        db,
        sql: """
          SELECT MIN(cutover_date) FROM calendar_series_cutovers
          WHERE lineage_root_id = ? AND state = 'active' AND cutover_date > ?
          """,
        arguments: [place.rootID, place.boundaryDay ?? ""])
      guard
        let copy = BackupEventCopy(
          of: request.itemID, rootID: request.rootID, in: payload, endingBy: livePart)
      else { return false }
      return try self.importCalendarBundleInTx(
        db, hlc: hlc, deviceId: deviceID, cutovers: copy.cutovers, events: copy.events
      ).importedEvents > 0
    }
  }

  private static func recoveryItemExists(
    _ id: String, kind: LorvexRecoverableBackupItem.Kind, in db: Database
  ) throws -> Bool {
    let table =
      switch kind {
      case .task: "tasks"
      case .habit: "habits"
      case .event: "calendar_events"
      case .memory: "memories"
      }
    return try Int.fetchOne(db, sql: "SELECT 1 FROM \(table) WHERE id = ?", arguments: [id]) != nil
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
