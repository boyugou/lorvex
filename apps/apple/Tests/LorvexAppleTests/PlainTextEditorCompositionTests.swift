import AppKit
import Observation
import SwiftUI
import Testing

@testable import LorvexApple

@MainActor @Observable
private final class PlainTextEditorTestDraft {
  var text: String
  var documentID = 1
  var generation = 0
  /// Every value the editor wrote to its binding, in order.
  @ObservationIgnored var writes: [String] = []
  /// Whether the binding refuses a write, as one made for another document does.
  @ObservationIgnored var refuses = false

  init(text: String) { self.text = text }
}

/// The editor's contract between its text view and its binding, driven through
/// the text view's input-client methods the way an input method drives them.
///
/// No keyboard or input method runs, and the window never becomes the key
/// window, so no input context is active. Two things therefore go unchecked
/// here and need a real input method: what the input method does when the
/// editor asks it to discard a composition, and what it does when the editor
/// loses focus in the middle of one.
@MainActor
@Suite("Plain text editor composition", .serialized)
struct PlainTextEditorCompositionTests {
  private struct Host: View {
    @Bindable var draft: PlainTextEditorTestDraft
    let placeholder: String
    let growsWithContent: Bool

    var body: some View {
      VStack {
        // The review journal wraps its store Binding in the same way.
        LorvexPlainTextEditor(
          text: Binding(
            get: { draft.text },
            set: {
              guard !draft.refuses else { return }
              draft.writes.append($0)
              draft.text = $0
            }),
          documentID: draft.documentID,
          placeholder: placeholder, growsWithContent: growsWithContent)
        Text("Revision \(draft.generation)")
      }
    }
  }

  @MainActor
  private final class Fixture {
    let draft: PlainTextEditorTestDraft
    let host: NSHostingView<Host>
    let window: NSWindow

    init(text: String = "已写内容", placeholder: String = "Composition test", growsWithContent: Bool = false) {
      _ = NSApplication.shared
      draft = PlainTextEditorTestDraft(text: text)
      host = NSHostingView(
        rootView: Host(draft: draft, placeholder: placeholder, growsWithContent: growsWithContent))
      window = NSWindow(
        contentRect: NSRect(x: -20000, y: -20000, width: 600, height: 300),
        styleMask: [.borderless], backing: .buffered, defer: false)
      window.contentView = host
    }

    func settle() async throws {
      host.layoutSubtreeIfNeeded()
      try await Task.sleep(for: .milliseconds(20))
      host.layoutSubtreeIfNeeded()
    }

    func editor() throws -> NSTextView {
      @MainActor func find(in view: NSView) -> NSTextView? {
        if let editor = view as? NSTextView { return editor }
        return view.subviews.lazy.compactMap { find(in: $0) }.first
      }
      return try #require(find(in: host))
    }

    func compose(in editor: NSTextView, text: String = "zhongwen") {
      editor.setMarkedText(
        text, selectedRange: NSRange(location: text.utf16.count, length: 0),
        replacementRange: NSRange(location: editor.string.utf16.count, length: 0))
    }

    func cancelComposition(in editor: NSTextView) {
      editor.setMarkedText(
        "", selectedRange: NSRange(location: 0, length: 0),
        replacementRange: NSRange(location: NSNotFound, length: 0))
    }

    func type(_ text: String, in editor: NSTextView) {
      editor.insertText(text, replacementRange: NSRange(location: editor.string.utf16.count, length: 0))
    }

    /// What the editor draws, for comparing two editors pixel by pixel.
    func rendering() throws -> Data {
      host.layoutSubtreeIfNeeded()
      let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
      host.cacheDisplay(in: host.bounds, to: bitmap)
      return try #require(bitmap.tiffRepresentation)
    }

    func close() { window.contentView = nil }
  }

  @Test("A refresh that leaves the text unchanged preserves marked text and its selection")
  func refreshDuringComposition() async throws {
    let fixture = Fixture()
    defer { fixture.close() }
    try await fixture.settle()
    let editor = try fixture.editor()
    fixture.compose(in: editor)
    let marked = editor.markedRange()
    let selection = editor.selectedRange()
    fixture.draft.generation += 1
    try await fixture.settle()

    #expect(editor.string == "已写内容zhongwen")
    #expect(editor.hasMarkedText())
    #expect(editor.markedRange() == marked)
    #expect(editor.selectedRange() == selection)
    #expect(fixture.draft.text == "已写内容")
    #expect(fixture.draft.writes.isEmpty)
  }

