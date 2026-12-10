import LorvexCore
import SwiftUI
import Testing

@testable import LorvexApple

/// The task inspector's field bindings are each made for one task, and the
/// draft they edit holds one task at a time. A binding reads and writes the
/// draft while the draft holds its task. Otherwise it reads the task's stored
/// value and writes nothing, so the inspector never shows or changes another
/// task's fields.
@MainActor
struct TaskDetailDraftBindingTests {
  private struct Fixture {
    let store: AppStore
    let view: TaskDetailView
    let first: LorvexTask
    let second: LorvexTask
    let defaults: UserDefaults
    let suiteName: String

    /// Two tasks that differ in every field the inspector edits as text or by
    /// choice, with the draft holding the second.
    @MainActor
    init() async throws {
      suiteName = "TaskDetailDraftBindingTests.\(UUID().uuidString)"
      defaults = try #require(UserDefaults(suiteName: suiteName))
      let core = try makeInMemoryCore()
      store = AppStore(core: core, defaults: defaults)
      first = try await core.createTask(
        TaskCreateDraft(title: "First task", notes: "First notes", priority: .p1, tags: ["alpha", "beta"]))
      second = try await core.createTask(
        TaskCreateDraft(title: "Second task", notes: "Second notes", priority: .p3, tags: ["gamma"]))
      await store.refresh()
      store.selectTaskFromList(second.id)
      view = TaskDetailView(store: store)
    }

    func close() {
      defaults.removePersistentDomain(forName: suiteName)
    }
  }

  @Test("A binding for the task the draft holds reads and writes the draft")
  func bindingForTheDraftsTask() async throws {
    let fixture = try await Fixture()
    defer { fixture.close() }
    let store = fixture.store
    let view = fixture.view
    #expect(store.taskDetailDraftTaskID == fixture.second.id)

    let title = view.taskTitleBinding(for: fixture.second)
    let notes = view.taskNotesBinding(for: fixture.second)
    let priority = view.taskPriorityBinding(for: fixture.second)
    let tags = view.taskTagsBinding(for: fixture.second)
    #expect(title.wrappedValue == "Second task")
    #expect(notes.wrappedValue == "Second notes")
    #expect(priority.wrappedValue == .p3)
    #expect(tags.wrappedValue == "gamma")

    title.wrappedValue = "Second task, edited"
    notes.wrappedValue = "Second notes, edited"
    priority.wrappedValue = .p2
    tags.wrappedValue = "gamma, delta"
    #expect(store.taskDetailTitle == "Second task, edited")
    #expect(store.taskDetailNotes == "Second notes, edited")
    #expect(store.taskDetailPriority == .p2)
    #expect(store.taskDetailTagsText == "gamma, delta")
    #expect(title.wrappedValue == "Second task, edited")
  }

  @Test("A binding for another task reads that task's stored value and writes nothing")
  func bindingForAnotherTask() async throws {
    let fixture = try await Fixture()
    defer { fixture.close() }
    let store = fixture.store
    let view = fixture.view
    #expect(store.taskDetailDraftTaskID == fixture.second.id)

    let title = view.taskTitleBinding(for: fixture.first)
    let notes = view.taskNotesBinding(for: fixture.first)
    let priority = view.taskPriorityBinding(for: fixture.first)
    let tags = view.taskTagsBinding(for: fixture.first)
    #expect(title.wrappedValue == "First task")
    #expect(notes.wrappedValue == "First notes")
    #expect(priority.wrappedValue == .p1)
    #expect(tags.wrappedValue == "alpha, beta")
    #expect(view.displayPriority(for: fixture.first) == .p1)

    title.wrappedValue = "Written to the wrong task"
    notes.wrappedValue = "Written to the wrong task"
    priority.wrappedValue = .p2
    tags.wrappedValue = "wrong"
    #expect(store.taskDetailTitle == "Second task")
    #expect(store.taskDetailNotes == "Second notes")
    #expect(store.taskDetailPriority == .p3)
    #expect(store.taskDetailTagsText == "gamma")
    #expect(!store.taskDetailDraftHasChanges(for: fixture.second.id))
    #expect(title.wrappedValue == "First task")
  }
}
