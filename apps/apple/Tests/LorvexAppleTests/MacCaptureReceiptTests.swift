import AppKit
import LorvexCore
import SwiftUI
import Testing
@testable import LorvexApple

@MainActor
struct MacCaptureReceiptTests {
  @Test("A line filed elsewhere can be opened without leaving Today")
  func offscreen() async throws {
    let store = AppStore(core: try await makeSeededInMemoryCore())
    await store.refresh()
    store.selection = .today
    let original = store.selectedTaskID
    let list = try #require(store.orderedLists.first { !$0.isInbox })
    let hash = list.name.filter { $0.isLetter || $0.isNumber }
    let draft = store.inlineDraft(for: .today)
    // Publishing to other surfaces can outlast the receipt on a busy Mac.
    draft.receiptLifetime = nil
    draft.title = "Pick up samples tomorrow #\(hash)"
    let write = try #require(
      draft.submit { line in
        await store.createInlineTask(
          line.text, destination: .today, keepOriginalTitle: line.keepOriginal, corrections: line.corrections)
      })
    await write.value
    let receipt = try #require(draft.receipt)
    #expect(receipt.task.title == "Pick up samples")
    #expect(receipt.task.listID == list.id)
    #expect(receipt.listName == list.displayName)
    #expect(store.selectedTaskID == original)
    #expect(store.inlineDraft(for: .inbox).receipt == nil)
    #expect(store.toastMessage == nil)
    #expect(!store.todayOrderedTasks.contains { $0.id == receipt.task.id })
    store.inspectRelatedTask(receipt.task)
    #expect(store.selectedTask?.id == receipt.task.id)
    #expect(store.todaySelectedTaskIDs.isEmpty)
    #expect(store.selection == .today)
  }

  @Test("Opening a receipt from a detached list keeps the main draft and the next capture intact")
  func detachedList() async throws {
    let parent = AppStore(core: try await makeSeededInMemoryCore())
    await parent.refresh()
    let main = try #require(parent.today.tasks.first)
    parent.selectOnlyTodayTask(main.id)
    parent.taskDetailTitle = "Leave this edit alone"
    let list = try #require(parent.orderedLists.first { !$0.isInbox })
    let window = parent.makeDetachedWindowStore()
    await window.loadDetachedListWindow(listID: list.id)
    let destination = InlineCaptureDestination.list(list.id)
    let draft = window.inlineDraft(for: destination)
    draft.receiptLifetime = nil
    #expect(await window.createInlineTask("Pick up copies", destination: destination))
    let receipt = try #require(draft.receipt)
    #expect(receipt.listName == list.displayName)
    let editor = TaskEditorSheet.Selection(id: receipt.task.id, from: window, undoManager: nil)
    draft.title = "The next task"
    await editor.store.loadDetachedTaskWindow(taskID: editor.id)
    #expect(editor.store.selectedTask?.title == "Pick up copies")
    editor.store.taskDetailTitle = "Pick up the signed copies"
    editor.store.selectedTaskID = nil
    await editor.store.waitForLeftBehindDraftWrites()
    await window.loadSelectedListDetailForUI()
    #expect(window.selectedListTasks.first { $0.id == receipt.task.id }?.title == "Pick up the signed copies")
    #expect(draft.title == "The next task")
    #expect(parent.selectedTaskID == main.id)
    #expect(parent.taskDetailTitle == "Leave this edit alone")
  }

  @Test("The confirmation expires even when its row is not on screen")
  func automaticExpiry() async throws {
    let task = try await makeInMemoryCore().createTask(title: "Return the keys", notes: "")
    let draft = InlineCaptureDraft()
    #expect(draft.receiptLifetime == .seconds(7))
    draft.receiptLifetime = .zero
    draft.confirm(task, listName: "Inbox", for: draft.beginCapture())
    #expect(draft.receipt?.task.id == task.id)
    #expect(try await waitForUIState { draft.receipt == nil })
  }

  @Test("A superseded save or expiry cannot replace a new line or its confirmation")
  func overlappingWrites() async throws {
    let task = try await makeInMemoryCore().createTask(title: "Return the keys", notes: "")
    let draft = InlineCaptureDraft()
    let first = draft.beginCapture()
    draft.title = "Leave a note"
    draft.title = ""
    draft.confirm(task, listName: "Inbox", for: first)
    #expect(draft.receipt == nil)
    let second = draft.beginCapture()
    let third = draft.beginCapture()
    draft.confirm(task, listName: "Work", for: third)
    draft.confirm(task, listName: "Old", for: second)
    draft.expireReceipt(second)
    #expect(draft.receipt?.listName == "Work")
    draft.expireReceipt(third)
    #expect(draft.receipt == nil)
    draft.confirm(task, listName: "Inbox", for: draft.beginCapture())
    draft.title = "Next"
    #expect(draft.receipt == nil)
  }

  @Test("A long destination leaves the editor usable without moving the list")
  func receiptLayout() async throws {
    let store = AppStore(core: try await makeSeededInMemoryCore())
    let task = try await store.core.createTask(title: "Call the caterer", notes: "")
    for width: CGFloat in [304, 610] {
      let draft = InlineCaptureDraft()
      let row = QuickAddRow(
        draft: draft, placeholder: "Add a task", openTask: store.inspectRelatedTask,
        store: store
      ) { _ in true }
      let content = row.frame(width: width).fixedSize(horizontal: false, vertical: true)
        .padding(12).background(Color(nsColor: .windowBackgroundColor))
      let host = NSHostingView(rootView: content)
      let panel = NSPanel(
        contentRect: NSRect(origin: CGPoint(x: -19000, y: -19000), size: host.fittingSize),
        styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
      panel.contentView = host
      defer { panel.contentView = nil }
      let height = host.fittingSize.height
      let captures = ProcessInfo.processInfo.environment["LORVEX_RECEIPT_CAPTURES"] != nil
      if captures { panel.orderBack(nil) }
      defer { if captures { panel.orderOut(nil) } }
      for name in ["Inbox", "International communications and community events · 每周例会"] {
        draft.confirm(task, listName: name, for: draft.beginCapture())
        host.layoutSubtreeIfNeeded()
        #expect(abs(height - host.fittingSize.height) < 1)
        let field = try #require(editor(in: host))
        #expect(field.frame.width >= 96)
        guard captures else { continue }
        let kind = name == "Inbox" ? "inbox" : "long"
        for appearance in [NSAppearance.Name.aqua, .darkAqua] {
          panel.appearance = NSAppearance(named: appearance)
          try await Task.sleep(for: .milliseconds(60))
          let mode = appearance == .aqua ? "light" : "dark"
          try capture(host, name: "\(kind)-\(Int(width))-\(mode)")
        }
      }
    }
  }

  private func editor(in view: NSView) -> NSTextField? {
    if let field = view as? NSTextField, field.isEditable { return field }
    for child in view.subviews {
      if let field = editor(in: child) { return field }
    }
    return nil
  }

  private func capture(_ host: NSView, name: String) throws {
    guard let path = ProcessInfo.processInfo.environment["LORVEX_RECEIPT_CAPTURES"] else { return }
    let directory = URL(fileURLWithPath: path, isDirectory: true)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
    host.cacheDisplay(in: host.bounds, to: bitmap)
    let data = try #require(bitmap.representation(using: .png, properties: [:]))
    try data.write(to: directory.appendingPathComponent("\(name).png"))
  }

  @Test(.enabled(if: ProcessInfo.processInfo.environment["LORVEX_TEST_QUICK_ADD_RETURN"] == "1"))
  func returnAndReopen() async throws {
    let store = AppStore(core: try await makeSeededInMemoryCore())
    await store.refresh()
    store.selection = .tasks
    store.setTaskWorkspaceListScope(nil)
    let draft = store.inlineDraft(for: .inbox)
    draft.title = "Book the venue tomorrow"
    store.requestQuickAddFocus()
    let row = TasksView(store: store).quickAddRow
    let host = NSHostingView(rootView: row.environment(MainWindowLayout()))
    let panel = CaptureTestPanel(
      contentRect: NSRect(x: -19000, y: -19000, width: 540, height: 128),
      styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    panel.contentView = host
    panel.orderBack(nil)
    defer { panel.orderOut(nil); panel.contentView = nil }
    try await Task.sleep(for: .milliseconds(350))
    let field = try #require(editor(in: host))
    let key = try #require(
      NSEvent.keyEvent(
        with: .keyDown, location: .zero, modifierFlags: [],
        timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: panel.windowNumber, context: nil,
        characters: "\r", charactersIgnoringModifiers: "\r", isARepeat: false, keyCode: 36))
    try #require(field.currentEditor() != nil)
    let initial = store.selectedTaskID
    panel.sendEvent(key)
    for _ in 0..<150 {
      if draft.receipt != nil { break }
      try await Task.sleep(for: .milliseconds(20))
    }
    let receipt = try #require(draft.receipt)
    #expect(receipt.task.title == "Book the venue")
    #expect(store.selectedTaskID == initial)
    try await Task.sleep(for: .milliseconds(200))
    try #require(field.currentEditor() != nil)
    #expect(draft.title.isEmpty)
    try capture(host, name: "after-return")
    // Hit the trailing action, well away from the text field. Send both
    // events to this offscreen panel without moving the system pointer.
    let x = host.userInterfaceLayoutDirection == .rightToLeft ? 30 : host.bounds.maxX - 30
    let point = host.convert(CGPoint(x: x, y: host.bounds.midY), to: nil)
    for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
      let event = try #require(
        NSEvent.mouseEvent(
          with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
          windowNumber: panel.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1))
      panel.sendEvent(event)
    }
    try await Task.sleep(for: .milliseconds(150))
    #expect(store.selectedTask?.id == receipt.task.id)
    #expect(store.isMainInspectorOpen)
    #expect(draft.receipt == nil)
  }
}

@MainActor
private final class CaptureTestPanel: NSPanel {
  override var isKeyWindow: Bool { true }
  override var canBecomeKey: Bool { true }
}
