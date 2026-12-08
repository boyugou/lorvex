import AppKit
import LorvexCore
import SwiftUI
import Testing

@testable import LorvexApple

@MainActor
struct ReviewAutosaveCompositionTests {
  private func note(in view: NSView) -> NSTextView? {
    if let editor = view as? NSTextView,
      editor.accessibilityPlaceholderValue() == ReviewCalmCopy.notePrompt {
      return editor
    }
    for child in view.subviews {
      if let editor = note(in: child) { return editor }
    }
    return nil
  }

  private func waitForAutosave(
    _ summary: String, in core: SwiftLorvexCoreService, store: AppStore
  ) async throws -> Bool {
    let clock = ContinuousClock()
    let deadline = clock.now.advanced(by: .seconds(5))
    while clock.now < deadline {
      if try await core.loadDailyReview(date: store.dailyReviewEditorDate)?.summary == summary,
        store.dailyReviewDraftMatchesLoaded {
        return true
      }
      try await Task.sleep(for: .milliseconds(20))
    }
    return false
  }

  @Test("The real review autosave preserves marked text, then persists the committed Chinese")
  func autosaveDuringComposition() async throws {
    _ = NSApplication.shared
    let core = try makeInMemoryCore()
    let store = AppStore(core: core)
    await store.refresh()
    store.selection = .reviews
    let host = NSHostingView(rootView: ReviewsWorkspaceView(store: store, mode: .constant(.daily)))
    let window = NSWindow(
      contentRect: NSRect(x: -20000, y: -20000, width: 1000, height: 780),
      styleMask: [.borderless], backing: .buffered, defer: false)
    window.contentView = host
    defer { window.contentView = nil }
    host.layoutSubtreeIfNeeded()
    let editor = try #require(note(in: host))

    // Use the production view's 1.2-second debounce and the real in-memory
    // database write, rather than directly calling the store's save method.
    editor.insertText("已写内容", replacementRange: NSRange(location: 0, length: 0))
    editor.setMarkedText("zhongwen", selectedRange: NSRange(location: 8, length: 0),
      replacementRange: NSRange(location: editor.string.utf16.count, length: 0))
    let markedRange = editor.markedRange()
    let selection = editor.selectedRange()
    try #require(await waitForAutosave("已写内容", in: core, store: store))

    #expect(note(in: host) === editor)
    #expect(editor.string == "已写内容zhongwen")
    #expect(editor.hasMarkedText())
    #expect(editor.markedRange() == markedRange)
    #expect(editor.selectedRange() == selection)
    #expect(store.dailyReviewSummaryDraft == "已写内容")

    editor.insertText("中文", replacementRange: editor.markedRange())
    try #require(await waitForAutosave("已写内容中文", in: core, store: store))
    #expect(!editor.hasMarkedText())
    #expect(editor.string == "已写内容中文")
    #expect(store.dailyReviewSummaryDraft == editor.string)
  }
}
