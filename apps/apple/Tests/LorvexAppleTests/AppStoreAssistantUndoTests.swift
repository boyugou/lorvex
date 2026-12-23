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

  let again = await store.undoAssistantChanges(ids)
  #expect(again == [ids[0]: .init(restored: true), ids[1]: .init(restored: true, kept: true)])
}

/// An assistant turned around which of two tasks waits on the other. Undone one by one, the first
/// would have them wait on each other, which is refused until the second is undone.
@MainActor
@Test func undoingABatchTriesWhatWasRefusedAgain() async throws {
  let core = try SwiftLorvexCoreService.inMemory()
  let first = try await core.createTask(title: "Send the draft", notes: "")
  let second = try await core.createTask(TaskCreateDraft(title: "Hold the review", dependsOn: [first.id]))
  try await SwiftLorvexCoreService.$currentInitiator.withValue(
    SwiftLorvexCoreService.ChangelogInitiator.assistant
  ) {
    try await SwiftLorvexCoreService.$currentMCPTool.withValue("batch_update_tasks") {
      _ = try await core.batchUpdateTasks([
        TaskUpdateDraft(id: first.id, dependsOn: [second.id]), TaskUpdateDraft(id: second.id, dependsOn: []),
      ])
    }
  }

  let entry = try #require(try await core.loadAssistantActivity(limit: 1).entries.first)
  let ids = entry.items.compactMap(\.changeID)
  let outcomes = await AppStore(core: core).undoAssistantChanges(ids)
  #expect(ids.count == 2)
  #expect(outcomes == [ids[0]: .init(restored: true), ids[1]: .init(restored: true)])
  let tasks = try await [core.loadTask(id: first.id), core.loadTask(id: second.id)]
  #expect(tasks.map(\.dependsOn) == [[], [first.id]])
}

/// A change that can never be undone is reported, and the others go through.
@MainActor
@Test(.timeLimit(.minutes(1))) func undoingABatchEndsWhenAChangeStaysRefused() async throws {
  let core = try SwiftLorvexCoreService.inMemory()
  let task = try await core.createTask(title: "Call Anna", notes: "")
  try await SwiftLorvexCoreService.$currentInitiator.withValue(
    SwiftLorvexCoreService.ChangelogInitiator.assistant
  ) {
    try await SwiftLorvexCoreService.$currentMCPTool.withValue("update_task") {
      _ = try await core.updateTask(TaskUpdateDraft(id: task.id, title: "Call Anna back"))
    }
  }
  let entry = try #require(try await core.loadAssistantActivity(limit: 1).entries.first)
  let change = try #require(entry.items.first?.changeID)

  let outcomes = await AppStore(core: core).undoAssistantChanges([change, "gone"])
  #expect(outcomes == [change: .init(restored: true), "gone": .init(failed: true)])
}

@Test func aBatchSaysWhereEachChangeStandsNow() {
  var undo = AssistantBatchUndo()
  #expect(undo.undoableCount(of: ["a", "b"]) == 2, "every change, until the store was read")
  undo.read(["a": .undoable, "b": .undoable, "c": .undoable, "d": .kept])
  #expect(undo.undoableCount(of: ["a", "b", "c", "d"]) == 3)
  #expect(undo.outcome(of: "a") == nil)
  #expect(undo.outcome(of: "d") == nil, "nobody tried")

  undo.finished(
    ["a": .init(restored: true), "b": .init(kept: true), "c": .init(failed: true), "d": .init(kept: true)],
    leaving: ["a": .undone, "b": .undoable, "c": .undoable, "d": .kept])
  #expect(undo.outcome(of: "a") == .init(restored: true))
  #expect(undo.outcome(of: "b") == .init(kept: true))
  #expect(undo.outcome(of: "c") == .init(failed: true))
  #expect(undo.outcome(of: "d") == .init(kept: true))

  // "a" was edited again, "b" was undone by itself, and "c" in part.
  undo.read(["a": .kept, "b": .undone, "c": .partlyUndone, "d": .kept])
  #expect(undo.outcome(of: "a") == nil)
  #expect(undo.outcome(of: "b") == .init(restored: true))
  #expect(undo.outcome(of: "c") == .init(restored: true, kept: true))
  #expect(undo.outcome(of: "d") == .init(kept: true))
}

/// A field a person left out stays out when the edit is read again, also when it is the last one
/// that can be put back.
@Test func whatIsLeftOutOfAnUndoStaysOut() async throws {
  let core = try SwiftLorvexCoreService.inMemory()
  let task = try await core.createTask(title: "Call Anna", notes: "Ask about Friday")
  try await SwiftLorvexCoreService.$currentInitiator.withValue(
    SwiftLorvexCoreService.ChangelogInitiator.assistant
  ) {
    try await SwiftLorvexCoreService.$currentMCPTool.withValue("update_task") {
      _ = try await core.updateTask(TaskUpdateDraft(id: task.id, title: "Call Anna back", notes: "Ask about Monday"))
    }
  }
  let change = try #require(try await core.recentAssistantTaskEdits(taskID: task.id).first?.id)
  var choice = AssistantEditChoice()
  let edit = try await core.previewAssistantEdit(id: change)
  #expect(choice.selection(of: edit) == ["title", "notes"])
  choice.set("notes", included: false)
  #expect(choice.selection(of: edit) == ["title"])

  _ = try await core.updateTask(TaskUpdateDraft(id: task.id, title: "Write to Anna"))
  let again = try await core.previewAssistantEdit(id: change)
  #expect(again.restorable == ["notes"])
  #expect(choice.selection(of: again).isEmpty)
  #expect(choice.isOffered(for: again), "or nothing could be chosen any more")
}
