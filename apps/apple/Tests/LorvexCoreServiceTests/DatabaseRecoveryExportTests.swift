import Foundation
import Testing

@testable import LorvexCore

struct DatabaseRecoveryExportTests {
  @Test
  func exportsOnlyTheSelectedArchiveAndItsSidecars() async throws {
    let fm = FileManager.default
    let folder = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    try fm.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? fm.removeItem(at: folder) }
    let database = folder.appendingPathComponent("lorvex.sqlite")
    let selectedName = "lorvex.sqlite.incompatible-20261004-102000-001.bak"
    let olderName = "lorvex.sqlite.incompatible-20261003-102000-001.bak"
    let selectedFiles = [
      "": Data("set-aside SQLite".utf8),
      "-wal": Data("recent writes".utf8),
      "-shm": Data("set-aside shared memory".utf8),
    ]
    for (suffix, data) in selectedFiles {
      try data.write(to: folder.appendingPathComponent(selectedName + suffix))
    }
    try Data("older archive".utf8).write(to: folder.appendingPathComponent(olderName))
    let current = Data("current workspace".utf8)
    try current.write(to: database)
    try Data("partial replacement".utf8).write(
      to: folder.appendingPathComponent("lorvex.sqlite.interrupted-replacement-20261005-102000-001.bak"))
    try fm.createSymbolicLink(
      at: folder.appendingPathComponent("lorvex.sqlite.incompatible-20261006-102000-001.bak"),
      withDestinationURL: database)

    let service = SwiftLorvexCoreService(databasePath: database.path)
    let archives = try await service.databaseRecoveryArchives()
    #expect(archives.map(\.id) == [selectedName, olderName])
    await #expect(throws: CocoaError.self) {
      _ = try await service.prepareDatabaseRecoveryExport(id: "../lorvex.sqlite")
    }

    var export: LorvexDatabaseRecoveryExport? =
      try await service.prepareDatabaseRecoveryExport(id: selectedName)
    let zip = try #require(export?.url)
    #expect(zip.lastPathComponent == "lorvex-database-recovery-20261004-102000-001.zip")
    let members = try unzip(zip, into: folder.appendingPathComponent("extracted", isDirectory: true))
    #expect(
      members
        == Dictionary(
          uniqueKeysWithValues: selectedFiles.map {
            ("lorvex.sqlite" + $0.key, $0.value)
          }))
    #expect(try Data(contentsOf: database) == current)
    for (suffix, data) in selectedFiles {
      #expect(try Data(contentsOf: folder.appendingPathComponent(selectedName + suffix)) == data)
    }
    export = nil
    #expect(!fm.fileExists(atPath: zip.deletingLastPathComponent().path))

    let older = try await service.prepareDatabaseRecoveryExport(id: olderName)
    let olderMembers = try unzip(
      older.url, into: folder.appendingPathComponent("extracted-older", isDirectory: true))
    #expect(olderMembers == ["lorvex.sqlite": Data("older archive".utf8)])

    let unrelated = folder.appendingPathComponent("another.sqlite.incompatible-20261004-102000-001.bak")
    try Data("unrelated".utf8).write(to: unrelated)
    _ = try SwiftLorvexCoreService.resetManagedStorage(at: database)
    #expect(!fm.fileExists(atPath: older.url.path))
    #expect(try await service.databaseRecoveryArchives().isEmpty)
    #expect(fm.fileExists(atPath: unrelated.path))
  }

  private func unzip(_ zip: URL, into target: URL) throws -> [String: Data] {
    let fm = FileManager.default
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/unzip")
    process.arguments = ["-q", zip.path, "-d", target.path]
    try process.run()
    process.waitUntilExit()
    try #require(process.terminationStatus == 0)
    let walker = try #require(
      fm.enumerator(
        at: target, includingPropertiesForKeys: [.isRegularFileKey], options: [.skipsHiddenFiles]))
    var files: [String: Data] = [:]
    for case let url as URL in walker {
      guard try url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true else { continue }
      files[url.lastPathComponent] = try Data(contentsOf: url)
    }
    return files
  }
}
