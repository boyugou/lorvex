import AppKit
import LorvexCore
import SwiftUI
import Testing

@testable import LorvexApple

/// The task inspector shows whichever task is selected and keeps one draft for
/// it, so text typed or composed for one task must never reach another: not
/// through the notes editor, and not through a binding made for the task that
/// was selected a moment ago.
@MainActor
struct TaskNotesCompositionTests {
  @MainActor
  private final class Fixture {
    let core: SwiftLorvexCoreService
    let store: AppStore
    let first: LorvexTask
    let second: LorvexTask
    private let host: NSHostingView<TaskDetailView>
    let window: NSWindow
    private let defaults: UserDefaults
    private let suiteName: String

    /// The inspector on the first of two tasks holding `firstNotes` and
    /// `secondNotes`, laid out in an offscreen window.
    init(firstNotes: String, secondNotes: String) async throws {
      _ = NSApplication.shared
      suiteName = "TaskNotesCompositionTests.\(UUID().uuidString)"
      defaults = try #require(UserDefaults(suiteName: suiteName))
      core = try makeInMemoryCore()
      store = AppStore(core: core, defaults: defaults)
      first = try await core.createTask(title: "First task", notes: firstNotes)
      second = try await core.createTask(title: "Second task", notes: secondNotes)
      await store.refresh()
      store.selectTaskFromList(first.id)
      host = NSHostingView(rootView: TaskDetailView(store: store))
      window = NSWindow(
        contentRect: NSRect(x: -20000, y: -20000, width: 520, height: 900),
        styleMask: [.borderless], backing: .buffered, defer: false)
      window.contentView = host
      try await settle()
    }

    func settle() async throws {
      host.layoutSubtreeIfNeeded()
      try await Task.sleep(for: .milliseconds(100))
      host.layoutSubtreeIfNeeded()
    }

    func notesEditor() throws -> NSTextView {
      let placeholder = String(
        localized: "task_detail.notes.empty_placeholder", defaultValue: "Add notes",
        table: "Localizable", bundle: LorvexL10n.bundle)
      @MainActor func find(in view: NSView) -> NSTextView? {
        if let editor = view as? NSTextView, editor.accessibilityPlaceholderValue() == placeholder {
          return editor
        }
        return view.subviews.lazy.compactMap { find(in: $0) }.first
      }
      return try #require(find(in: host))
    }

    func compose(in editor: NSTextView) {
      editor.setMarkedText(
        "zhongwen", selectedRange: NSRange(location: 8, length: 0),
        replacementRange: NSRange(location: editor.string.utf16.count, length: 0))
    }

    func type(_ text: String, in editor: NSTextView) {
      editor.insertText(text, replacementRange: NSRange(location: editor.string.utf16.count, length: 0))
    }

    /// Polls until the stored notes of `task` are `notes`.
    func stored(_ notes: String, in task: LorvexTask) async throws -> Bool {
      let clock = ContinuousClock()
      let deadline = clock.now.advanced(by: .seconds(30))
      while clock.now < deadline {
        if try await core.loadTask(id: task.id).notes == notes { return true }
        try await Task.sleep(for: .milliseconds(20))
      }
      return false
    }

    func close() {
      window.contentView = nil
      defaults.removePersistentDomain(forName: suiteName)
    }
  }

  @MainActor
  private final class LinkSpy: NSObject, NSTextViewDelegate {
    var opened: [URL] = []
    func textView(_ textView: NSTextView, clickedOnLink link: Any, at charIndex: Int) -> Bool {
      if let url = link as? URL { opened.append(url) }
      return true
    }
  }

