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
    let latestArchive = try marker.replacementName.map {
      try archiveURL(named: $0, for: url, allowsReplacement: true)
    }
    return .init(
      recovery: .init(backupURL: backup, reason: marker.reason),
      latestArchive: latestArchive ?? backup)
  }

  private static func backupPrefix(for url: URL, isReplacement: Bool = false) -> String {
    url.lastPathComponent + (isReplacement ? ".interrupted-replacement-" : ".incompatible-")
  }

  private static func archiveURL(
    named name: String, for url: URL, allowsReplacement: Bool = false
  ) throws -> URL {
    let matchesPrefix =
      name.hasPrefix(backupPrefix(for: url))
      || (allowsReplacement && name.hasPrefix(backupPrefix(for: url, isReplacement: true)))
    guard matchesPrefix,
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
    let backup = uniqueBackupURL(for: url, isReplacement: previousRecovery != nil, fm: fm)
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

  static func completedArchives(at url: URL) throws -> [LorvexStore.QuarantineArchive] {
    let unfinished = try pending(at: url)
    let directory = url.deletingLastPathComponent()
    let prefix = backupPrefix(for: url)
    let formatter = timestampFormatter()
    return try FileManager.default.contentsOfDirectory(
      at: directory, includingPropertiesForKeys: [.isRegularFileKey, .isSymbolicLinkKey]
    ).compactMap { file in
      let name = file.lastPathComponent
      guard name.hasPrefix(prefix), name.hasSuffix(".bak"),
        name != unfinished?.recovery.backupURL.lastPathComponent,
        name != unfinished?.latestArchive.lastPathComponent
      else { return nil }
      guard let stamp = archiveStamp(in: name, prefix: prefix),
        let date = formatter.date(from: stamp)
      else { return nil }
      let values = try file.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
      guard values.isRegularFile == true, values.isSymbolicLink != true else { return nil }
      return .init(url: file, date: date)
    }.sorted {
      $0.date == $1.date
        ? $0.url.lastPathComponent > $1.url.lastPathComponent : $0.date > $1.date
    }
  }

  static func archiveMembers(at url: URL) throws -> [URL] {
    let prefixes = [backupPrefix(for: url), backupPrefix(for: url, isReplacement: true)]
    return try FileManager.default.contentsOfDirectory(
      at: url.deletingLastPathComponent(), includingPropertiesForKeys: nil
    ).filter { file in
      var name = file.lastPathComponent
      if name.hasSuffix("-wal") || name.hasSuffix("-shm") { name.removeLast(4) }
      return prefixes.contains { archiveStamp(in: name, prefix: $0) != nil }
    }
  }

  private static func archiveStamp(in name: String, prefix: String) -> String? {
    guard name.hasPrefix(prefix), name.hasSuffix(".bak") else { return nil }
    let fields = name.dropFirst(prefix.count).dropLast(4).split(separator: "-", omittingEmptySubsequences: false)
    guard (3...4).contains(fields.count), fields[0].count == 8, fields[1].count == 6,
      fields[2].count == 3, fields.allSatisfy({ !$0.isEmpty && $0.utf8.allSatisfy { (48...57).contains($0) } })
    else { return nil }
    return fields.prefix(3).joined(separator: "-")
  }

  private static func timestampFormatter() -> DateFormatter {
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.timeZone = TimeZone(identifier: "UTC")
    formatter.dateFormat = "yyyyMMdd-HHmmss-SSS"
    return formatter
  }

  private static func uniqueBackupURL(for url: URL, isReplacement: Bool, fm: FileManager) -> URL {
    let stamp = timestampFormatter().string(from: Date())
    let directory = url.deletingLastPathComponent()
    let prefix = backupPrefix(for: url, isReplacement: isReplacement)
    func isFree(_ candidate: URL) -> Bool {
      !["", "-wal", "-shm"].contains { fm.fileExists(atPath: candidate.path + $0) }
    }
    let base = directory.appendingPathComponent("\(prefix)\(stamp).bak")
    if isFree(base) { return base }
    var counter = 2
    while true {
      let candidate = directory.appendingPathComponent("\(prefix)\(stamp)-\(counter).bak")
      if isFree(candidate) { return candidate }
      counter += 1
    }
  }
}

extension LorvexStore {
  public struct QuarantineArchive: Sendable {
    public let url: URL
    public let date: Date
  }

  /// Archives beside this database, excluding moves still tracked by the
  /// pending marker. Older releases could leave a main file without a WAL.
  /// Managed callers hold a shared cutover lock while listing the files.
  public static func quarantineArchives(at url: URL) throws -> [QuarantineArchive] {
    try DatabaseQuarantine.completedArchives(at: url)
  }

  /// All archive members owned by this database, including interrupted files.
  /// The reset caller inventories these under its exclusive cutover lock.
  public static func quarantineArchiveMembers(at url: URL) throws -> [URL] {
    try DatabaseQuarantine.archiveMembers(at: url)
  }
}
