import Foundation
import GRDB
import Testing

@testable import LorvexCore

/// Backups that used to fail or to restore something else than they held.
@Suite("Backup and restore gaps")
struct BackupRestoreGapTests {
  private func restore(
    _ payload: LorvexDataExportPayload, into service: SwiftLorvexCoreService
  ) async -> LorvexImportSummary {
    await LorvexDataImporter.apply(
      plan: LorvexDataImporter.plan(for: payload), payload: payload, using: service)
  }

  @Test("A default list that no longer exists does not stop a backup")
  func danglingDefaultList() async throws {
    let service = try SwiftLorvexCoreService.inMemory()
    let list = try await service.createList(name: "Work", description: nil)
    _ = try await service.setPreference(key: "default_list_id", value: list.id)
    func exportedKeys() throws -> [String] {
      try service.read { try SwiftLorvexCoreService.preferencesForDataExport($0).map(\.key) }
    }
    #expect(try exportedKeys().contains("default_list_id"))
    // As a deletion that arrives from another device leaves it.
    try service.write { try $0.execute(sql: "DELETE FROM lists WHERE id = ?", arguments: [list.id]) }
    #expect(try !exportedKeys().contains("default_list_id"))
  }

  @Test("Restoring a cancelled repeating task adds no other task")
  func cancelledRepeatingTask() async throws {
    let source = try SwiftLorvexCoreService.inMemory()
    let task = try await source.createTask(title: "Water plants", notes: "")
    _ = try await source.setTaskRecurrence(taskID: task.id, rule: TaskRecurrenceRule(freq: .daily))
    var exported = ExportTask(from: try await source.loadTask(id: task.id))
    exported.status = "cancelled"

    let target = try SwiftLorvexCoreService.inMemory()
    let summary = await restore(LorvexDataExportPayload(tasks: [exported]), into: target)
    #expect(summary.issues.isEmpty)
    #expect(try await target.loadTask(id: task.id).status == .cancelled)
    let count = try target.read { try Int.fetchOne($0, sql: "SELECT COUNT(*) FROM tasks") }
    #expect(count == 1)
  }

  @Test("The Inbox takes the backup's look until someone has changed it")
  func inboxLook() async throws {
    let source = try SwiftLorvexCoreService.inMemory()
    _ = try await source.updateList(
      id: "inbox", name: "Landing", description: .unset, color: "#FF8800", icon: nil, aiNotes: nil)
    let backup = LorvexDataExportPayload(lists: [ExportList(from: try await source.getList(id: "inbox"))])

    let fresh = try SwiftLorvexCoreService.inMemory()
    _ = await restore(backup, into: fresh)
    let restored = try await fresh.getList(id: "inbox")
    #expect(restored.name == "Landing")
    #expect(restored.color == "#FF8800")

    let used = try SwiftLorvexCoreService.inMemory()
    _ = try await used.updateList(
      id: "inbox", name: "Mine", description: .unset, color: nil, icon: nil, aiNotes: nil)
    _ = await restore(backup, into: used)
    #expect(try await used.getList(id: "inbox").name == "Mine")
  }
}
