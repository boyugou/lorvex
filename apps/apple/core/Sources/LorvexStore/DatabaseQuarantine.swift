import Foundation

/// The marker survives process exits between moving a damaged database and
/// recording its notice in the replacement. Managed callers hold the exclusive
/// storage cutover lock while moving files or consuming the marker.
enum DatabaseQuarantine {
  struct Interrupted: Error {}

  /// Keep a notice write failure out of the SQLite open-fault classifier.
  struct NoticeWriteFailed: Error {
    let underlying: any Error
  }

  struct Pending {
    let recovery: LorvexStore.DatabaseRecovery
    let latestArchive: URL
  }

  private struct Marker: Codable {
    let backupName: String
    let reason: String
    // A crash during schema setup can leave a partial replacement to move.
    // Keep the original archive as the notice's recovery target.
    let replacementName: String?
  }

  static func markerURL(for url: URL) -> URL {
    url.appendingPathExtension("quarantine.json")
  }

  static func pending(at url: URL) throws -> Pending? {
    let data: Data
    do {
      data = try Data(contentsOf: markerURL(for: url))
    } catch let error as CocoaError
      where error.code == .fileReadNoSuchFile || error.code == .fileNoSuchFile
    {
      return nil
    }
    let marker = try JSONDecoder().decode(Marker.self, from: data)
    let backup = try archiveURL(named: marker.backupName, for: url)
    // Writing the marker alone does not prove that the main file moved.
    guard FileManager.default.fileExists(atPath: backup.path) else { return nil }
    let latestArchive = try marker.replacementName.map { try archiveURL(named: $0, for: url) }
    return .init(
      recovery: .init(backupURL: backup, reason: marker.reason),
      latestArchive: latestArchive ?? backup)
  }

  private static func archiveURL(named name: String, for url: URL) throws -> URL {
    guard name.hasPrefix(url.lastPathComponent + ".incompatible-"),
      name.hasSuffix(".bak"),
      !name.contains("/")
    else { throw CocoaError(.fileReadCorruptFile) }
    return url.deletingLastPathComponent().appendingPathComponent(name)
  }

  static func moveDatabase(
    at url: URL, reason: String, previousRecovery: LorvexStore.DatabaseRecovery?,
    checkAvailability: (() throws -> Void)?
  ) throws -> LorvexStore.DatabaseRecovery {
    let fm = FileManager.default
    let backup = uniqueBackupURL(for: url, fm: fm)
    let recovery = previousRecovery ?? .init(backupURL: backup, reason: reason)
    let marker = Marker(
      backupName: recovery.backupURL.lastPathComponent, reason: recovery.reason,
      replacementName: previousRecovery == nil ? nil : backup.lastPathComponent)
    try JSONEncoder().encode(marker).write(to: markerURL(for: url), options: .atomic)
    try checkAvailability?()
    try fm.moveItem(at: url, to: backup)
    try checkAvailability?()
    try moveSidecars(from: url, to: backup)
    return recovery
  }

  static func moveSidecars(from url: URL, to backup: URL) throws {
    let fm = FileManager.default
    guard fm.fileExists(atPath: backup.path) else { throw CocoaError(.fileNoSuchFile) }
    for suffix in ["-wal", "-shm"] {
      let source = URL(fileURLWithPath: url.path + suffix)
      guard fm.fileExists(atPath: source.path) else { continue }
      try fm.moveItem(at: source, to: URL(fileURLWithPath: backup.path + suffix))
    }
  }

  static func clearMarker(for url: URL) throws {
    try FileManager.default.removeItem(at: markerURL(for: url))
  }

  private static func uniqueBackupURL(for url: URL, fm: FileManager) -> URL {
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.timeZone = TimeZone(identifier: "UTC")
    formatter.dateFormat = "yyyyMMdd-HHmmss-SSS"
    let stamp = formatter.string(from: Date())
    func isFree(_ candidate: URL) -> Bool {
      !["", "-wal", "-shm"].contains { fm.fileExists(atPath: candidate.path + $0) }
    }
    let base = url.appendingPathExtension("incompatible-\(stamp).bak")
    if isFree(base) { return base }
    var counter = 2
    while true {
      let candidate = url.appendingPathExtension("incompatible-\(stamp)-\(counter).bak")
      if isFree(candidate) { return candidate }
      counter += 1
    }
  }
}
