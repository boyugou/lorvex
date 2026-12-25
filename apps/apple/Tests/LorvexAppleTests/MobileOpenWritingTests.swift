import Foundation
import LorvexCore
import Testing

@testable import LorvexMobile

/// Titles and notes being written on a task's page have no Save button. What is saved when the
/// person leaves the app or finishes the task from there.
@Suite("Words being written on a task's page")
@MainActor
struct MobileOpenWritingTests {
  /// The page's field for a task's notes, as its view keeps it.
  @MainActor
  private final class NotesField {
    var draft = MobileInlineText("")
    var saving: Task<Bool, Never>?

    func open(in store: MobileStore, for task: LorvexTask) {
      draft = MobileInlineText(task.notes)
      store.openWriting.open(UUID(), of: task.id, hasEdit: { self.draft.hasEdit }) {
        if let notes = self.draft.pause(allowsEmpty: true) {
          self.saving = Task { await store.saveTaskWriting(task) { $0.notes = notes } }
        }
        let saved = await self.saving?.value ?? true
        if !saved { self.draft.saveFailed() }
        return saved
      }
    }
  }

  @Test("Leaving the app saves them, and the person goes on writing")
  func leavingTheApp() async throws {
    let core = try await makeSeededInMemoryCore()
    let store = MobileStore(core: core)
    await store.refresh()
    let task = try await core.createTask(title: "Pack the demo", notes: "")
    let field = NotesField()
    field.open(in: store, for: task)
    #expect(!store.openWriting.hasEdits)

    field.draft.text = "Bring the adapter"
    #expect(store.hasUnsavedDrafts)
    await store.flushAutosaveDraftsBeforeSuspension()
    #expect(try await core.loadTask(id: task.id).notes == "Bring the adapter")

    field.draft.follow("Bring the adapter")
    #expect(!store.openWriting.hasEdits)
    field.draft.text += " and the cable"
    await store.flushAutosaveDraftsBeforeSuspension()
    #expect(try await core.loadTask(id: task.id).notes == "Bring the adapter and the cable")
  }

  @Test("Completing a repeating task hands them to its next occurrence")
  func nextOccurrence() async throws {
    let core = try await makeSeededInMemoryCore()
    let store = MobileStore(core: core)
    await store.refresh()
    let today = try #require(LorvexDateFormatters.ymdUTC.date(from: store.logicalTodayString))
    let created = try await core.createTask(.init(title: "Water the plants", dueDate: today))
    let task = try await core.setTaskRecurrence(taskID: created.id, rule: TaskRecurrenceRule(freq: .daily))
    let field = NotesField()
    field.open(in: store, for: task)
    field.draft.text = "The fern needs less"

    #expect(await store.completeTask(task.id))

    let next = try #require(
      try await core.loadSearchIndexTasks().first { $0.title == "Water the plants" && $0.id != task.id })
    #expect(try await core.loadTask(id: next.id).notes == "The fern needs less")
  }

  @Test("A failed note write leaves the task open and a retry saves the draft before finishing")
  func failedSave() async throws {
    let preview = try makeInMemoryCore()
    let task = try await preview.createTask(title: "Pack supplies", notes: "Adapter")
    let core = StubCoreService(preview: preview)
    let store = MobileStore(core: core)
    await store.refresh()
    let field = NotesField()
    field.open(in: store, for: task)
    field.draft.text = "Adapter and cable"
    core.updateTaskGate = { throw LorvexCoreError.validation(field: "notes", message: "Write failed") }
    let finished = await store.completeTask(task.id)
    #expect(!finished)
    let unchanged = try await preview.loadTask(id: task.id)
    #expect(!unchanged.status.isResolved)
    #expect(unchanged.notes == "Adapter")
    #expect(field.draft.text == "Adapter and cable")
    #expect(await !store.cancelTask(task.id))
    #expect(await !store.completeTasks([task.id]))
    #expect(core.batchCompleteTaskCallCount == 0)
    #expect(await !store.cancelRecurringTask(id: task.id, scope: .thisOccurrence))
    #expect(store.hasUnsavedDrafts)
    core.updateTaskGate = nil
    #expect(await store.completeTask(task.id))
    let saved = try await preview.loadTask(id: task.id)
    #expect(saved.status.isResolved && saved.notes == "Adapter and cable")
  }

  @Test(
    "Reopening from history waits for the open notes and leaves the row in place on failure", arguments: [false, true])
  func reopenWithEdits(batch: Bool) async throws {
    let preview = try makeInMemoryCore()
    let created = try await preview.createTask(title: "Pack supplies", notes: "Adapter")
    _ = try await preview.completeTask(id: created.id)
    let task = try await preview.loadTask(id: created.id)
    let core = StubCoreService(preview: preview)
    let store = MobileStore(core: core)
    await store.refresh()
    let field = NotesField()
    field.open(in: store, for: task)
    field.draft.text = "Adapter and cable"
    core.updateTaskGate = { throw LorvexCoreError.validation(field: "notes", message: "Write failed") }
    func reopen() async -> Bool {
      if batch { return await store.reopenTasks([task.id]) }
      return await store.reopenTask(task.id)
    }
    #expect(await !reopen())
    let unchanged = try await preview.loadTask(id: task.id)
    #expect(unchanged.status == .completed)
    #expect(unchanged.notes == "Adapter")
    #expect(field.draft.text == "Adapter and cable")
    #expect(store.hasUnsavedDrafts)
    core.updateTaskGate = nil
    #expect(await reopen())
    let saved = try await preview.loadTask(id: task.id)
    #expect(saved.status == .open && saved.notes == "Adapter and cable")
  }

  @Test("A title emptied for a moment stays empty on the page and is not saved")
  func emptiedTitle() {
    var draft = MobileInlineText("Pack the demo")
    draft.text = ""
    #expect(draft.pause(allowsEmpty: false) == nil)
    #expect(draft.text.isEmpty)
    #expect(draft.finish(allowsEmpty: false) == nil)
    #expect(draft.text == "Pack the demo")
  }
}
