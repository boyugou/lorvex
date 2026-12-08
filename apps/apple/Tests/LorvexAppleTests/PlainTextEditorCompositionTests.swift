import AppKit
import Observation
import SwiftUI
import Testing

@testable import LorvexApple

@MainActor @Observable
private final class PlainTextEditorTestDraft {
  var text = "已写内容"
  var generation = 0
}

@MainActor
@Suite("Plain text editor composition", .serialized)
struct PlainTextEditorCompositionTests {
  private struct Host: View {
    @Bindable var draft: PlainTextEditorTestDraft
    var body: some View {
      VStack {
        // The review journal wraps its store Binding in the same way.
        LorvexPlainTextEditor(
          text: Binding(get: { draft.text }, set: { draft.text = $0 }),
          placeholder: "Composition test")
        Text("Revision \(draft.generation)")
      }
    }
  }

  @MainActor
  private final class Fixture {
    let draft = PlainTextEditorTestDraft()
    let host: NSHostingView<Host>
    let window: NSWindow

    init() {
      _ = NSApplication.shared
      host = NSHostingView(rootView: Host(draft: draft))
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
      editor.setMarkedText(text, selectedRange: NSRange(location: text.utf16.count, length: 0),
        replacementRange: NSRange(location: editor.string.utf16.count, length: 0))
    }

    func close() { window.contentView = nil }
  }

  @Test("An autosave-style refresh preserves marked text and its selection")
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
  }

  @Test("Input-method change notifications do not publish uncommitted text")
  func markedChangeNotification() async throws {
    let fixture = Fixture()
    defer { fixture.close() }
    try await fixture.settle()
    let editor = try fixture.editor()
    fixture.compose(in: editor)
    editor.didChangeText()
    try await fixture.settle()

    #expect(fixture.draft.text == "已写内容")
    #expect(editor.hasMarkedText())
    #expect(editor.string == "已写内容zhongwen")
  }

  @Test("A local commit survives a refresh received during composition")
  func commitAfterRefresh() async throws {
    let fixture = Fixture()
    defer { fixture.close() }
    try await fixture.settle()
    let editor = try fixture.editor()
    fixture.compose(in: editor)
    fixture.draft.text = "Incoming peer text"
    try await fixture.settle()
    #expect(editor.string == "已写内容zhongwen")
    #expect(editor.hasMarkedText())

    editor.insertText("中文", replacementRange: editor.markedRange())
    try await fixture.settle()
    #expect(fixture.draft.text == "已写内容中文")
    #expect(editor.string == fixture.draft.text)
    #expect(!editor.hasMarkedText())
    #expect(editor.selectedRange().location == editor.string.utf16.count)
    fixture.draft.generation += 1
    try await fixture.settle()
    #expect(editor.string == "已写内容中文")
  }

  @Test("Unmarking accepts the composition even without a change notification")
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
    #expect(fixture.draft.text == editor.string)
  }

  @Test("Cancelling composition adopts the latest deferred refresh")
  func cancellationAfterRefresh() async throws {
    let fixture = Fixture()
    defer { fixture.close() }
    try await fixture.settle()
    let editor = try fixture.editor()
    fixture.compose(in: editor)
    fixture.draft.text = "First peer update"
    try await fixture.settle()
    fixture.draft.text = "Latest peer update"
    try await fixture.settle()

    editor.insertText("", replacementRange: editor.markedRange())
    try await fixture.settle()
    #expect(!editor.hasMarkedText())
    #expect(editor.string == "Latest peer update")
    #expect(fixture.draft.text == "Latest peer update")
  }

  @Test("A replacement with no net change adopts a deferred refresh")
  func unchangedReplacementAfterRefresh() async throws {
    let fixture = Fixture()
    defer { fixture.close() }
    try await fixture.settle()
    let editor = try fixture.editor()
    let range = NSRange(location: 0, length: editor.string.utf16.count)
    editor.setMarkedText("已写内容", selectedRange: NSRange(location: 4, length: 0), replacementRange: range)
    fixture.draft.text = "Peer update"
    try await fixture.settle()
    editor.unmarkText()
    try await fixture.settle()

    #expect(editor.string == "Peer update")
    #expect(fixture.draft.text == "Peer update")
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
    #expect(fixture.draft.text == editor.string)
  }

  @Test("Composition handling preserves native undo and redo text")
  func undoCommittedComposition() async throws {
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
    try await fixture.settle()
    #expect(editor.string == "已写内容")
    #expect(!editor.hasMarkedText())

    #expect(undo.canRedo)
    undo.redo()
    try await fixture.settle()
    #expect(editor.string == "已写内容中文")
    #expect(!editor.hasMarkedText())
  }

  @Test("Ordinary edits, clearing, and external refreshes still update the editor")
  func ordinaryEditingAndRefresh() async throws {
    let fixture = Fixture()
    defer { fixture.close() }
    try await fixture.settle()
    let editor = try fixture.editor()
    editor.insertText("中文", replacementRange: NSRange(location: editor.string.utf16.count, length: 0))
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
}