  @Test("Marked text that wraps grows the editor without ending the composition")
  func wrappingComposition() async throws {
    let fixture = Fixture(growsWithContent: true)
    defer { fixture.close() }
    try await fixture.settle()
    let editor = try fixture.editor()
    let before = try #require(editor.enclosingScrollView).frame.height
    fixture.compose(in: editor, text: String(repeating: "zhongwen shuru ", count: 30))
    try await fixture.settle()
    try await fixture.settle()

    #expect(try #require(editor.enclosingScrollView).frame.height > before)
    #expect(editor.hasMarkedText())
    #expect(fixture.draft.text == "已写内容")
  }

  @Test("A change notification during composition does not publish uncommitted text")
  func markedChangeNotification() async throws {
    let fixture = Fixture()
    defer { fixture.close() }
    try await fixture.settle()
    let editor = try fixture.editor()
    fixture.compose(in: editor)
    editor.didChangeText()
    try await fixture.settle()

    #expect(fixture.draft.writes.isEmpty)
    #expect(editor.hasMarkedText())
    #expect(editor.string == "已写内容zhongwen")
  }

  @Test("A committed composition is published once and survives a refresh")
  func commitPublishes() async throws {
    let fixture = Fixture()
    defer { fixture.close() }
    try await fixture.settle()
    let editor = try fixture.editor()
    fixture.compose(in: editor)
    editor.insertText("中文", replacementRange: editor.markedRange())

    #expect(fixture.draft.writes == ["已写内容中文"])
    #expect(!editor.hasMarkedText())
    #expect(editor.selectedRange().location == editor.string.utf16.count)
    fixture.draft.generation += 1
    try await fixture.settle()
    #expect(editor.string == "已写内容中文")
  }

  @Test("Unmarking accepts the composition and publishes only the finished text")
  func unmarkCommitsText() async throws {
    let fixture = Fixture()
    defer { fixture.close() }
    try await fixture.settle()
    let editor = try fixture.editor()
    fixture.compose(in: editor)
    editor.unmarkText()
    try await fixture.settle()

    #expect(!editor.hasMarkedText())
    #expect(editor.string == "已写内容zhongwen")
    // AppKit unmarks by removing the marked text and inserting it again; the
    // text in between is never written.
    #expect(fixture.draft.writes == ["已写内容zhongwen"])
  }

  @Test(
    "A model change during composition shows the new text, ends the composition, and writes nothing",
    arguments: ["Another record", "", "已", "已写内容zhongwen", "A much longer record than the one before it"])
  func modelChangeDuringComposition(replacement: String) async throws {
    let fixture = Fixture()
    defer { fixture.close() }
    try await fixture.settle()
    let editor = try fixture.editor()
    fixture.compose(in: editor)
    fixture.draft.text = replacement
    try await fixture.settle()

    #expect(editor.string == replacement)
    #expect(!editor.hasMarkedText())
    #expect(fixture.draft.text == replacement)
    #expect(fixture.draft.writes.isEmpty)

    fixture.type("中文", in: editor)
    #expect(fixture.draft.writes == [replacement + "中文"])
  }

  @Test("An edit made before a model change is shown is not written over it")
  func editBeforeModelChangeIsShown() async throws {
    let fixture = Fixture()
    defer { fixture.close() }
    try await fixture.settle()
    let editor = try fixture.editor()
    // The model changes and the user's key arrives before SwiftUI has updated
    // the editor.
    fixture.draft.text = "Edited elsewhere"
    fixture.type("x", in: editor)

    #expect(fixture.draft.writes.isEmpty)
    try await fixture.settle()
    #expect(editor.string == "Edited elsewhere")
    #expect(fixture.draft.text == "Edited elsewhere")
  }

  @Test("Undo cannot reach back past a model change")
  func undoAfterModelChange() async throws {
    let fixture = Fixture()
    defer { fixture.close() }
    try await fixture.settle()
    let editor = try fixture.editor()
    fixture.type("中文", in: editor)
    let undo = try #require(editor.undoManager)
    #expect(undo.canUndo)

    fixture.draft.writes = []
    fixture.draft.text = "Edited elsewhere, and longer than the text before"
    try await fixture.settle()
    #expect(!undo.canUndo)
    #expect(!undo.canRedo)
    undo.undo()

    #expect(editor.string == "Edited elsewhere, and longer than the text before")
    #expect(fixture.draft.writes.isEmpty)
  }

