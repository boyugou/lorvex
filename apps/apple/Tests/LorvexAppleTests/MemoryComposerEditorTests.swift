import AppKit
import LorvexCore
import SwiftUI
import Testing

@testable import LorvexApple

/// The memory composer's content editor belongs to one draft: it stays while
/// the draft is saved, renamed, or refreshed, and is replaced when the composer
/// opens another entry or returns to a new one. A new editor ends the
/// composition in progress and moves the focus away from the person typing.
@MainActor
struct MemoryComposerEditorTests {
  private func contentEditor(in view: NSView) -> NSTextView? {
    if let editor = view as? NSTextView, editor.accessibilityPlaceholderValue() != nil { return editor }
    for child in view.subviews {
      if let editor = contentEditor(in: child) { return editor }
    }
    return nil
  }

  private func settle(_ host: NSView) async throws {
    host.layoutSubtreeIfNeeded()
    try await Task.sleep(for: .milliseconds(30))
    host.layoutSubtreeIfNeeded()
  }

  @Test("The draft keeps its editor when a save gives it a key")
  func editorSurvivesTheFirstSave() async throws {
    _ = NSApplication.shared
    let core = StubCoreService(preview: try await makeSeededInMemoryCore())
    let store = AppStore(core: core)
    await store.refresh()
    let host = NSHostingView(rootView: MemoryComposerCard(store: store))
    let window = NSWindow(
      contentRect: NSRect(x: -20000, y: -20000, width: 600, height: 400),
      styleMask: [.borderless], backing: .buffered, defer: false)
    window.contentView = host
    defer { window.contentView = nil }
    try await settle(host)
    let editor = try #require(contentEditor(in: host))
    store.memoryKeyDraft = "travel_notes"
    editor.insertText("Prefers aisle seats.", replacementRange: NSRange(location: 0, length: 0))
    // The person keeps typing while the save is in flight, so the composer
    // keeps the draft and holds the entry the save wrote.
    core.loadMemoryGate = {
      await MainActor.run {
        editor.insertText(" Vegetarian.", replacementRange: NSRange(location: editor.string.utf16.count, length: 0))
      }
    }

    #expect(await store.saveMemoryDraft())
    #expect(store.memoryEditingKey == "travel_notes")
    try await settle(host)

    #expect(contentEditor(in: host) === editor)
    editor.insertText(" Window.", replacementRange: NSRange(location: editor.string.utf16.count, length: 0))
    #expect(store.memoryContentDraft == "Prefers aisle seats. Vegetarian. Window.")
  }

  @Test("The composer replaces the editor when it opens another entry or returns to a new one")
  func editorIsReplacedForAnotherDraft() async throws {
    _ = NSApplication.shared
    let store = AppStore(core: try await makeSeededInMemoryCore())
    await store.loadMemory()
    let entry = try #require(store.memoryEntries.first)
    let host = NSHostingView(rootView: MemoryComposerCard(store: store))
    let window = NSWindow(
      contentRect: NSRect(x: -20000, y: -20000, width: 600, height: 400),
      styleMask: [.borderless], backing: .buffered, defer: false)
    window.contentView = host
    defer { window.contentView = nil }
    try await settle(host)
    let created = try #require(contentEditor(in: host))

    #expect(store.beginEditingMemory(entry))
    try await settle(host)
    let opened = try #require(contentEditor(in: host))
    #expect(opened !== created)
    #expect(opened.string == entry.content)

    store.cancelEditingMemory()
    try await settle(host)
    let cleared = try #require(contentEditor(in: host))
    #expect(cleared !== opened)
    #expect(cleared.string.isEmpty)
  }

  @Test("An editor left over from an earlier draft cannot write into the current one")
  func earlierDraftsEditorIsRefused() async throws {
    _ = NSApplication.shared
    let preview = try await makeSeededInMemoryCore()
    _ = try await preview.upsertMemory(key: "first_entry", content: "Same text.")
    _ = try await preview.upsertMemory(key: "second_entry", content: "Same text.")
    let store = AppStore(core: preview)
    await store.loadMemory()
    let first = try #require(store.memoryEntries.first { $0.key == "first_entry" })
    let second = try #require(store.memoryEntries.first { $0.key == "second_entry" })
    let host = NSHostingView(rootView: MemoryComposerCard(store: store))
    let window = NSWindow(
      contentRect: NSRect(x: -20000, y: -20000, width: 600, height: 400),
      styleMask: [.borderless], backing: .buffered, defer: false)
    window.contentView = host
    defer { window.contentView = nil }
    #expect(store.beginEditingMemory(first))
    try await settle(host)
    let earlier = try #require(contentEditor(in: host))
    #expect(earlier.string == "Same text.")

    // The composer moves to a draft with the same text and the view has not
    // been rebuilt yet, as when input arrives between the two. Only the
    // editor's own draft check refuses what it writes.
    #expect(store.beginEditingMemory(second))
    earlier.insertText(" Stray.", replacementRange: NSRange(location: earlier.string.utf16.count, length: 0))
    #expect(store.memoryContentDraft == "Same text.")
  }
}
