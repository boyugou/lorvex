#if os(macOS)
  import AppKit
  import SwiftUI
  import Testing
  @testable import LorvexApple
  @testable import LorvexCore

  @MainActor
  struct TaskSearchPositionTests {
    @Test(.enabled(if: ProcessInfo.processInfo.environment["LORVEX_TASK_CONTINUITY"] == "1"))
    func browsingAndSearchingUseIndependentPositions() async throws {
      let core = try makeInMemoryCore()
      let list = try await core.createList(name: "Studio", description: nil)
      for i in 0..<120 {
        let word =
          i.isMultiple(of: 3)
          ? String(repeating: "Morning planning meeting for the laboratory ", count: 3) : "Evening"
        _ = try await core.createTask(
          .init(
            title: "\(word) schedule \(i)", listID: list.id,
            estimatedMinutes: i.isMultiple(of: 4) ? nil : 25, tags: i.isMultiple(of: 3) ? ["tag"] : []))
      }
      for mode in ["folded", "expanded", "scope", "table"] {
        let suite = "com.lorvex.tests.position.\(UUID().uuidString)"
        let prefs = try #require(UserDefaults(suiteName: suite))
        defer { prefs.removePersistentDomain(forName: suite) }
        prefs.set(mode == "expanded", forKey: "tasks.workspace.showOpenBacklog")
        prefs.set(mode == "table", forKey: "tasks.workspace.isTableMode")
        let store = AppStore(core: core, widgetSnapshotPublisher: NoopWidgetSnapshotPublisher(), defaults: prefs)
        if mode == "scope" { store.setTaskWorkspaceListScope(list.id) }
        await store.loadTaskWorkspace()
        let host = NSHostingView(rootView: TasksView(store: store).defaultAppStorage(prefs))
        let panel = NSPanel(
          contentRect: NSRect(x: -20000, y: -20000, width: 900, height: 434),
          styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.contentView = host
        panel.orderBack(nil)
        defer { panel.orderOut(nil); panel.contentView = nil }
        try #require(!NSScreen.screens.contains { $0.frame.intersects(panel.frame) })
        func area(_ view: NSView) -> NSScrollView? {
          if let scroll = view as? NSScrollView, scroll.bounds.height > 120 { return scroll }
          for child in view.subviews {
            if let scroll = area(child) { return scroll }
          }
          return nil
        }
        // The lazy stack may refine its height estimate. Compare the title
        // strip on screen rather than relying on a particular scroll offset.
        func titles(_ stage: String, dy: CGFloat = 0) throws -> Data {
          let rect = CGRect(x: 45, y: 190 + dy, width: 380, height: 160)
          let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: rect))
          host.cacheDisplay(in: rect, to: bitmap)
          let png = try #require(bitmap.representation(using: .png, properties: [:]))
          if let dir = ProcessInfo.processInfo.environment["LORVEX_TEST_TASK_ROW_CAPTURES"] {
            try png.write(to: URL(fileURLWithPath: dir).appendingPathComponent("\(mode)-\(stage).png"))
          }
          return png
        }
        func position(_ name: String, to offset: CGFloat? = nil, pause: Int = 540) async throws -> CGFloat {
          if let offset {
            let scroll = try #require(area(host))
            let clip = scroll.contentView
            clip.scroll(to: NSPoint(x: 0, y: offset))
            scroll.reflectScrolledClipView(clip)
            panel.displayIfNeeded()
          }
          try await Task.sleep(for: .milliseconds(pause))
          let scroll = try #require(area(host))
          let y = scroll.contentView.bounds.minY
          print(
            "[POSITION] \(mode) \(name) y=\(y) height=\(scroll.documentView?.bounds.height ?? 0) rows=\(store.taskWorkspaceOpenTasks.count)"
          )
          return y
        }
        let top = try await position("initial")
        let original = try await position("scrolled", to: mode == "folded" ? 110 : 2315, pause: 200)
        #expect(original > 60)
        func columnWidths() throws -> [CGFloat] {
          let table = try #require(area(host)?.documentView as? NSTableView)
          return table.tableColumns.map(\.width)
        }
        let originalWidths = mode == "table" ? try columnWidths() : nil
        let initial = try titles("scrolled")
        store.searchText = "schedule"
        _ = try await position("typing", pause: 85)
        #expect(store.taskWorkspaceResultQuery == "")
        let typing = try titles("typing")
        #expect(initial == typing)
        let first = try await position("results")
        #expect(store.taskWorkspaceResultQuery == "schedule")
        #expect(first == top)
        _ = try await position("result-scroll", to: 496, pause: 150)
        store.searchText = "evening"
        let second = try await position("changed")
        #expect(store.taskWorkspaceResultQuery == "evening")
        #expect(second == top)
        _ = try await position("result-scroll", to: 330, pause: 150)
        let hits = try titles("results")
        await store.loadTaskWorkspace()
        _ = try await position("reloaded", pause: 180)
        let refreshed = try titles("reloaded")
        #expect(hits == refreshed)
        store.searchText = "uniquely-missing"
        _ = try await position("empty")
        #expect(store.taskWorkspaceAllTasks.isEmpty)
        store.searchText = ""
        _ = try await position("restored")
        #expect(store.taskWorkspaceResultQuery == "")
        let cleared = try titles("restored")
        if mode == "scope", initial != cleared {
          // The single list restores via a fractional scrollTo anchor.
          // Allow one physical pixel of snapping, with the entire strip
          // still required to match byte for byte at the same instant.
          let pixel = 1 / panel.backingScaleFactor
          let above = try titles("restored-above", dy: -pixel)
          let below = try titles("restored-below", dy: pixel)
          #expect(initial == above || initial == below)
        } else {
          #expect(initial == cleared)
        }
        if let originalWidths {
          let restoredWidths = try columnWidths()
          #expect(originalWidths == restoredWidths)
        }
      }
    }
  }
#endif