  @Test("The editor keeps its typing out of the window's undo history")
  func ownUndoHistory() async throws {
    let fixture = Fixture()
    defer { fixture.close() }
    try await fixture.settle()
    let editor = try fixture.editor()
    fixture.type("中文", in: editor)

    let windowUndo = try #require(fixture.window.undoManager)
    #expect(editor.undoManager !== windowUndo)
    #expect(!windowUndo.canUndo)
  }

  @Test("A new document gets a new editor even when its text is the same")
  func newDocumentWithTheSameText() async throws {
    let fixture = Fixture()
    defer { fixture.close() }
    try await fixture.settle()
    let previous = try fixture.editor()
    fixture.type("一", in: previous)
    fixture.compose(in: previous)
    fixture.draft.writes = []
    fixture.draft.documentID = 2
    try await fixture.settle()

    let editor = try fixture.editor()
    #expect(editor !== previous)
    #expect(editor.string == "已写内容一")
    #expect(!editor.hasMarkedText())
    #expect(try #require(editor.undoManager).canUndo == false)

    // Input that still reaches the editor that was replaced is not the new
    // document's.
    previous.insertText("中文", replacementRange: previous.markedRange())
    previous.undoManager?.undo()
    #expect(fixture.draft.writes.isEmpty)
    #expect(fixture.draft.text == "已写内容一")

    fixture.type("二", in: editor)
    #expect(fixture.draft.writes == ["已写内容一二"])
  }

  @Test("A write the binding refuses leaves the typed text in place and is offered again")
  func refusedWrite() async throws {
    let fixture = Fixture()
    defer { fixture.close() }
    try await fixture.settle()
    let editor = try fixture.editor()
    fixture.draft.refuses = true
    fixture.type("一", in: editor)
    fixture.draft.generation += 1
    try await fixture.settle()

    // The refusal did not change the model, so nothing replaces the text the
    // person typed.
    #expect(fixture.draft.text == "已写内容")
    #expect(editor.string == "已写内容一")

    fixture.draft.refuses = false
    fixture.type("二", in: editor)
    #expect(fixture.draft.writes == ["已写内容一二"])
    #expect(fixture.draft.text == "已写内容一二")
  }

  @Test("A cancelled composition leaves the text and the model as they were")
  func cancellation() async throws {
    let fixture = Fixture()
    defer { fixture.close() }
    try await fixture.settle()
    let editor = try fixture.editor()
    fixture.compose(in: editor)
    fixture.cancelComposition(in: editor)
    try await fixture.settle()

    #expect(!editor.hasMarkedText())
    #expect(editor.string == "已写内容")
    #expect(fixture.draft.writes.isEmpty)
  }

  @Test("Cancelling a composition typed over a selection publishes the deletion")
  func cancellationOverSelection() async throws {
    let fixture = Fixture()
    defer { fixture.close() }
    try await fixture.settle()
    let editor = try fixture.editor()
    let selection = NSRange(location: 2, length: 2)
    editor.setSelectedRange(selection)
    editor.setMarkedText("x", selectedRange: NSRange(location: 1, length: 0), replacementRange: selection)
    fixture.cancelComposition(in: editor)

    #expect(editor.string == "已写")
    #expect(fixture.draft.writes == ["已写"])
    fixture.draft.generation += 1
    try await fixture.settle()
    #expect(editor.string == "已写")
  }

  @Test("Deleting into marked text ends the composition and publishes each deletion")
  func deletionEndsComposition() async throws {
    let fixture = Fixture()
    defer { fixture.close() }
    try await fixture.settle()
    let editor = try fixture.editor()
    fixture.compose(in: editor)
    editor.deleteBackward(nil)
    #expect(!editor.hasMarkedText())
    #expect(fixture.draft.text == "已写内容zhongwe")

    editor.deleteBackward(nil)
    #expect(fixture.draft.text == "已写内容zhongw")
    fixture.draft.text = "External update"
    try await fixture.settle()
    #expect(editor.string == "External update")
  }

  @Test("Consecutive compositions retain each committed segment")
  func consecutiveCompositions() async throws {
    let fixture = Fixture()
    defer { fixture.close() }
    try await fixture.settle()
    let editor = try fixture.editor()
    fixture.compose(in: editor, text: "一")
    editor.unmarkText()
    fixture.compose(in: editor, text: "er")
    try await fixture.settle()
    #expect(fixture.draft.text == "已写内容一")
    #expect(editor.hasMarkedText())
    #expect(editor.string == "已写内容一er")

    editor.insertText("二", replacementRange: editor.markedRange())
    try await fixture.settle()
    #expect(editor.string == "已写内容一二")
    #expect(fixture.draft.writes == ["已写内容一", "已写内容一二"])
  }