  @Test("Task notes expose web links to AppKit without changing the editable document")
  func editableLinks() async throws {
    let source = "📚 Read https://example.org/guide"
    let fixture = try await Fixture(firstNotes: source, secondNotes: "file:///tmp/manual")
    defer { fixture.close() }
    let editor = try fixture.notesEditor()
    let index = ("📚 Read " as NSString).length
    func address() -> String? {
      (editor.textStorage?.attribute(.link, at: index, effectiveRange: nil) as? URL)?.absoluteString
    }
    #expect(address() == "https://example.org/guide")
    #expect(editor.string == source)
    #expect(!fixture.store.taskDetailDraftHasChanges(for: fixture.first.id))
    let original = try #require(URL(string: "https://example.org/guide"))
    let spy = LinkSpy()
    func activate(_ url: URL) {
      let delegate = editor.delegate
      editor.delegate = spy
      editor.clicked(onLink: url, at: index)
      editor.delegate = delegate
    }
    activate(original)
    #expect(spy.opened == [original])
    fixture.type("/intro", in: editor)
    activate(original)
    #expect(spy.opened == [original])
    let edited = "https://example.org/guide/intro"
    #expect(try await waitForUIState { address() == edited })
    #expect(editor.selectedRange().location == editor.string.utf16.count)
    editor.undoManager?.undo()
    #expect(editor.string == source)
    activate(try #require(URL(string: edited)))
    #expect(spy.opened == [original])
    #expect(try await waitForUIState { address() == original.absoluteString })
    fixture.store.selectTaskFromList(fixture.second.id)
    try await fixture.settle()
    let second = try fixture.notesEditor()
    #expect(second.textStorage?.attribute(.link, at: 0, effectiveRange: nil) == nil)
  }

  @Test("Selecting another task during composition shows its notes in a new editor")
  func selectingAnotherTaskDuringComposition() async throws {
    let fixture = try await Fixture(firstNotes: "第一条备注", secondNotes: "第二条备注")
    defer { fixture.close() }
    let previous = try fixture.notesEditor()
    #expect(previous.string == "第一条备注")

    fixture.compose(in: previous)
    fixture.store.selectTaskFromList(fixture.second.id)
    try await fixture.settle()

    let editor = try fixture.notesEditor()
    #expect(editor !== previous)
    #expect(editor.string == "第二条备注")
    #expect(!editor.hasMarkedText())
    #expect(fixture.store.taskDetailNotes == "第二条备注")
    #expect(!fixture.store.taskDetailDraftHasChanges(for: fixture.second.id))
  }

  @Test("Two tasks with the same notes do not share a composition")
  func tasksWithTheSameNotes() async throws {
    let fixture = try await Fixture(firstNotes: "", secondNotes: "")
    defer { fixture.close() }
    let previous = try fixture.notesEditor()
    fixture.compose(in: previous)
    fixture.store.selectTaskFromList(fixture.second.id)
    try await fixture.settle()

    let editor = try fixture.notesEditor()
    #expect(editor !== previous)
    #expect(editor.string.isEmpty)
    #expect(!editor.hasMarkedText())
    #expect(!fixture.store.taskDetailDraftHasChanges(for: fixture.second.id))

    fixture.type("中文", in: editor)
    #expect(fixture.store.taskDetailDraftTaskID == fixture.second.id)
    #expect(fixture.store.taskDetailNotes == "中文")
  }

  @Test("Text committed before the inspector shows the next task is not written to it")
  func commitBeforeTheInspectorCatchesUp() async throws {
    let fixture = try await Fixture(firstNotes: "第一条备注", secondNotes: "第二条备注")
    defer { fixture.close() }
    let previous = try fixture.notesEditor()
    fixture.compose(in: previous)
    // The selection has moved and the draft is the second task's, but SwiftUI
    // has not updated the inspector: the editor on screen is still the first
    // task's when the input method commits.
    fixture.store.selectTaskFromList(fixture.second.id)
    previous.insertText("中文", replacementRange: previous.markedRange())
    fixture.type("x", in: previous)

    #expect(fixture.store.taskDetailNotes == "第二条备注")
    try await fixture.settle()
    #expect(try fixture.notesEditor().string == "第二条备注")
    #expect(fixture.store.taskDetailNotes == "第二条备注")
    #expect(!fixture.store.taskDetailDraftHasChanges(for: fixture.second.id))
  }

  @Test("Undo after selecting another task changes nothing, and the first task's typing is saved")
  func undoAfterSelectingAnotherTask() async throws {
    let fixture = try await Fixture(
      firstNotes: "第一条备注", secondNotes: "第二条备注，比第一条长很多的一段文字")
    defer { fixture.close() }
    let previous = try fixture.notesEditor()
    fixture.type("，补充", in: previous)
    #expect(fixture.store.taskDetailNotes == "第一条备注，补充")

    fixture.store.selectTaskFromList(fixture.second.id)
    try await fixture.settle()
    let editor = try fixture.notesEditor()
    #expect(try #require(editor.undoManager).canUndo == false)
    #expect(try #require(fixture.window.undoManager).canUndo == false)
    editor.undoManager?.undo()
    previous.undoManager?.undo()
    fixture.window.undoManager?.undo()

    #expect(editor.string == "第二条备注，比第一条长很多的一段文字")
    #expect(fixture.store.taskDetailNotes == "第二条备注，比第一条长很多的一段文字")
    #expect(!fixture.store.taskDetailDraftHasChanges(for: fixture.second.id))
    #expect(try await fixture.stored("第一条备注，补充", in: fixture.first))
    #expect(
      try await fixture.core.loadTask(id: fixture.second.id).notes == "第二条备注，比第一条长很多的一段文字")
  }
}
