#if os(macOS)
  import AppKit
  import LorvexCore
  import SwiftUI
  import Testing

  @testable import LorvexApple

  @MainActor
  struct MemoryComposerWindowTests {
    // Exercise the system sheet in a dedicated window, outside headless CI.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["LORVEX_TEST_MEMORY_COMPOSER"] == "1"))
    func newMemoryAsksBeforeReplacingAnEdit() async throws {
      let store = AppStore(core: try await makeSeededInMemoryCore())
      await store.loadMemory()
      let entry = try #require(store.memoryEntries.first)
      #expect(store.beginEditingMemory(entry))
      store.memoryContentDraft = "The text I want to keep."
      let content = NSHostingView(rootView: MemoryWorkspaceView(store: store))
      content.sceneBridgingOptions = [.toolbars]
      let window = NSWindow(
        contentRect: NSRect(x: -20000, y: -20000, width: 840, height: 700),
        styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
      window.isReleasedWhenClosed = false
      window.contentView = content
      window.orderBack(nil)
      defer { window.close() }
      try await Task.sleep(for: .milliseconds(750))

      let new = String(
        localized: "memory.composer.title", defaultValue: "New Memory", table: "Localizable", bundle: LorvexL10n.bundle)
      let cancel = String(
        localized: "common.cancel", defaultValue: "Cancel", table: "Localizable", bundle: LorvexL10n.bundle)
      let discard = String(
        localized: "memory.composer.discard", defaultValue: "Discard", table: "Localizable", bundle: LorvexL10n.bundle)
      let button = try #require(window.toolbar?.items.first { $0.label == new }?.view)

      for action in [cancel, discard] {
        let point = button.convert(NSPoint(x: button.bounds.midX, y: button.bounds.midY), to: nil)
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
          let event = try #require(
            NSEvent.mouseEvent(
              with: type, location: point, modifierFlags: [],
              timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil,
              eventNumber: 1, clickCount: 1, pressure: 1))
          window.sendEvent(event)
        }
        for _ in 0..<50 where window.attachedSheet == nil { try await Task.sleep(for: .milliseconds(50)) }
        let prompt = try #require(window.attachedSheet?.contentView)
        let response = try #require(findButton(titled: action, in: prompt))
        response.performClick(nil)
        for _ in 0..<50 where window.attachedSheet != nil { try await Task.sleep(for: .milliseconds(50)) }
        #expect(window.attachedSheet == nil)
        if action == cancel {
          #expect(store.memoryEditingKey == entry.key)
          #expect(store.memoryContentDraft == "The text I want to keep.")
        } else {
          #expect(store.memoryEditingKey == nil)
          #expect(store.memoryKeyDraft.isEmpty && store.memoryContentDraft.isEmpty)
        }
      }
    }

    private func findButton(titled title: String, in view: NSView) -> NSButton? {
      if let button = view as? NSButton, button.title == title { return button }
      for child in view.subviews {
        if let button = findButton(titled: title, in: child) { return button }
      }
      return nil
    }
  }
#endif
