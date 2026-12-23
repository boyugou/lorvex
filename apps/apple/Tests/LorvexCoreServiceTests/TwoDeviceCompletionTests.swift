import Foundation
import GRDB
import Testing

@testable import LorvexCore

/// The same occurrence of a repeating task is completed on two devices before
/// they sync.
@Suite("Completing one occurrence on two devices")
struct TwoDeviceCompletionTests {
  private func send(_ from: SwiftLorvexCoreService, _ to: SwiftLorvexCoreService) throws {
    _ = try to.applyInbound(try from.pendingOutbound().map(\.envelope), undecodable: 0)
  }

  private func successor(of id: String, in core: SwiftLorvexCoreService) throws -> String {
    try #require(
      try core.read { try String.fetchOne($0, sql: "SELECT id FROM tasks WHERE spawned_from = ?", arguments: [id]) })
  }

  @Test("What was done to the next occurrence stays")
  func workOnTheNextOccurrenceSurvives() async throws {
    let phone = try SwiftLorvexCoreService.inMemory()
    let mac = try SwiftLorvexCoreService.inMemory()
    let task = try await phone.createTask(
      TaskCreateDraft(title: "Water the plants", dueDate: PlannedDayBridge.storageDate(forLocalInstant: Date())))
    _ = try await phone.setTaskRecurrence(taskID: task.id, rule: .init(freq: .daily))
    try send(phone, mac)

    _ = try await phone.completeTask(id: task.id)
    let second = try successor(of: task.id, in: phone)
    _ = try await phone.updateTask(TaskUpdateDraft(id: second, title: "Water the plants twice"))
    _ = try await phone.completeTask(id: second)
    let third = try successor(of: second, in: phone)

    // The Mac has not heard of any of it and completes the first one later.
    _ = try await mac.completeTask(id: task.id)
    try send(phone, mac)
    try send(mac, phone)
    try send(phone, mac)

    for core in [phone, mac] {
      let next = try await core.loadTask(id: second)
      #expect(next.status == .completed)
      #expect(next.title == "Water the plants twice")
      #expect(try await core.loadTask(id: third).status == .open)
    }
  }
}
