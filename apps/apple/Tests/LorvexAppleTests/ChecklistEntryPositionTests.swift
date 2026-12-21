#if os(macOS)
  import AppKit
  import LorvexCore
  import SwiftUI
  import Testing

  @testable import LorvexApple

  @MainActor
  @Test("Saving the first step leaves the insertion point ready for the next step")
  func checklistEntryStaysPut() async throws {
    let core = try makeInMemoryCore()
    let task = try await core.createTask(TaskCreateDraft(title: "Renew the car registration", notes: "Bring the maps"))
    let store = AppStore(
      core: core, taskSearchIndexer: NoopTaskSearchIndexer(),
      widgetSnapshotPublisher: NoopWidgetSnapshotPublisher())
    await store.refresh()
    store.selectTaskFromList(task.id)
    await store.loadSelectedTaskDetail()
    store[checklistInput: task.id] = "Charge the camera"
    let host = NSHostingView(rootView: TaskDetailView(store: store).frame(width: 320, height: 590))
    let window = NSPanel(
      contentRect: NSRect(x: -16000, y: -16000, width: 320, height: 590),
      styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    window.contentView = host
    window.orderBack(nil)
    defer { window.orderOut(nil); window.contentView = nil }

    func input(_ text: String, in view: NSView) -> NSTextField? {
      if let field = view as? NSTextField, field.stringValue == text { return field }
      for child in view.subviews {
        if let field = input(text, in: child) { return field }
      }
      return nil
    }
    try await Task.sleep(for: .milliseconds(200))
    host.layoutSubtreeIfNeeded()
    let title = try #require(input(task.title, in: host))
    let field = try #require(input("Charge the camera", in: host))
    try #require(window.makeFirstResponder(field))
    // Compare the focused field in both states. AppKit can finish laying out
    // the editor after makeFirstResponder returns, especially on a busy Mac.
    let scroll = try #require(title.enclosingScrollView)
    try await Task.sleep(for: .milliseconds(150))
    host.layoutSubtreeIfNeeded()
    let width = title.frame.width
    let y = field.convert(field.bounds, to: host).midY
    let editor = try #require(field.currentEditor())
    let key = try #require(
      NSEvent.keyEvent(
        with: .keyDown, location: .zero, modifierFlags: [],
        timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil,
        characters: "\r", charactersIgnoringModifiers: "\r", isARepeat: false, keyCode: 36))
    window.sendEvent(key)
    for _ in 0..<60 {
      if store.selectedTask?.checklistItems.isEmpty == false { break }
      try await Task.sleep(for: .milliseconds(25))
    }
    let item = try #require(store.selectedTask?.checklistItems.first)
    #expect(item.text == "Charge the camera")
    try await Task.sleep(for: .milliseconds(350))
    #expect(field.currentEditor() === editor)
    host.layoutSubtreeIfNeeded()
    let savedWidth = title.frame.width
    #expect(
      abs(savedWidth - width) < 1,
      "Title width changed from \(width) to \(savedWidth), scroller \(scroll.scrollerStyle), preferred \(NSScroller.preferredScrollerStyle)"
    )
    #expect(abs(field.convert(field.bounds, to: host).midY - y) < 1)
    #expect(store[checklistInput: task.id].isEmpty)
    await store.removeChecklistItem(item)
    try await Task.sleep(for: .milliseconds(350))
    host.layoutSubtreeIfNeeded()
    #expect(store.selectedTask?.checklistItems.isEmpty == true)
    #expect(abs(title.frame.width - width) < 1)
    #expect(abs(field.convert(field.bounds, to: host).midY - y) < 1)
  }
#endif
