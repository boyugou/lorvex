import AppKit
import LorvexCore
import SwiftUI
import Testing

@testable import LorvexApple

@MainActor
@Suite("Mac quick add stays with its window and destination")
struct MacQuickAddTests {
  @Test("A command issued before the row mounts is consumed once by the correct draft")
  func beforeMount() async throws {
    let store = AppStore(core: try await makeSeededInMemoryCore())
    store.setTaskWorkspaceListScope(nil)
    store.selection = .calendar
    AppCommand.newTask.perform(in: store)
    let token = store.quickAddFocusToken
    #expect(store.selection == .tasks)
    #expect(!store.claimQuickAddFocus(token, draft: store.inlineDraft(for: .today)))
    #expect(store.claimQuickAddFocus(token, draft: store.inlineDraft(for: .inbox)))
    #expect(!store.claimQuickAddFocus(token, draft: store.inlineDraft(for: .inbox)))
  }

  @Test("Changing pages or lists cancels outstanding requests and a stale token never wins")
  func scopeChanges() async throws {
    let store = AppStore(core: try await makeSeededInMemoryCore())
    store.selection = .tasks
    store.setTaskWorkspaceListScope("sketches")
    let list = store.inlineDraft(for: .list("sketches"))
    list.title = "Keep this"
    store.requestQuickAddFocus()
    let first = store.quickAddFocusToken
    store.requestQuickAddFocus()
    #expect(!store.claimQuickAddFocus(first, draft: list))
    #expect(store.claimQuickAddFocus(store.quickAddFocusToken, draft: list))
    store.requestQuickAddFocus()
    store.setTaskWorkspaceListScope(nil)
    store.setTaskWorkspaceListScope("sketches")
    #expect(!store.claimQuickAddFocus(store.quickAddFocusToken, draft: list))
    store.requestQuickAddFocus()
    store.selection = .today
    store.selection = .tasks
    #expect(!store.claimQuickAddFocus(store.quickAddFocusToken, draft: list))
    #expect(list.title == "Keep this")
  }

