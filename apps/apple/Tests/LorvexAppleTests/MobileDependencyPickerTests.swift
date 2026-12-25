import LorvexCore
import Testing

@testable import LorvexMobile

/// The tasks the iPhone offers for a task to wait on, and what a person reads
/// when a circle slips through all the same.
@MainActor
@Suite("Mobile dependency picker")
struct MobileDependencyPickerTests {
  private func chain() async throws -> (MobileStore, [LorvexTask]) {
    let core = try await makeSeededInMemoryCore()
    let store = MobileStore(core: core, todayString: { "2026-05-23" })
    let first = try await core.createTask(title: "Chain first", notes: "")
    let second = try await core.createTask(title: "Chain second", notes: "")
    let third = try await core.createTask(title: "Chain third", notes: "")
    _ = try await core.updateTask(TaskUpdateDraft(id: second.id, dependsOn: [first.id]))
    _ = try await core.updateTask(TaskUpdateDraft(id: third.id, dependsOn: [second.id]))
    await store.refresh()
    return (store, [first, second, third])
  }

  @Test("the picker leaves out the task itself and every task that waits on it")
  func leavesOutTasksThatWait() async throws {
    let (store, chain) = try await chain()
    func offered(for task: LorvexTask, matching query: String = "Chain") async -> Set<String> {
      Set(await store.dependencyCandidates(for: task.id, matching: query, excluding: []).map(\.title))
    }

    #expect(await offered(for: chain[0]).isEmpty)
    #expect(await offered(for: chain[1]) == ["Chain first"])
    #expect(await offered(for: chain[2]) == ["Chain first", "Chain second"])
    #expect(await offered(for: chain[0], matching: "").isDisjoint(with: chain.map(\.title)))

    // A finished task in the middle still holds the circle together.
    _ = try await store.core.completeTask(id: chain[1].id)
    #expect(await offered(for: chain[0]).isEmpty)
  }

  @Test("Removing the last link frees Start without changing the prerequisite or the other links")
  func removeLink() async throws {
    let (store, chain) = try await chain()
    let prerequisite = try await store.core.loadTask(id: chain[0].id)
    let task = try await store.core.loadTask(id: chain[1].id)
    var draft = MobileTaskEditDraft(task: task)
    draft.dependencyIDs = []
    #expect(draft.hasUnsavedChanges(pendingTag: ""))
    #expect(await store.saveTaskEditDraft(draft))
    let edited = try await store.core.loadTask(id: task.id)
    #expect(edited.dependsOn.isEmpty)
    #expect(try await store.core.loadTask(id: prerequisite.id) == prerequisite)
    #expect(try await store.core.loadTask(id: chain[2].id).dependsOn == [task.id])
    #expect(await store.startTask(task.id))
  }

  @Test("a circle that is saved anyway says what to change and keeps the task as it was")
  func savedCircleIsExplained() async throws {
    let (store, chain) = try await chain()
    var draft = MobileTaskEditDraft(task: try await store.core.loadTask(id: chain[0].id))
    draft.dependencyIDs = [chain[2].id]

    #expect(await store.saveTaskEditDraft(draft) == false)
    #expect(store.errorMessage == UserFacingError.Reason.circularDependency.localizedMessage)
    #expect(try await store.core.loadTask(id: chain[0].id).dependsOn.isEmpty)
  }
}
