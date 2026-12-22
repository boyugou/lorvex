import Foundation
import Testing

@testable import LorvexCloudSync

@Suite("The file that caches CloudKit change tags")
struct CloudSyncRecordSystemFieldsStoreTests {
  private let directory = FileManager.default.temporaryDirectory
    .appendingPathComponent("lorvex-system-fields-\(UUID().uuidString)", isDirectory: true)
  private var file: URL { directory.appendingPathComponent("record-system-fields.log") }

  private func open(delay: Duration = .seconds(60)) -> FileCloudSyncRecordSystemFieldsStore {
    FileCloudSyncRecordSystemFieldsStore(directory: directory, coalescingDelay: delay)
  }

  private func save(_ entries: [String: Data], in store: FileCloudSyncRecordSystemFieldsStore) async {
    await store.storeAll(entries, accountIdentifier: "account-A", zoneName: "Lorvex")
    await store.flush()
  }

  private func read(_ name: String, in store: FileCloudSyncRecordSystemFieldsStore) async -> Data? {
    await store.systemFields(accountIdentifier: "account-A", zoneName: "Lorvex", recordName: name)
  }

  private func size() throws -> Int { try Data(contentsOf: file).count }

  @Test("Changes are written together when flushed, and a new store reads them back")
  func coalescesUntilFlushed() async throws {
    defer { try? FileManager.default.removeItem(at: directory) }
    let store = open()

    await store.storeAll(
      ["task|a": Data([1]), "task|b": Data([2])], accountIdentifier: "account-A", zoneName: "Lorvex")
    await store.remove(recordNames: ["task|b"], accountIdentifier: "account-A", zoneName: "Lorvex")
    #expect(!FileManager.default.fileExists(atPath: file.path), "nothing written before the flush")
    #expect(await read("task|a", in: store) == Data([1]))

    await store.flush()
    let reopened = open()
    #expect(await read("task|a", in: reopened) == Data([1]))
    #expect(await read("task|b", in: reopened) == nil)
  }

  @Test("A change is written after the delay without a flush")
  func writesOnItsOwn() async throws {
    defer { try? FileManager.default.removeItem(at: directory) }
    let store = open(delay: .milliseconds(50))

    await store.store(Data([7]), accountIdentifier: "account-A", zoneName: "Lorvex", recordName: "task|c")
    var waited = 0
    while !FileManager.default.fileExists(atPath: file.path), waited < 200 {
      try await Task.sleep(for: .milliseconds(25))
      waited += 1
    }
    #expect(FileManager.default.fileExists(atPath: file.path))
  }

  @Test("Changing one record adds that record and does not rewrite the rest")
  func appendsOneChange() async throws {
    defer { try? FileManager.default.removeItem(at: directory) }
    let store = open()
    let fields = Data(repeating: 5, count: 1_800)
    await save(
      Dictionary(uniqueKeysWithValues: (0..<500).map { ("task|\($0)", fields) }), in: store)
    let before = try Data(contentsOf: file)

    await save(["task|7": Data(repeating: 6, count: 1_800)], in: store)
    await store.remove(accountIdentifier: "account-A", zoneName: "Lorvex", recordName: "task|8")
    await store.flush()

    let after = try Data(contentsOf: file)
    #expect(after.starts(with: before))
    #expect(after.count - before.count < 3_000)
    let reopened = open()
    #expect(await read("task|7", in: reopened) == Data(repeating: 6, count: 1_800))
    #expect(await read("task|8", in: reopened) == nil)
    #expect(await read("task|9", in: reopened) == fields)
  }

  @Test("Storing what is already there writes nothing")
  func unchangedEntryIsNotWritten() async throws {
    defer { try? FileManager.default.removeItem(at: directory) }
    let store = open()
    await save(["task|a": Data([1])], in: store)
    let before = try size()

    await save(["task|a": Data([1])], in: store)

    #expect(try size() == before)
  }

  @Test("The file is rewritten once outdated lines outnumber the entries")
  func compacts() async throws {
    defer { try? FileManager.default.removeItem(at: directory) }
    let store = open()
    for change in 0..<450 {
      await save(["task|a": Data(repeating: UInt8(change % 250), count: 1_000)], in: store)
    }

    #expect(try size() < 201 * 1_500)
    #expect(await read("task|a", in: open()) == Data(repeating: UInt8(449 % 250), count: 1_000))
  }

  @Test("A line cut short by a crash costs only that entry")
  func survivesACutLine() async throws {
    defer { try? FileManager.default.removeItem(at: directory) }
    let store = open()
    await save(["task|a": Data(repeating: 1, count: 300)], in: store)
    await save(["task|b": Data(repeating: 2, count: 300)], in: store)
    try Data(contentsOf: file).dropLast(250).write(to: file)

    let reopened = open()
    #expect(await read("task|a", in: reopened) == Data(repeating: 1, count: 300))
    await save(["task|c": Data([3])], in: reopened)

    let again = open()
    #expect(await read("task|a", in: again) == Data(repeating: 1, count: 300))
    #expect(await read("task|c", in: again) == Data([3]))
  }

  @Test("Forgetting everything survives a restart")
  func removeAll() async throws {
    defer { try? FileManager.default.removeItem(at: directory) }
    let store = open()
    await save(["task|a": Data([1])], in: store)

    await store.removeAll()

    #expect(await read("task|a", in: open()) == nil)
  }

  @Test("The file of an earlier build is read once and replaced")
  func readsTheFormerFile() async throws {
    defer { try? FileManager.default.removeItem(at: directory) }
    let former = directory.appendingPathComponent("record-system-fields.json")
    let key = ["account-A", "Lorvex", "task|a"]
      .map { Data($0.utf8).base64EncodedString() + "|" }.joined()
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    try JSONEncoder().encode([key: Data([9]).base64EncodedString()]).write(to: former)

    let store = open()
    #expect(await read("task|a", in: store) == Data([9]))
    await save(["task|b": Data([2])], in: store)

    #expect(!FileManager.default.fileExists(atPath: former.path))
    let reopened = open()
    #expect(await read("task|a", in: reopened) == Data([9]))
    #expect(await read("task|b", in: reopened) == Data([2]))
  }
}
