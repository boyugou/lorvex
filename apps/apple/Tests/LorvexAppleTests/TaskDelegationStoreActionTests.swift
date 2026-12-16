import Foundation
import LorvexCore
import Testing

@testable import LorvexApple
@testable import LorvexMobile

/// Pins the person's half of handing a task to the assistant on both stores:
/// Hand to Assistant, Take Back and Mark as Read write through the core and every copy of
/// the task the store holds takes the result, while a refused write shows its
/// error and leaves every copy as it was.
@Suite("Task hand-off store actions")
@MainActor
struct TaskDelegationStoreActionTests {
  private static let refusal = LorvexCoreError.validation(
    field: "id", message: "Only a task that is still open can be handed to the assistant.")

  // MARK: Mac

  /// A seeded Mac store with Today and the Tasks workspace loaded and an open
  /// task present in both selected in the inspector.
  private func macStore() async throws -> (StubCoreService, AppStore, LorvexTask.ID) {
    let core = StubCoreService(preview: try await makeSeededInMemoryCore())
    let store = AppStore(core: core)
    await store.refresh()
    await store.loadTaskWorkspace()
    let workspaceIDs = Set(store.taskWorkspaceOpenTasks.map(\.id))
    let task = try #require(
      store.today.tasks.first { $0.status == .open && workspaceIDs.contains($0.id) })
    store.selectTaskFromList(task.id)
    return (core, store, task.id)
  }

  /// The task's hand-off state in each copy the Mac store holds: Today's row,
  /// the Tasks workspace row, and the inspector's task.
  private func macCopies(_ store: AppStore, _ id: LorvexTask.ID) -> [LorvexTaskDelegation.State?] {
    [
      store.today.tasks.first { $0.id == id }?.delegation?.state,
      store.taskWorkspaceOpenTasks.first { $0.id == id }?.delegation?.state,
      store.selectedTask?.delegation?.state,
    ]
  }

  @Test("Mac: Hand to Assistant, then Take Back, reach every loaded copy of the task")
  func macHandsOverAndTakesBack() async throws {
    let (core, store, id) = try await macStore()
    #expect(macCopies(store, id) == [nil, nil, nil])

    await store.performDelegationAction(.handToAssistant, reviewing: try await core.loadTask(id: id))
    #expect(store.errorMessage == nil)
    #expect(macCopies(store, id) == [.assistant, .assistant, .assistant])
    #expect(try await core.loadTask(id: id).delegation?.state == .assistant)
    #expect(store.selectedTaskID == id)

    await store.performDelegationAction(.takeBack, reviewing: try await core.loadTask(id: id))
    #expect(store.errorMessage == nil)
    #expect(macCopies(store, id) == [nil, nil, nil])
    #expect(try await core.loadTask(id: id).delegation == nil)
  }

  @Test("Mac: marking a reply as read leaves the task open and preserves the reply")
  func macAcknowledgesAReturnedTask() async throws {
    let (core, store, id) = try await macStore()
    _ = try await core.delegateTask(id: id, request: nil)
    _ = try await core.returnDelegatedTask(id: id, result: "Drafted the reply.")
    await store.refresh()
    #expect(store.today.tasks.first { $0.id == id }?.delegation?.state == .returned)

    let reply = try #require(store.selectedTask)
    await store.performDelegationAction(.markRead, reviewing: reply)
    #expect(store.selectedTask?.status == .open)
    #expect(macCopies(store, id) == [nil, nil, nil])
    #expect(store.today.tasks.first { $0.id == id }?.delegation == nil)
    // The reply stays in the task's notes from the assistant.
    #expect(try await core.loadTask(id: id).aiNotes == "Drafted the reply.")
  }

  @Test("Mac: a refused hand-over shows the error and leaves the task as it was")
  func macRefusedHandOverChangesNothing() async throws {
    let (core, store, id) = try await macStore()
    core.taskDelegationError = Self.refusal

    await store.performDelegationAction(.handToAssistant, reviewing: try await core.loadTask(id: id))
    #expect(store.errorMessage != nil)
    #expect(macCopies(store, id) == [nil, nil, nil])
    #expect(try await core.loadTask(id: id).delegation == nil)
  }

  @Test("Mac: a refused take-back shows the error and keeps the task with the assistant")
  func macRefusedTakeBackChangesNothing() async throws {
    let (core, store, id) = try await macStore()
    await store.performDelegationAction(.handToAssistant, reviewing: try await core.loadTask(id: id))
    core.taskDelegationError = Self.refusal

    await store.performDelegationAction(.takeBack, reviewing: try await core.loadTask(id: id))
    #expect(store.errorMessage != nil)
    #expect(macCopies(store, id) == [.assistant, .assistant, .assistant])
    #expect(try await core.loadTask(id: id).delegation?.state == .assistant)
  }

  @Test("Mac: instructions travel separately from the task and its notes")
  func macHandoffInstructions() async throws {
    let (core, store, id) = try await macStore()
    let reviewed = try await core.loadTask(id: id)
    var commits = 0
    let saved = await store.handOffReviewedTask(reviewed, request: "  Compare prices  ") { commits += 1 }
    #expect(saved)
    #expect(commits == 1)
    #expect(store.selectedTask?.visibleHandoffRequest == "Compare prices")
    #expect(try await core.loadTask(id: id).notes == reviewed.notes)
    let stale = await store.handOffReviewedTask(reviewed, request: "Book it") { commits += 1 }
    #expect(!stale)
    #expect(commits == 1)
    #expect(try await core.loadTask(id: id).delegation?.request == "Compare prices")
  }

  @Test("Mobile: a failed request stays editable and a follow-up keeps the reply")
  func mobileHandoffInstructions() async throws {
    let (core, store, id) = try await mobileStore()
    _ = try await core.delegateTask(id: id, request: "Find a slot")
    let reviewed = try await core.returnDelegatedTask(id: id, result: "Morning is free")
    core.taskDelegationError = Self.refusal
    var commits = 0
    let failed = await store.handOffReviewedTask(reviewed, request: "Book it") { commits += 1 }
    #expect(!failed)
    #expect(commits == 0)
    core.taskDelegationError = nil
    let saved = await store.handOffReviewedTask(reviewed, request: "Book it") { commits += 1 }
    #expect(saved)
    #expect(commits == 1)
    #expect(store.resolveTask(id)?.visibleHandoffRequest == "Book it")
    #expect(store.resolveTask(id)?.aiNotes == "Morning is free")
  }

  // MARK: iPhone and iPad

  /// A seeded mobile store with Today loaded, and an open task on it.
  private func mobileStore() async throws -> (StubCoreService, MobileStore, LorvexTask.ID) {
    let core = StubCoreService(preview: try await makeSeededInMemoryCore())
    let store = MobileStore(core: core, todayString: { "2026-05-23" })
    await store.refresh()
    let task = try #require(store.snapshot.today.tasks.first { $0.status == .open })
    return (core, store, task.id)
  }

  /// The task's hand-off state in each copy the mobile store holds: Today's
  /// row, the task cache a detail page and the list pages read, and the task
  /// a route resolves.
  private func mobileCopies(_ store: MobileStore, _ id: LorvexTask.ID) -> [LorvexTaskDelegation.State?] {
    [
      store.snapshot.today.tasks.first { $0.id == id }?.delegation?.state,
      store.taskCache[id]?.delegation?.state,
      store.resolveTask(id)?.delegation?.state,
    ]
  }

  @Test("iPhone: the row actions hand the task over and take it back, in every copy")
  func mobileHandsOverAndTakesBack() async throws {
    let (core, store, id) = try await mobileStore()
    let actions = store.rowActions(for: id)

    await actions.delegate(.handToAssistant, try #require(store.resolveTask(id)))
    #expect(store.errorMessage == nil)
    #expect(mobileCopies(store, id) == [.assistant, .assistant, .assistant])
    #expect(try await core.loadTask(id: id).delegation?.state == .assistant)

    await actions.delegate(.takeBack, try #require(store.resolveTask(id)))
    #expect(store.errorMessage == nil)
    #expect(mobileCopies(store, id) == [nil, nil, nil])
    #expect(try await core.loadTask(id: id).delegation == nil)
  }

  @Test("iPhone: a menu cannot clear a newer assignment when acknowledging a reply")
  func mobileOldReplyAndNewRequest() async throws {
    let (core, store, id) = try await mobileStore()
    _ = try await core.delegateTask(id: id, request: "Find times")
    let reply = try await core.returnDelegatedTask(id: id, result: "Friday works")
    _ = try await core.delegateTask(id: id, request: "Book Friday")
    let actions = store.rowActions(for: id)
    await actions.delegate(.markRead, reply)
    #expect(store.errorMessage != nil)
    let saved = try await core.loadTask(id: id)
    #expect(saved.delegation?.state == .assistant)
    #expect(saved.delegation?.request == "Book Friday")
    #expect(saved.aiNotes == "Friday works")
  }

  @Test("iPhone: a refused hand-over shows the error and leaves the task as it was")
  func mobileRefusedHandOverChangesNothing() async throws {
    let (core, store, id) = try await mobileStore()
    core.taskDelegationError = Self.refusal

    let handed = await store.performDelegationAction(.handToAssistant, reviewing: try await core.loadTask(id: id))
    #expect(!handed)
    #expect(store.errorMessage != nil)
    #expect(store.snapshot.today.tasks.first { $0.id == id }?.delegation == nil)
    #expect(store.resolveTask(id)?.delegation == nil)
    #expect(try await core.loadTask(id: id).delegation == nil)
  }

  @Test("iPhone: a refused take-back shows the error and keeps the task with the assistant")
  func mobileRefusedTakeBackChangesNothing() async throws {
    let (core, store, id) = try await mobileStore()
    let task = try #require(store.resolveTask(id))
    #expect(await store.performDelegationAction(.handToAssistant, reviewing: task))
    core.taskDelegationError = Self.refusal

    let tookBack = await store.performDelegationAction(.takeBack, reviewing: try await core.loadTask(id: id))
    #expect(!tookBack)
    #expect(store.errorMessage != nil)
    #expect(mobileCopies(store, id) == [.assistant, .assistant, .assistant])
    #expect(try await core.loadTask(id: id).delegation?.state == .assistant)
  }
}
