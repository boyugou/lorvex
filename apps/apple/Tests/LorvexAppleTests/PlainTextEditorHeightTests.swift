import AppKit
import SwiftUI
import Testing

@testable import LorvexApple

/// The inspector's notes editor is as tall as its text, so a long note shows
/// whole instead of hiding below an edge that has no scroll bar.
@MainActor
@Suite("Plain text editor height")
struct PlainTextEditorHeightTests {
  private func textView(width: CGFloat, text: String) -> NSTextView {
    let view = NSTextView(frame: NSRect(x: 0, y: 0, width: width, height: 10))
    view.font = .systemFont(ofSize: 14)
    view.textContainerInset = NSSize(width: 0, height: 2)
    view.isVerticallyResizable = true
    view.textContainer?.widthTracksTextView = true
    view.string = text
    return view
  }

  @Test("the measured height follows the number of lines and the width")
  func heightFollowsTheText() {
    let oneLine = plainTextEditorContentHeight(of: textView(width: 300, text: "One line"))
    let tenLines = plainTextEditorContentHeight(
      of: textView(width: 300, text: Array(repeating: "A line", count: 10).joined(separator: "\n")))
    #expect(oneLine > 0)
    #expect(tenLines > oneLine * 8)

    let paragraph = String(repeating: "Buckeye Link opens registration on Tuesday. ", count: 12)
    let wide = plainTextEditorContentHeight(of: textView(width: 600, text: paragraph))
    let narrow = plainTextEditorContentHeight(of: textView(width: 200, text: paragraph))
    #expect(narrow > wide)
  }

  @Test("a text view with no width yet reports no height")
  func noWidthNoHeight() {
    #expect(plainTextEditorContentHeight(of: textView(width: 0, text: "Text")) == 0)
  }

  @Test("a growing editor is as tall as its text, within its minimum and maximum")
  func fittedHeightIsClamped() {
    #expect(LorvexPlainTextEditor.fittedHeight(contentHeight: 0, minHeight: 104, maxHeight: nil) == 104)
    #expect(LorvexPlainTextEditor.fittedHeight(contentHeight: 40, minHeight: 104, maxHeight: nil) == 104)
    #expect(LorvexPlainTextEditor.fittedHeight(contentHeight: 420, minHeight: 104, maxHeight: nil) == 420)
    #expect(LorvexPlainTextEditor.fittedHeight(contentHeight: 420, minHeight: 104, maxHeight: 300) == 300)
  }

  @Test("An empty note takes one line and grows in the same editor as a person types")
  func inspectorNotesGrow() async throws {
    let (store, _, id) = try await makeInspectorStore()
    store.selectOnlyTaskInWorkspace(id)
    let task = try #require(store.selectedTask)
    let detail = TaskDetailView(store: store)
    let host = NSHostingView(
      rootView: detail.notesSection(task: task).frame(width: 250).fixedSize(horizontal: false, vertical: true))
    let panel = NSPanel(
      contentRect: NSRect(x: -16000, y: -16000, width: 250, height: 300),
      styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    panel.contentView = host
    panel.orderBack(nil)
    defer { panel.orderOut(nil); panel.contentView = nil }

    func editor(in view: NSView) -> NSTextView? {
      if let text = view as? NSTextView { return text }
      for child in view.subviews {
        if let text = editor(in: child) { return text }
      }
      return nil
    }
    host.layoutSubtreeIfNeeded()
    let text = try #require(editor(in: host))
    let empty = host.fittingSize.height
    #expect(empty < 80)
    let words = "First line\nSecond line\nThird line\nFourth line\nFifth line"
    text.insertText(words, replacementRange: NSRange(location: 0, length: 0))
    for _ in 0..<60 where host.fittingSize.height < empty + 40 {
      try await Task.sleep(for: .milliseconds(25))
      host.layoutSubtreeIfNeeded()
    }
    #expect(store.taskDetailNotes == words)
    #expect(editor(in: host) === text)
    #expect(host.fittingSize.height >= empty + 40)
  }
}
