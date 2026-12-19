import AppKit
import SwiftUI
import Testing

@testable import LorvexApple

/// The store holds one review draft, for the selected day, and a day's form
/// writes into it only while its day is the selected one. A form that is still
/// on screen for another day, between the selection moving and the page being
/// rebuilt, can still receive input, and that input is not the selected day's.
@MainActor
struct DailyReviewFormBindingTests {
  private func note(in view: NSView) -> NSTextView? {
    if let editor = view as? NSTextView,
      editor.accessibilityPlaceholderValue() == ReviewCalmCopy.notePrompt
    {
      return editor
    }
    for child in view.subviews {
      if let editor = note(in: child) { return editor }
    }
    return nil
  }

  @Test("A wide journal reserves its writing column before the day's context arrives")
  func reservedWritingColumn() async throws {
    _ = NSApplication.shared
    let suiteName = "DailyReviewFormBindingTests.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suiteName))
    defer { defaults.removePersistentDomain(forName: suiteName) }
    let store = AppStore(core: try await makeSeededInMemoryCore(), defaults: defaults)
    await store.refresh()
    let host = NSHostingView(rootView: DailyReviewForm(store: store, date: store.selectedReviewDate))
    let window = NSWindow(
      contentRect: NSRect(x: -20000, y: -20000, width: 1000, height: 780),
      styleMask: [.borderless], backing: .buffered, defer: false)
    window.contentView = host
    defer { window.contentView = nil }
    host.layoutSubtreeIfNeeded()
    let editor = try #require(note(in: host))
    let initial = editor.convert(editor.bounds, to: host)
    // The old centered 660-point column started more than 170 points in.
    #expect(initial.minX < 100)
    #expect(initial.width > 400 && initial.width < 610)
    editor.insertText("Evening", replacementRange: NSRange(location: 0, length: 0))
    editor.setSelectedRange(NSRange(location: 2, length: 3))
    await store.loadDayReviewEvidence(date: store.selectedReviewDate)
    host.layoutSubtreeIfNeeded()
    #expect(note(in: host) === editor)
    #expect(editor.selectedRange() == NSRange(location: 2, length: 3))
    let updated = editor.convert(editor.bounds, to: host)
    #expect(abs(updated.minX - initial.minX) < 1)
    #expect(abs(updated.width - initial.width) < 1)
  }

  @Test("A form for a day that is no longer selected writes nothing into the draft")
  func formForAnotherDay() async throws {
    _ = NSApplication.shared
    let suiteName = "DailyReviewFormBindingTests.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suiteName))
    defer { defaults.removePersistentDomain(forName: suiteName) }
    let store = AppStore(core: try makeInMemoryCore(), defaults: defaults)
    await store.refresh()
    let formsDay = store.selectedReviewDate
    let host = NSHostingView(rootView: DailyReviewForm(store: store, date: formsDay))
    let window = NSWindow(
      contentRect: NSRect(x: -20000, y: -20000, width: 1000, height: 780),
      styleMask: [.borderless], backing: .buffered, defer: false)
    window.contentView = host
    defer { window.contentView = nil }
    host.layoutSubtreeIfNeeded()
    let editor = try #require(note(in: host))

    editor.insertText("今天", replacementRange: NSRange(location: 0, length: 0))
    #expect(store.dailyReviewSummaryDraft == "今天")

    // The selected day's draft holds the same text the form last wrote, as two
    // days with the same text do, so only the form's own day check refuses.
    store.selectedReviewDate = "2000-01-01"
    editor.insertText("昨天", replacementRange: NSRange(location: editor.string.utf16.count, length: 0))
    #expect(store.dailyReviewSummaryDraft == "今天")
  }
}
