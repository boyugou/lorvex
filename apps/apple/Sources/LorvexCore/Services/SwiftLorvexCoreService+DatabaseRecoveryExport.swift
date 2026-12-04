import Foundation
import LorvexRuntime
import LorvexStore

public struct LorvexDatabaseRecoveryArchive: Sendable, Identifiable {
  public let id: String
  public let date: Date
}

/// App-only access to quarantined database files. Portable backups and normal
/// exports have their own formats and never use this interface.
public protocol LorvexDatabaseRecoveryExportServicing: Sendable {
  func databaseRecoveryArchives() async throws -> [LorvexDatabaseRecoveryArchive]
  func prepareDatabaseRecoveryExport(id: String) async throws -> LorvexDatabaseRecoveryExport
}

extension SwiftLorvexCoreService: LorvexDatabaseRecoveryExportServicing {
  public func databaseRecoveryArchives() async throws -> [LorvexDatabaseRecoveryArchive] {
    try withRecoveryArchives { _, archives in
      archives.map { LorvexDatabaseRecoveryArchive(id: $0.url.lastPathComponent, date: $0.date) }
    }
  }

  public func prepareDatabaseRecoveryExport(id: String) async throws -> LorvexDatabaseRecoveryExport {
    let (archive, workspace) = try withRecoveryArchives { url, archives in
      try Task.checkCancellation()
      guard let selected = archives.first(where: { $0.url.lastPathComponent == id })
      else { throw CocoaError(.fileNoSuchFile) }
      return (selected.url, try LorvexDatabaseRecoveryExport.makeWorkspace(forDatabase: url))
    }
    // Keep the caller's storage context. Release the workspace cutover lock
    // before packaging a file set that stays at its unique archive path.
    return try LorvexDatabaseRecoveryExport.prepare(archive: archive, workspace: workspace)
  }

  private func withRecoveryArchives<T>(
    _ body: (URL, [LorvexStore.QuarantineArchive]) throws -> T
  ) throws -> T {
    let resolution = try resolveDatabaseForOpen()
    let url = URL(fileURLWithPath: resolution.path)
    func list() throws -> T {
      try body(url, LorvexStore.quarantineArchives(at: url))
    }
    guard let managedPath = resolution.managedGenerationDatabasePath else { return try list() }
    DatabaseSuspension.operationWillBegin()
    defer { DatabaseSuspension.operationDidEnd() }
    try DatabaseSuspension.requireActive()
    return try ManagedStorageGeneration.withSharedCutoverLock(
      forDatabase: managedPath, lockConfiguration: DatabaseSuspension.storageLockConfiguration,
      list)
  }
}