  @Test("Undo and redo publish the restored text, which a refresh then keeps")
  func undoAndRedoPublish() async throws {
    let fixture = Fixture()
    defer { fixture.close() }
    try await fixture.settle()
    let editor = try fixture.editor()
    fixture.compose(in: editor)
    editor.insertText("中文", replacementRange: editor.markedRange())
    try await fixture.settle()
    let undo = try #require(editor.undoManager)
    #expect(undo.canUndo)
    undo.undo()
    #expect(editor.string == "已写内容")
    #expect(!editor.hasMarkedText())
    #expect(fixture.draft.text == "已写内容")
    fixture.draft.generation += 1
    try await fixture.settle()
    #expect(editor.string == "已写内容")

    #expect(undo.canRedo)
    undo.redo()
    #expect(editor.string == "已写内容中文")
    #expect(!editor.hasMarkedText())
    #expect(fixture.draft.text == "已写内容中文")
    fixture.draft.generation += 1
    try await fixture.settle()
    #expect(editor.string == "已写内容中文")
  }

  @Test("Text that changed without a notification is published when the editor gives up focus")
  func focusLossPublishes() async throws {
    let fixture = Fixture()
    defer { fixture.close() }
    try await fixture.settle()
    let editor = try fixture.editor()
    try #require(fixture.window.makeFirstResponder(editor))
    // A change AppKit reports through none of the editor's other hooks.
    editor.textStorage?.replaceCharacters(in: NSRange(location: 0, length: 0), with: "新")
    #expect(fixture.draft.writes.isEmpty)

    try #require(fixture.window.makeFirstResponder(nil))
    #expect(fixture.draft.writes == ["新已写内容"])
  }

  @Test("Control-Return inserts the newline Return inserts")
  func lineBreak() async throws {
    let fixture = Fixture()
    defer { fixture.close() }
    try await fixture.settle()
    let editor = try fixture.editor()
    editor.setSelectedRange(NSRange(location: editor.string.utf16.count, length: 0))
    editor.insertLineBreak(nil)
    fixture.type("下一行", in: editor)

    #expect(fixture.draft.text == "已写内容\n下一行")
  }

  @Test("Ordinary edits, clearing, and external refreshes still update the editor")
  func ordinaryEditingAndRefresh() async throws {
    let fixture = Fixture()
    defer { fixture.close() }
    try await fixture.settle()
    let editor = try fixture.editor()
    fixture.type("中文", in: editor)
    try await fixture.settle()
    #expect(fixture.draft.text == "已写内容中文")
    fixture.draft.generation += 1
    try await fixture.settle()
    #expect(editor.string == fixture.draft.text)

    editor.insertText("", replacementRange: NSRange(location: 0, length: editor.string.utf16.count))
    try await fixture.settle()
    #expect(fixture.draft.text.isEmpty)
    fixture.draft.text = "External update"
    try await fixture.settle()
    #expect(editor.string == "External update")
  }

  @Test("The placeholder hides while an empty editor holds marked text")
  func placeholderDuringComposition() async throws {
    let prompted = Fixture(text: "", placeholder: "Composition test")
    let bare = Fixture(text: "", placeholder: "")
    defer {
      prompted.close()
      bare.close()
    }
    try await prompted.settle()
    try await bare.settle()
    let empty = try prompted.rendering()
    #expect(try empty != bare.rendering())

    let promptedEditor = try prompted.editor()
    let bareEditor = try bare.editor()
    prompted.compose(in: promptedEditor)
    bare.compose(in: bareEditor)
    try await prompted.settle()
    try await bare.settle()
    #expect(prompted.draft.text.isEmpty)
    #expect(try prompted.rendering() == bare.rendering())

    prompted.cancelComposition(in: promptedEditor)
    bare.cancelComposition(in: bareEditor)
    try await prompted.settle()
    try await bare.settle()
    #expect(try prompted.rendering() == empty)

    // An empty document that replaces one in mid-composition shows its
    // placeholder again.
    prompted.compose(in: promptedEditor)
    try await prompted.settle()
    prompted.draft.documentID = 2
    try await prompted.settle()
    try await prompted.settle()
    #expect(try prompted.rendering() == empty)
  }
}
