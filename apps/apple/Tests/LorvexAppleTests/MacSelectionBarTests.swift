#if os(macOS)
  import AppKit
  import SwiftUI
  import Testing
  @testable import LorvexApple
  @testable import LorvexCore

  @MainActor
  struct MacSelectionBarTests {
    @Test func onlyWholeSelectionActionsArePromoted() async throws {
      let core = try makeInMemoryCore()
      let list = try await core.createList(name: "Print", description: nil)
      let first = try await core.createTask(.init(title: "Read", listID: list.id))
      var second = try await core.createTask(.init(title: "Annotate", listID: list.id))
      let store = AppStore(core: core)
      await store.refresh()
      let lists = try #require(store.lists?.lists)
      let open = TaskBatchChoices(tasks: [first, second], lists: lists)
      #expect(open.allActive && !open.allResolved)
      #expect(open.destinations.map(\.id) == [LorvexListNaming.inboxID])
      second.status = .completed
      second.listID = nil
      let mixed = TaskBatchChoices(tasks: [first, second], lists: lists)
      #expect(mixed.active && mixed.resolved)
      #expect(!mixed.allActive && !mixed.allResolved)
      #expect(Set(mixed.destinations.map(\.id)) == [list.id, LorvexListNaming.inboxID])
      var cancelled = first
      cancelled.status = .cancelled
      let closed = TaskBatchChoices(tasks: [cancelled, second], lists: lists)
      #expect(closed.allResolved && !closed.active && !closed.canPark)
      let none = TaskBatchChoices(tasks: [], lists: lists)
      #expect(!none.allResolved && !none.allActive && none.destinations.isEmpty)
    }

    private func clickClear(in panel: NSPanel, host: NSView) throws {
      let point = host.convert(
        NSPoint(x: host.bounds.width - WorkspaceTaskColumns.edge - 12, y: host.bounds.midY), to: nil)
      for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
        let event = try #require(
          NSEvent.mouseEvent(
            with: type, location: point, modifierFlags: [],
            timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: panel.windowNumber, context: nil,
            eventNumber: 1, clickCount: 1, pressure: 1))
        panel.sendEvent(event)
      }
    }

    @Test func clearOnlyDeselectsAndKeepsTheRowsInPlace() async throws {
      let core = try makeInMemoryCore()
      let first = try await core.createTask(.init(title: "Review the draft"))
      let second = try await core.createTask(.init(title: "Print the agenda"))
      let store = AppStore(core: core)
      _ = try await core.createList(name: "Planning", description: nil)
      await store.refresh()
      for width: CGFloat in [380, 540, 900] {
        store.taskWorkspacePriorityFilter = width == 380 ? first.priority : nil
        await store.loadTaskWorkspace()
        let header = TasksWorkspaceHeader(
          store: store, title: width == 540 ? "A long name for the planning list" : "All Tasks",
          subtitle: width == 540 ? "Reference material" : "", icon: "checklist", iconTint: nil
        )
        let host = NSHostingView(
          rootView: header.frame(width: width).fixedSize(horizontal: false, vertical: true).background(
            Color(nsColor: .windowBackgroundColor)))
        let initial = host.fittingSize
        let panel = NSPanel(
          contentRect: NSRect(origin: CGPoint(x: -20000, y: -20000), size: host.fittingSize),
          styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.appearance = NSAppearance(named: width == 540 ? .darkAqua : .aqua)
        panel.contentView = host
        panel.orderBack(nil)
        defer { panel.orderOut(nil); panel.contentView = nil }
        store.setTaskWorkspaceSelection([first.id, second.id])
        try #require(store.taskWorkspaceSelectedTasks.count == 2)
        try await Task.sleep(for: .milliseconds(200))
        #expect(host.fittingSize == initial)
        if let dir = ProcessInfo.processInfo.environment["LORVEX_TEST_TASK_ROW_CAPTURES"] {
          let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
          host.cacheDisplay(in: host.bounds, to: bitmap)
          let png = try #require(bitmap.representation(using: .png, properties: [:]))
          try png.write(to: URL(fileURLWithPath: dir).appendingPathComponent("batch-\(Int(width)).png"))
        }
        try clickClear(in: panel, host: host)
        try await Task.sleep(for: .milliseconds(80))
        #expect(store.taskWorkspaceSelectionCount == 0, "Width \(width)")
        #expect(store.pendingRecurringBatchCancel == nil)
        if width == 380 { #expect(store.taskWorkspacePriorityFilter == first.priority) }
        #expect(store.taskWorkspaceOpenTasks.count == 2)
        #expect(host.fittingSize == initial)
      }
    }
  }
#endif
