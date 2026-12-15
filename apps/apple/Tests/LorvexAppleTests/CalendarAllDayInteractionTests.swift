#if os(macOS)
  import AppKit
  import LorvexCore
  import SwiftUI
  import Testing
  @testable import LorvexApple

  /// Deliver pointer events to a private window, never to the desktop.
  @MainActor
  struct CalendarAllDayInteractionTests {
    // A background window would otherwise consume the first mouse-down
    // for activation before SwiftUI can begin its drag.
    private final class Host<Content: View>: NSHostingView<Content> {
      override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    }

    private final class Fixture {
      var opened = false
    }

    // Mirror the workspace's persisted setting, including the projected binding.
    private struct TestWorkspace: View {
      @AppStorage("calendar.workspace.allDayRows") var rows = CalendarAllDayRows.defaultRows
      let store: AppStore
      let day: Date
      let tasks: [LorvexTask]
      let fixture: Fixture
      var body: some View {
        CalendarWeekGridView(
          store: store, weekStart: day, selectEvent: { _ in fixture.opened = true },
          openTask: { _ in fixture.opened = true }, createAt: { _, _, _ in fixture.opened = true },
          tasks: tasks, allDayRows: $rows)
      }
    }

    @Test func overflowFitsShortListsAndBoundsBusyDays() throws {
      let event = CalendarTimelineEvent(
        id: "event", title: "Community workshop", source: "local", editable: true,
        startDate: "2026-12-15", startTime: nil, endDate: nil, endTime: nil, allDay: true,
        location: nil, color: nil, eventType: "event", timezone: nil, isRecurring: false)
      let tasks = (1...32).map {
        LorvexTask(
          id: "test-\($0)", title: "Agenda item \($0)", notes: "", priority: .p3, status: .open,
          dueDate: nil, plannedDate: nil, estimatedMinutes: nil, tags: [])
      }
      func overflow(_ items: [LorvexTask]) -> some View {
        CalendarAllDayOverflow(
          date: "Tuesday, December 15, 2026", events: [event], tasks: items,
          selectEvent: { _ in }, openTask: { _ in })
      }
      func height(_ items: [LorvexTask]) -> CGFloat {
        NSHostingController(rootView: overflow(items))
          .sizeThatFits(in: CGSize(width: 300, height: 2_000)).height
      }
      var sample = Array(tasks.prefix(2))
      let short = height(sample)
      sample[0].title =
        "Send the updated schedule to the volunteers who signed up for the afternoon shift"
      sample[1].title = "Book the meeting room"
      sample[1].status = .completed
      let wrapped = height(sample)
      let busy = height(tasks)
      #expect(short > 80 && short < 180)
      #expect(wrapped > short)
      #expect(busy > wrapped && busy < 400)
      #expect(height(Array(tasks.prefix(20))) == busy)
      for (name, items) in [("overflow", sample), ("many", sample + tasks.dropFirst(2))] {
        let host = NSHostingView(
          rootView: overflow(items).background(Color(nsColor: .windowBackgroundColor)))
        host.appearance = NSAppearance(
          named: ProcessInfo.processInfo.environment["LORVEX_STRIP_DARK"] == "1"
            ? .darkAqua : .aqua)
        // AppKit gives a detached scroll document zero height. Attach
        // it before measuring how far an actual list can travel.
        let window = NSWindow(
          contentRect: NSRect(x: 0, y: 0, width: 300, height: height(items)),
          styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)) - 1)
        window.contentView = host
        window.orderBack(nil)
        defer { window.close() }
        host.layoutSubtreeIfNeeded()
        let scroll = try #require(scrollView(in: host))
        let document = try #require(scroll.documentView)
        let clip = scroll.contentView
        let distance = document.bounds.height - clip.bounds.height
        if let path = ProcessInfo.processInfo.environment["LORVEX_STRIP_CAPTURES"] {
          try capture(host, name, path)
        }
        if items.count == sample.count {
          #expect(abs(distance) <= 1)
        } else {
          try #require(distance > 500)
          clip.scroll(to: NSPoint(x: 0, y: distance))
          scroll.reflectScrolledClipView(clip)
          window.displayIfNeeded()
          host.layoutSubtreeIfNeeded()
          #expect(abs(clip.bounds.maxY - document.bounds.maxY) < 1)
          if let path = ProcessInfo.processInfo.environment["LORVEX_STRIP_CAPTURES"] {
            try capture(host, "bottom", path)
          }
        }
      }
    }

    private func scrollView(in node: NSView) -> NSScrollView? {
      if let scroll = node as? NSScrollView { return scroll }
      for child in node.subviews {
        if let scroll = scrollView(in: child) { return scroll }
      }
      return nil
    }

    private func capture(_ host: NSView, _ name: String, _ path: String) throws {
      let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
      host.cacheDisplay(in: host.bounds, to: bitmap)
      let png = try #require(bitmap.representation(using: .png, properties: [:]))
      try png.write(to: URL(fileURLWithPath: path).appending(path: name + ".png"))
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["LORVEX_TEST_CALENDAR_STRIP"] == "1"))
    func resizeTheRenderedStrip() async throws {
      let fixture = Fixture()
      let suite = "com.lorvex.tests.calendarStrip.\(UUID().uuidString)"
      let defaults = try #require(UserDefaults(suiteName: suite))
      defer { defaults.removePersistentDomain(forName: suite) }
      let store = AppStore(core: try await makeSeededInMemoryCore(), defaults: defaults)
      let calendar = Calendar.current
      let day = calendar.startOfDay(for: Date())
      let planned = try #require(
        PlannedDayBridge.storageDate(forLogicalDay: AppStore.ymdFormatter.string(from: day)))
      let tasks = (1...10).map {
        LorvexTask(
          id: "test-\($0)", title: "Agenda item \($0)", notes: "", priority: .p3, status: .open,
          dueDate: nil, plannedDate: planned, estimatedMinutes: nil, tags: [])
      }
      let grid = TestWorkspace(store: store, day: day, tasks: tasks, fixture: fixture)
        .defaultAppStorage(defaults)
      var storedRows: Int {
        defaults.object(forKey: "calendar.workspace.allDayRows") as? Int
          ?? CalendarAllDayRows.defaultRows
      }
      let host = Host(rootView: grid.background(Color(nsColor: .windowBackgroundColor)))
      let frame = NSRect(
        origin: NSScreen.main?.visibleFrame.origin ?? .zero, size: NSSize(width: 940, height: 620))
      let window = NSWindow(
        contentRect: frame, styleMask: [.titled, .resizable], backing: .buffered, defer: false)
      window.isReleasedWhenClosed = false
      window.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)) - 1)
      window.contentView = host
      window.appearance = NSAppearance(
        named: ProcessInfo.processInfo.environment["LORVEX_STRIP_DARK"] == "1" ? .darkAqua : .aqua)
      window.orderBack(nil)
      defer { window.close() }
      try await Task.sleep(for: .milliseconds(700))

      let scroll = try #require(scrollView(in: host))
      func edge() -> CGPoint {
        let rect = scroll.convert(scroll.bounds, to: nil)
        return CGPoint(x: rect.midX, y: rect.maxY + 0.5)
      }
      func send(_ type: NSEvent.EventType, _ point: CGPoint, clicks: Int = 1) async throws {
        let event = try #require(
          NSEvent.mouseEvent(
            with: type, location: point, modifierFlags: [],
            timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: window.windowNumber, context: nil, eventNumber: 1, clickCount: clicks,
            pressure: 1))
        window.sendEvent(event)
        try await Task.sleep(for: .milliseconds(45))
      }
      func snapshot(_ name: String) throws {
        print("strip:", name, storedRows, edge())
        guard let path = ProcessInfo.processInfo.environment["LORVEX_STRIP_CAPTURES"] else {
          return
        }
        try capture(host, name, path)
      }

      let start = edge()
      try snapshot("start")
      try await send(.leftMouseDown, start)
      for offset in [6, 15, 32, 49, 60] {
        try await send(.leftMouseDragged, CGPoint(x: start.x, y: start.y - CGFloat(offset)))
        try snapshot("drag-\(offset)")
      }
      try await send(.leftMouseUp, CGPoint(x: start.x, y: start.y - 60))
      try await Task.sleep(for: .milliseconds(300))
      try snapshot("expanded")
      #expect(storedRows == 6)
      #expect(abs(start.y - edge().y - 60) < 4)
      let expanded = edge()
      for count in 1...2 {
        try await send(.leftMouseDown, expanded, clicks: count)
        try await send(.leftMouseUp, expanded, clicks: count)
      }
      try await Task.sleep(for: .milliseconds(400))
      try snapshot("reset")
      #expect(storedRows == 3)
      #expect(edge() == start)
      #expect(!fixture.opened)
    }
  }
#endif
