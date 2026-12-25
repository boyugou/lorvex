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
      var selectedEvents: [String] = []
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
          store: store, weekStart: day, selectEvent: { fixture.selectedEvents.append($0.id) },
          openTask: { _ in fixture.opened = true }, createAt: { _, _, _ in fixture.opened = true },
          tasks: tasks, allDayRows: $rows)
      }
    }

    @Test func dayAgendaMixesOverlappingTasksAndEventsAndOpensReadOnlyCalendars() async throws {
      let day = "2026-12-16"
      let date = try #require(PlannedDayBridge.storageDate(forLogicalDay: day))
      let meeting = CalendarTimelineEvent(
        id: "meeting", title: "Quarterly planning workshop with the community partners",
        source: "external", editable: false, startDate: day, startTime: "10:00",
        endDate: day, endTime: "11:00", allDay: false, location: nil, color: nil,
        eventType: "event", timezone: nil, isRecurring: false)
      let event = CalendarGridTimedBlock(
        event: meeting, startMin: 600, endMin: 660, lane: 3, laneCount: 5, id: "workshop")
      let task = LorvexTask(
        id: "first", title: "Draft the team offsite agenda", notes: "",
        priority: .p2, status: .open, dueDate: nil, plannedDate: date, plannedTime: 585..<645,
        estimatedMinutes: nil, tags: [])
      let earlier = CalendarGridTaskBlock(
        task: task, startMin: 585, endMin: 645, lane: 1, laneCount: 5, id: "draft")
      var next = LorvexTask(
        id: "second", title: "Review the brief with the design team", notes: "",
        priority: .p2, status: .open, dueDate: nil, plannedDate: date, plannedTime: 600..<690,
        estimatedMinutes: nil, tags: [])
      next.delegation = .init(state: .assistant)
      let later = CalendarGridTaskBlock(
        task: next, startMin: 600, endMin: 690, lane: 4, laneCount: 5, id: "review")
      let note = LorvexTask(
        id: "note", title: "Reserve the meeting room", notes: "",
        priority: .p2, status: .completed, dueDate: date, estimatedMinutes: nil, tags: [])
      let column = CalendarGridDay(
        date: date, dayKey: day, timedBlocks: [event],
        allDayEvents: [], scheduledTasks: [note], taskBlocks: [later, earlier])
      let rows = CalendarDayAgenda.weekRows(column)
      #expect(rows.map(\.id) == ["timed#first", "event#workshop", "timed#second", "task#note"])
      #expect(
        rows.map(\.time) == [
          lorvexClockRangeLabel(startMinutes: 585, endMinutes: 645),
          event.rangeLabel, lorvexClockRangeLabel(startMinutes: 600, endMinutes: 690), nil,
        ])
      let hidden = CalendarDayAgenda.timedRows(day: day, events: [event], tasks: [later])
      #expect(hidden.map(\.id) == ["event#workshop", "timed#second"])
      var opened: [String] = []
      func agenda(_ list: [CalendarDayAgenda.Row]) -> some View {
        CalendarDayAgenda(
          date: "Wednesday, December 16, 2026", rows: list,
          selectEvent: { opened.append($0.id) }, openTask: { opened.append($0.id) })
      }
      func height(_ list: [CalendarDayAgenda.Row]) -> CGFloat {
        NSHostingController(rootView: agenda(list))
          .sizeThatFits(in: CGSize(width: 332, height: 2_000)).height
      }
      var crowded = rows
      for id in 1...30 {
        let item = LorvexTask(
          id: "extra-\(id)", title: "Planning notes \(id)", notes: "",
          priority: .p2, status: .open, dueDate: date, estimatedMinutes: nil, tags: [])
        crowded.append(.init(.task(item), day: day))
      }
      #expect(height(hidden) < height(rows))
      #expect(height(crowded) > height(rows) && height(crowded) < 440)
      for (name, items) in [("day", rows), ("hidden", hidden), ("crowded", crowded)] {
        let host = Host(rootView: agenda(items).background(Color(nsColor: .windowBackgroundColor)))
        let window = NSWindow(
          contentRect: NSRect(x: 0, y: 0, width: 332, height: height(items)),
          styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)) - 1)
        window.contentView = host
        window.appearance = NSAppearance(
          named: ProcessInfo.processInfo.environment["LORVEX_STRIP_DARK"] == "1" ? .darkAqua : .aqua)
        window.orderBack(nil)
        defer { window.close() }
        host.layoutSubtreeIfNeeded()
        let scroll = try #require(scrollView(in: host))
        let document = try #require(scroll.documentView)
        if let path = ProcessInfo.processInfo.environment["LORVEX_STRIP_CAPTURES"] {
          try capture(host, name, path)
        }
        if name == "crowded" {
          #expect(document.bounds.height - scroll.contentView.bounds.height > 500)
        }
        guard name == "hidden" else { continue }
        let rect = scroll.convert(scroll.bounds, to: nil)
        for y in [rect.maxY - 20, rect.minY + 20] {
          for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            let click = try #require(
              NSEvent.mouseEvent(
                with: type, location: CGPoint(x: rect.midX, y: y), modifierFlags: [],
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                context: nil, eventNumber: 1, clickCount: 1, pressure: 1))
            window.sendEvent(click)
            try await Task.sleep(for: .milliseconds(35))
          }
        }
        #expect(opened == ["meeting", "second"])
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

    @Test("A long task keeps the completion target with its label and inside its own interval")
    func scrolledTaskLabel() async throws {
      var completions = 0
      var nextBlock = 0
      let grid = LorvexScrollView {
        VStack(spacing: 0) {
          LorvexCalendarBlockText(title: "Prepare the proposal", time: "09:00") {
            Button {
              completions += 1
            } label: {
              Image(systemName: "circle").frame(width: 18, height: 18).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
          }
          .lorvexCalendarScrollingLabel(blockHeight: 240)
          .frame(width: 220, height: 240, alignment: .topLeading)
          .clipped()
          .background(Color.blue.opacity(0.12))
          Color.gray.opacity(0.2).frame(height: 240).onTapGesture { nextBlock += 1 }
        }
      }
      .frame(width: 220, height: 120)
      let host = Host(rootView: grid)
      let window = NSPanel(
        contentRect: NSRect(x: -16000, y: -16000, width: 220, height: 120),
        styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
      window.contentView = host
      window.orderBack(nil)
      defer { window.orderOut(nil); window.contentView = nil }
      host.layoutSubtreeIfNeeded()
      let scroll = try #require(scrollView(in: host))
      for distance in [0, 120, 240] {
        scroll.contentView.scroll(to: NSPoint(x: 0, y: distance))
        scroll.reflectScrolledClipView(scroll.contentView)
        try await Task.sleep(for: .milliseconds(150))
        host.layoutSubtreeIfNeeded()
        if let path = ProcessInfo.processInfo.environment["LORVEX_STRIP_CAPTURES"] {
          try capture(host, "long-task-\(distance)", path)
        }
        let frame = scroll.convert(scroll.bounds, to: nil)
        // Deliver one click in a single turn. Yielding between down and up can
        // let another window test take focus or turn the click into a long press.
        let down = ProcessInfo.processInfo.systemUptime
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
          let click = try #require(
            NSEvent.mouseEvent(
              with: type, location: CGPoint(x: frame.minX + 9, y: frame.maxY - 11), modifierFlags: [],
              timestamp: type == .leftMouseDown ? down : down + 0.04, windowNumber: window.windowNumber,
              context: nil, eventNumber: 1, clickCount: 1, pressure: 1))
          window.sendEvent(click)
        }
        let expected = distance == 0 ? 1 : 2
        let expectedNext = distance == 240 ? 1 : 0
        #expect(
          try await waitForUIState { completions == expected && nextBlock == expectedNext }, "Scrolled by \(distance)")
      }
      #expect(nextBlock == 1)
    }

    @Test("A wide day opens the occupied hour all the way across and still creates in free time")
    func wideDayHitTargets() async throws {
      let suite = "lorvex.day.\(UUID().uuidString)"
      let defaults = try #require(UserDefaults(suiteName: suite))
      defer { defaults.removePersistentDomain(forName: suite) }
      defaults.set("day", forKey: "calendar.workspace.mode")
      let core = try makeInMemoryCore()
      let day = try #require(try await core.loadToday().logicalDay)
      _ = try await core.createCalendarEvent(
        title: "Planning", startDate: day, endDate: nil, startTime: "10:00", endTime: "11:00",
        allDay: false, location: "Studio", notes: nil)
      _ = try await core.createCalendarEvent(
        title: "Critique", startDate: day, endDate: nil, startTime: "13:00", endTime: "13:30",
        allDay: false, location: "Room 12", notes: nil)
      let task = try await core.createTask(
        .init(
          title: "Write minutes", plannedDate: PlannedDayBridge.storageDate(forLogicalDay: day),
          plannedTime: 660..<720))
      let store = AppStore(core: core, defaults: defaults)
      store.today = try await core.loadToday()
      let actions = CalendarEventActions()
      let host = Host(
        rootView: CalendarWorkspaceView(store: store)
          .environment(\.mainCalendarEventActions, actions)
          .defaultAppStorage(defaults).frame(width: 1080, height: 760))
      let window = NSPanel(
        contentRect: NSRect(x: -16000, y: -16000, width: 1080, height: 760),
        styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
      window.contentView = host
      window.orderBack(nil)
      defer { window.orderOut(nil); window.contentView = nil }
      try #require(
        try await waitForUIState(timeout: .seconds(5)) {
          store.calendarTimeline?.events.contains { $0.title == "Planning" } == true && self.scrollView(in: host) != nil
        })
      let event = try #require(store.calendarTimeline?.events.first { $0.title == "Planning" })
      let scroll = try #require(scrollView(in: host))
      let hour = CalendarWeekGridMetrics.hourHeight
      scroll.contentView.scroll(to: CGPoint(x: 0, y: 8 * hour))
      scroll.reflectScrolledClipView(scroll.contentView)
      try await Task.sleep(for: .milliseconds(150))
      if let path = ProcessInfo.processInfo.environment["LORVEX_STRIP_CAPTURES"] {
        try capture(host, "wide-day", path)
      }
      func click(_ time: CGFloat) throws {
        let rect = scroll.convert(scroll.bounds, to: nil)
        let point = CGPoint(x: rect.maxX - 70, y: rect.maxY + scroll.contentView.bounds.origin.y - time * hour)
        try #require(rect.contains(point))
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
          let event = try #require(
            NSEvent.mouseEvent(
              with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
              windowNumber: window.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1))
          window.sendEvent(event)
        }
      }
      try click(10.5)
      try #require(
        try await waitForUIState(timeout: .seconds(3)) {
          store.selectedCalendarEventID == event.id || actions.activeSheet != nil
        })
      #expect(store.selectedCalendarEventID == event.id)
      #expect(actions.activeSheet == nil)
      actions.activeSheet = nil
      try click(11.5)
      try #require(
        try await waitForUIState(timeout: .seconds(3)) {
          store.selectedTaskID == task.id || actions.activeSheet != nil
        })
      #expect(store.selectedTaskID == task.id)
      #expect(actions.activeSheet == nil)
      actions.activeSheet = nil
      try click(12.5)
      #expect(try await waitForUIState(timeout: .seconds(3)) { actions.activeSheet != nil })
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

    @Test(.enabled(if: ProcessInfo.processInfo.environment["LORVEX_TEST_TODAY_RAIL"] == "1"))
    func compareTwoClocksAndOpenTheRealTask() async throws {
      let suite = "com.lorvex.tests.rail.\(UUID().uuidString)"
      let defaults = try #require(UserDefaults(suiteName: suite))
      defer { defaults.removePersistentDomain(forName: suite) }
      let core = try makeInMemoryCore()
      let day = try #require(try await core.loadToday().logicalDay)
      let task = try await core.createTask(
        .init(
          title: "Check the handout", plannedDate: PlannedDayBridge.storageDate(forLogicalDay: day),
          plannedTime: 540..<600))
      let store = AppStore(core: core, defaults: defaults)
      store.today = try await core.loadToday()
      let proposal = DayTimesProposal(
        date: day, workingHours: 480..<1020, availableMinutes: 540, placements: [.init(task: task, time: 660..<720)])
      let host = Host(
        rootView: TodayDayRail(store: store).environment(\.layoutDirection, .leftToRight)
          .frame(width: 408, height: 720).background(Color(nsColor: .windowBackgroundColor)))
      let window = NSWindow(
        contentRect: NSRect(x: -20000, y: -20000, width: 408, height: 720),
        styleMask: [.borderless], backing: .buffered, defer: false)
      window.isReleasedWhenClosed = false
      window.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)) - 1)
      window.contentView = host
      window.orderBack(nil)
      defer { window.close() }
      try await Task.sleep(for: .milliseconds(500))
      let scroll = try #require(scrollView(in: host))
      // The default anchor tracks the wall clock. Scroll to the morning so
      // both slots are visible even if the test runs in the evening.
      scroll.contentView.scroll(to: CGPoint(x: 0, y: 8 * CalendarWeekGridMetrics.hourHeight))
      scroll.reflectScrolledClipView(scroll.contentView)
      try await Task.sleep(for: .milliseconds(250))
      let original = scroll.contentView.bounds.origin.y
      let labels = [TodayCalmCopy.currentScheduleTitle, TodayCalmCopy.suggestionTitle]
      let width = try #require(
        ImageRenderer(
          content: WorkspaceModeControl(selection: .constant(1), options: [0, 1], label: TodayCalmCopy.scheduleTitle) {
            labels[$0]
          }.fixedSize()
        ).nsImage
      ).size.width
      func click(_ point: CGPoint) async throws {
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
          let event = try #require(
            NSEvent.mouseEvent(
              with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
              windowNumber: window.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1))
          window.sendEvent(event)
        }
        try await Task.sleep(for: .milliseconds(250))
      }
      func point(at hour: CGFloat) -> CGPoint {
        let rect = scroll.convert(scroll.bounds, to: nil)
        return CGPoint(
          x: rect.midX, y: rect.maxY + scroll.contentView.bounds.origin.y - hour * CalendarWeekGridMetrics.hourHeight)
      }
      for attempt in 0..<3 {
        store.proposedDayTimes = proposal
        try await Task.sleep(for: .milliseconds(250))
        try await click(CGPoint(x: LorvexDesign.Spacing.m + width * 0.25, y: 702))
        #expect(abs(scroll.contentView.bounds.origin.y - original) < 1)
        if let path = ProcessInfo.processInfo.environment["LORVEX_STRIP_CAPTURES"], attempt == 0 {
          try capture(host, "saved", path)
        }
        try #require(scroll.convert(scroll.bounds, to: nil).contains(point(at: 9.5)))
        try await click(point(at: 9.5))
        #expect(store.selectedTaskID == task.id)
        store.selectedTaskID = nil
        try await click(CGPoint(x: LorvexDesign.Spacing.m + width * 0.75, y: 702))
        #expect(abs(scroll.contentView.bounds.origin.y - original) < 1)
        if let path = ProcessInfo.processInfo.environment["LORVEX_STRIP_CAPTURES"], attempt == 0 {
          try capture(host, "proposed", path)
        }
        try #require(scroll.convert(scroll.bounds, to: nil).contains(point(at: 11.5)))
        try await click(point(at: 11.5))
        #expect(store.selectedTaskID == task.id)
        #expect(try await core.loadTask(id: task.id).plannedTime == 540..<600)
        store.selectedTaskID = nil
        store.dismissSuggestedDayTimes()
        try await Task.sleep(for: .milliseconds(300))
      }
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
      let startKey = AppStore.ymdFormatter.string(from: day)
      let end = try #require(calendar.date(byAdding: .day, value: 6, to: day))
      let endKey = AppStore.ymdFormatter.string(from: end)
      let event = CalendarTimelineEvent(
        id: "offsite", title: "Field research", source: "external", editable: false,
        startDate: startKey, startTime: nil, endDate: endKey, endTime: nil,
        allDay: true, location: nil, color: nil, eventType: "event", timezone: nil, isRecurring: false)
      store.calendarTimeline = .init(from: startKey, to: endKey, events: [event], truncated: false, nextOffset: nil)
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
      #expect(fixture.selectedEvents.isEmpty)
      // Click near opposite ends, including over the otherwise empty last column.
      let pitch = CalendarAllDayRows.rowHeight + CalendarAllDayRows.spacing
      let y = start.y + CalendarWeekGridMetrics.allDayStripContentPadding + 2 * pitch + CalendarAllDayRows.rowHeight / 2
      for x in [frame.width * 0.13, frame.width * 0.95] {
        let point = CGPoint(x: x, y: y)
        try await send(.leftMouseDown, point)
        try await send(.leftMouseUp, point)
      }
      #expect(fixture.selectedEvents == ["offsite", "offsite"])
      #expect(!fixture.opened)
    }
  }
#endif
