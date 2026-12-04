import Foundation

/// Owns a private temporary ZIP until the file exporter finishes with it.
public final class LorvexDatabaseRecoveryExport: Sendable {
  public let url: URL
  private let directory: URL

  private init(url: URL, directory: URL) {
    self.url = url
    self.directory = directory
  }

  deinit {
    discard()
  }

  /// The file picker has copied the file or cancelled. Release the temporary
  /// ZIP even if a dismissed SwiftUI presentation still retains its content.
  public func discard() {
    try? FileManager.default.removeItem(at: directory)
  }

  static func rootDirectory(forDatabase url: URL) -> URL {
    url.appendingPathExtension("recovery-exports")
  }

  /// Allocate the workspace while holding the shared cutover lock. If a
  /// concurrent reset removes it, preparation cannot recreate it.
  static func makeWorkspace(forDatabase url: URL) throws -> URL {
    let fm = FileManager.default
    var root = rootDirectory(forDatabase: url)
    try fm.createDirectory(at: root, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    var values = URLResourceValues()
    values.isExcludedFromBackup = true
    try root.setResourceValues(values)
    removeAbandonedWorkspaces(in: root)
    let directory = root.appendingPathComponent(UUID().uuidString, isDirectory: true)
    try fm.createDirectory(
      at: directory, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
    return directory
  }

  private static func removeAbandonedWorkspaces(in root: URL) {
    let fm = FileManager.default
    let cutoff = Date().addingTimeInterval(-86_400)
    let keys: Set<URLResourceKey> = [.isDirectoryKey, .isSymbolicLinkKey, .contentModificationDateKey]
    let directories = (try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: Array(keys))) ?? []
    for directory in directories {
      guard UUID(uuidString: directory.lastPathComponent) != nil,
        let values = try? directory.resourceValues(forKeys: keys),
        values.isDirectory == true, values.isSymbolicLink != true,
        let modifiedAt = values.contentModificationDate, modifiedAt < cutoff
      else { continue }
      try? fm.removeItem(at: directory)
    }
  }

  static func prepare(archive: URL, workspace directory: URL) throws -> LorvexDatabaseRecoveryExport {
    let fm = FileManager.default
    let contents = directory.appendingPathComponent("Lorvex Database", isDirectory: true)
    let fileName = archive.deletingPathExtension().lastPathComponent
    let stamp = fileName.components(separatedBy: ".incompatible-").last ?? fileName
    let output = directory.appendingPathComponent("lorvex-database-recovery-\(stamp).zip")
    do {
      try Task.checkCancellation()
      try fm.createDirectory(at: contents, withIntermediateDirectories: false)
      for suffix in ["", "-wal", "-shm"] {
        try Task.checkCancellation()
        let source = URL(fileURLWithPath: archive.path + suffix)
        do {
          let values = try source.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
          guard values.isRegularFile == true, values.isSymbolicLink != true else {
            throw CocoaError(.fileReadCorruptFile)
          }
        } catch let error as CocoaError
          where !suffix.isEmpty
          && (error.code == .fileNoSuchFile || error.code == .fileReadNoSuchFile)
        {
          continue
        }
        try fm.copyItem(at: source, to: contents.appendingPathComponent("lorvex.sqlite" + suffix))
      }
      try zipDirectory(contents, to: output)
      try Task.checkCancellation()
      try fm.removeItem(at: contents)
      return .init(url: output, directory: directory)
    } catch {
      try? fm.removeItem(at: directory)
      throw error
    }
  }

  private static func zipDirectory(_ directory: URL, to output: URL) throws {
    // The system produces a file-backed ZIP snapshot for a directory and
    // unlinks it when the accessor returns. Move it into export-owned storage.
    var coordinationError: NSError?
    var moveResult: Result<Void, any Error>?
    NSFileCoordinator().coordinate(
      readingItemAt: directory, options: .forUploading, error: &coordinationError
    ) { snapshot in
      moveResult = Result { try FileManager.default.moveItem(at: snapshot, to: output) }
    }
    if let coordinationError { throw coordinationError }
    guard let moveResult else { throw CocoaError(.fileWriteUnknown) }
    try moveResult.get()
  }
}
