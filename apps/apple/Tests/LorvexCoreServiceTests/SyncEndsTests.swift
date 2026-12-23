import Foundation
import GRDB
import Testing

@testable import LorvexCore

/// Two devices that have heard everything from each other must stop sending.
@Suite("Two devices stop sending once they agree")
struct SyncEndsTests {
  /// Sends what is queued on one device to the other, and says how much it was.
  private func send(_ from: SwiftLorvexCoreService, _ to: SwiftLorvexCoreService) throws -> Int {
    let pending = try from.pendingOutbound()
    _ = try to.applyInbound(pending.map(\.envelope), undecodable: 0)
    try from.markOutboundSynced(outboxIds: pending.map(\.outboxId))
    return pending.count
  }

  /// Reopening a completed occurrence withdraws the next one. When the other
  /// device had edited that next one, each answered the other's copy of the
  /// withdrawn task with a copy of its own.
  @Test("A withdrawn next occurrence is not sent back and forth")
  func withdrawnOccurrenceSettles() async throws {
    let phone = try SwiftLorvexCoreService.inMemory()
    let mac = try SwiftLorvexCoreService.inMemory()
    let task = try await phone.createTask(
      TaskCreateDraft(title: "Water the plants", dueDate: PlannedDayBridge.storageDate(forLocalInstant: Date())))
    _ = try await phone.setTaskRecurrence(taskID: task.id, rule: .init(freq: .daily))
    _ = try await phone.completeTask(id: task.id)
    _ = try send(phone, mac)
    let next = try #require(
      try phone.read {
        try String.fetchOne($0, sql: "SELECT id FROM tasks WHERE spawned_from = ?", arguments: [task.id])
      })

    _ = try await phone.updateTask(TaskUpdateDraft(id: next, title: "Water the plants twice"))
    try await Task.sleep(for: .milliseconds(5))
    _ = try await mac.reopenTask(id: task.id)

    var sent: [Int] = []
    for _ in 0..<8 { sent.append(try send(phone, mac) + send(mac, phone)) }

    #expect(sent.last == 0, "records sent per round: \(sent)")
    for core in [phone, mac] {
      #expect(try await core.loadTask(id: task.id).status == .open)
      #expect(try await core.loadTask(id: next).status == .cancelled)
      #expect(try await core.loadTask(id: next).title == "Water the plants twice")
    }
  }
}