  @Test("New Task resumes a draft without selecting the text that the next keystroke would replace")
  func resumeDraft() async throws {
    let store = AppStore(core: try await makeSeededInMemoryCore())
    store.selection = .today
    let draft = store.inlineDraft(for: .today)
    let original = "新想法 💡"
    draft.title = original
    store.requestQuickAddFocus()
    let row = QuickAddRow(
      draft: draft, placeholder: "Add a task",
      focusToken: store.quickAddFocusToken, claimFocus: store.claimQuickAddFocus,
      openTask: store.inspectRelatedTask, store: store
    ) { _ in true }
    let host = NSHostingView(rootView: row.environment(MainWindowLayout()))
    let panel = QuickAddTestPanel(
      contentRect: NSRect(x: 0, y: 0, width: 440, height: 120),
      styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    panel.contentView = host
    defer { panel.contentView = nil }
    host.layoutSubtreeIfNeeded()
    let field = try #require(editableField(host))
    let end = NSRange(location: original.utf16.count, length: 0)
    #expect(try await waitForUIState { field.currentEditor()?.selectedRange == end })
    let editor = try #require(field.currentEditor() as? NSTextView)
    #expect(editor.selectedRange() == end)
    #expect(draft.title == original)
    // Use the live selection to exercise the next keystroke, including
    // the non-BMP character immediately before the insertion point.
    editor.insertText("!", replacementRange: NSRange(location: NSNotFound, length: 0))
    #expect(editor.string == original + "!")
    #expect(draft.title == original + "!")
  }

  @Test("Parsed words grow away from the field and leave room for the list even after a large paste")
  func stableComposer() async throws {
    let store = AppStore(core: try await makeSeededInMemoryCore())
    let long = "Read tomorrow " + (0..<50).map { "#chapter-\($0)" }.joined(separator: " ")
    #expect(store.quickAddPreview(long).words.count > 24)
    for edge in [VerticalEdge.top, .bottom] {
      let blank = try measure(store, title: "", edge: edge)
      let plain = try measure(store, title: "Read", edge: edge)
      let parsed = try measure(store, title: "Read tomorrow 30 min", edge: edge)
      let pasted = try measure(store, title: long, edge: edge)
      #expect(plain.height > blank.height)
      #expect(plain.height <= blank.height + CaptureChip.height + 8)
      #expect(parsed.height > plain.height)
      #expect(pasted.height > parsed.height)
      #expect(pasted.height <= blank.height + QuickAddRowMetrics.previewLimit + 40)
      for result in [plain, parsed, pasted] {
        #expect(abs(result.inset - blank.inset) < 1)
      }
    }
  }

  @Test("Quick Capture keeps its editor through confirmation and bounds the height of a long paste")
  func quickCaptureEditor() async throws {
    let store = AppStore(core: try await makeSeededInMemoryCore())
    await store.refresh()
    let model = QuickCaptureModel(store: store, confirmationHold: .seconds(3600))
    let host = NSHostingView(rootView: QuickCaptureCard(model: model))
    let panel = QuickCapturePanel(
      contentRect: NSRect(origin: .zero, size: host.fittingSize),
      styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    panel.contentView = host
    defer { panel.contentView = nil }
    host.layoutSubtreeIfNeeded()
    let field = try #require(editableField(host))
    let blank = host.fittingSize
    model.text = "Read the brief"
    host.layoutSubtreeIfNeeded()
    _ = try await waitForUIState { host.fittingSize.height > blank.height }
    #expect(host.fittingSize.width == blank.width)
    #expect(host.fittingSize.height <= blank.height + CaptureChip.height + 10)
    #expect(editableField(host) === field)
    let write = try #require(model.submit())
    defer { write.cancel() }
    _ = try await waitForUIState { model.phase != .editing }
    guard case .captured = model.phase else {
      Issue.record("Capture never reached confirmation")
      return
    }
    host.layoutSubtreeIfNeeded()
    #expect(editableField(host) === field)
    #expect(host.fittingSize == blank)
    model.text = "Read tomorrow " + (0..<88).map { "#sample\($0)" }.joined(separator: " ")
    // macOS 15 hands a change to the views in the next turn of the run loop.
    for _ in 0..<100 where host.fittingSize.height <= blank.height {
      try await Task.sleep(for: .milliseconds(20))
      host.layoutSubtreeIfNeeded()
    }
    let pasted = host.fittingSize
    #expect(pasted.width == blank.width)
    #expect(pasted.height > blank.height)
    #expect(pasted.height <= blank.height + QuickAddRowMetrics.previewLimit + 40)
    #expect(editableField(host) === field)
    write.cancel()
    await write.value
  }

  @Test("Menu bar keeps the same field and width across capture, confirmation and a long line")
  func menuBarEditor() async throws {
    let store = AppStore(core: try await makeSeededInMemoryCore())
    await store.refresh()
    let model = QuickCaptureModel(store: store, surface: .menuBar, confirmationHold: .seconds(3600))
    let host = NSHostingView(
      rootView: QuickCaptureEditor(model: model).padding(.horizontal, LorvexDesign.Spacing.m).frame(width: 340))
    let panel = NSPanel(
      contentRect: NSRect(origin: .zero, size: host.fittingSize),
      styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    panel.contentView = host
    defer { panel.contentView = nil }
    host.layoutSubtreeIfNeeded()
    let field = try #require(editableField(host))
    let blank = host.fittingSize
    let initialField = field.convert(field.bounds, to: host)
    model.text = "Order flowers"
    _ = try await waitForUIState { host.fittingSize.height > blank.height }
    host.setFrameSize(host.fittingSize)
    host.layoutSubtreeIfNeeded()
    // Date and list choices appear below the field, even on an undated
    // line. The Add target must leave the full typing width available.
    let typing = field.convert(field.bounds, to: host)
    #expect(typing.width == initialField.width)
    #expect(typing.minX == initialField.minX)
    #expect(host.fittingSize.height <= blank.height + CaptureChip.height + LorvexDesign.Spacing.s)
    model.text = "Order flowers tomorrow"
    let write = try #require(model.submit())
    defer { write.cancel() }
    _ = try await waitForUIState { model.phase != .editing }
    guard case .captured = model.phase else {
      Issue.record("The menu bar should show where the task landed")
      return
    }
    host.layoutSubtreeIfNeeded()
    #expect(editableField(host) === field)
    #expect(host.fittingSize == blank)
    model.text = "Plan tomorrow " + (0..<60).map { "#tag\($0)" }.joined(separator: " ")
    #expect(model.phase == .editing)
    _ = try await waitForUIState { host.fittingSize.height > blank.height }
    host.layoutSubtreeIfNeeded()
    #expect(host.fittingSize.width == 340)
    #expect(host.fittingSize.height <= blank.height + QuickAddRowMetrics.previewLimit + 80)
    #expect(editableField(host) === field)
    write.cancel()
    await write.value
    #expect(model.text.hasPrefix("Plan tomorrow"))
  }

  private func measure(_ store: AppStore, title: String, edge: VerticalEdge) throws -> (height: CGFloat, inset: CGFloat)
  {
    let draft = InlineCaptureDraft()
    draft.title = title
    let row = QuickAddRow(
      draft: draft, placeholder: "Add a task", edge: edge, openTask: store.inspectRelatedTask, store: store
    ) { _ in true }
    let host = NSHostingView(rootView: row.frame(width: 392).fixedSize(horizontal: false, vertical: true))
    let window = NSWindow(
      contentRect: NSRect(origin: .zero, size: host.fittingSize), styleMask: [.borderless],
      backing: .buffered, defer: false)
    window.contentView = host
    defer { window.contentView = nil }
    host.layoutSubtreeIfNeeded()
    let field = try #require(editableField(host))
    let y = field.convert(field.bounds, to: host).midY
    let height = host.bounds.height
    return (height, edge == .top ? y : height - y)
  }

  private func editableField(_ view: NSView) -> NSTextField? {
    if let field = view as? NSTextField, field.isEditable { return field }
    for child in view.subviews {
      if let found = editableField(child) { return found }
    }
    return nil
  }
}

// Command-N is handled in the key window. An unordered, borderless NSPanel
// has no key view loop on some runners. Keep the panel offscreen throughout.
@MainActor
private final class QuickAddTestPanel: NSPanel {
  override var isKeyWindow: Bool { true }
  override var canBecomeKey: Bool { true }
}
