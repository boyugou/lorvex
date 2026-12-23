import Foundation
import LorvexCore
import Testing

@testable import LorvexApple

/// "Undo All" of a batch puts back what it still can and says which tasks changed since.
@MainActor
@Test func undoingABatchKeepsWhatChangedSince() async throws {
  let core = try SwiftLorvexCoreService.inMemory()
  let first = try await core.createTask(title: "Call Anna", notes: "")
  let second = try await core.createTask(title: "Buy milk", notes: "")
  try await SwiftLorvexCoreService.$currentInitiator.withValue(
    SwiftLorvexCoreService.ChangelogInitiator.assistant
  ) {
    try await SwiftLorvexCoreService.$currentMCPTool.withValue("batch_update_tasks") {
      _ = try await core.batchUpdateTasks([
        TaskUpdateDraft(id: first.id, title: "Call Anna back"),
        TaskUpdateDraft(id: second.id, title: "Buy oat milk", priority: .p1),
      ])
    }
  }
  _ = try await core.updateTask(TaskUpdateDraft(id: second.id, title: "Buy soy milk"))

  let store = AppStore(core: core)
  let entry = try #require(try await core.loadAssistantActivity(limit: 1).entries.first)
  let ids = entry.items.compactMap(\.changeID)
  let outcomes = await store.undoAssistantChanges(ids)

  #expect(outcomes[ids[0]] == .init(restored: true, kept: false))
  #expect(outcomes[ids[1]] == .init(restored: true, kept: true))
  let anna = try await core.loadTask(id: first.id)
  let milk = try await core.loadTask(id: second.id)
  #expect(anna.title == "Call Anna")
  #expect(milk.title == "Buy soy milk")
  #expect(milk.priority == second.priority)

  let again = await store.undoAssistantChanges([ids[1]])
  #expect(again == [ids[1]: .init(restored: false, kept: true)])
}
