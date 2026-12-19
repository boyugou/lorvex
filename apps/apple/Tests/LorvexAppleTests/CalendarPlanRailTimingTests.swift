#if os(macOS)
  import AppKit
  import SwiftUI
  import Testing
  @testable import LorvexApple
  @testable import LorvexCore

  /// Opt-in timing probe for the actual month workspace. Day drop targets expose
  /// the laid-out column width through AppKit without instrumenting the grid.
  @MainActor struct CalendarPlanRailTimingTests {
    @Test func monthRailTiming() async throws {
      guard ProcessInfo.processInfo.environment["LORVEX_MEASURE_CALENDAR_RAIL"] == "1" else { return }
      let suite = "lorvex.calendar-test." + UUID().uuidString
      let defaults = try #require(UserDefaults(suiteName: suite))
      defer { defaults.removePersistentDomain(forName: suite) }
      defaults.set("month", forKey: "calendar.workspace.mode")
      let core = try await makeSeededInMemoryCore()
      let calendar = Calendar.current
      let start = CalendarMonthGridModel.startOfMonth(containing: Date(), calendar: calendar)
      for day in 0..<31 {
        let key = LorvexDateFormatters.ymd.string(
          from: try #require(calendar.date(byAdding: .day, value: day, to: start)))
        for hour in [8, 10, 14, 17] {
          _ = try await core.createCalendarEvent(
            title: "Meeting at \(hour)", startDate: key, endDate: nil,
            startTime: String(format: "%02d:00", hour), endTime: String(format: "%02d:30", hour), allDay: false,
            location: nil, notes: nil)
        }
      }
      for index in 0..<29 { _ = try await core.createTask(title: "Unplanned task \(index)", notes: "") }
      let store = AppStore(
        core: core, taskSearchIndexer: NoopTaskSearchIndexer(),
        widgetSnapshotPublisher: NoopWidgetSnapshotPublisher())
      await store.refresh()
      let host = NSHostingView(
        rootView: CalendarWorkspaceView(store: store)
          .defaultAppStorage(defaults).frame(width: 1080, height: 760))
      let window = NSWindow(
        contentRect: NSRect(x: -20000, y: -20000, width: 1080, height: 760),
        styleMask: [.borderless], backing: .buffered, defer: false)
      window.isReleasedWhenClosed = false
      window.contentView = host
      window.orderBack(nil)
      defer { window.orderOut(nil); window.contentView = nil }
      try await Task.sleep(for: .seconds(1))
      host.layoutSubtreeIfNeeded()
      func destination(_ v: NSView) -> NSView? {
        if String(describing: type(of: v)).contains("DraggingDestination") && v.bounds.width > 50 { return v }
        for child in v.subviews { if let d = destination(child) { return d } }
        return nil
      }
      let cell = try #require(destination(host))
      let expandedWidth = cell.bounds.width
      let narrowWidth = expandedWidth - (MainWindowLayoutMetrics.inspectorIdealWidth + 1) / 7
      print("RAIL baseline cell=\(expandedWidth), events=\(store.calendarTimeline?.events.count ?? 0)")
      for open in [true, false, true, false, true, false] {
        let t = CACurrentMediaTime()
        defaults.set(open, forKey: "calendar.workspace.planRail")
        var widths = Set<Int>()
        var hasIntermediateWidth = false
        var elapsed = 0.0
        repeat {
          try await Task.sleep(for: .milliseconds(4))
          host.layoutSubtreeIfNeeded()
          let width = cell.bounds.width
          widths.insert(Int(width.rounded()))
          if abs(width - narrowWidth) > 1 && abs(width - expandedWidth) > 1 { hasIntermediateWidth = true }
          elapsed = (CACurrentMediaTime() - t) * 1000
          if abs(width - (open ? narrowWidth : expandedWidth)) < 1 { break }
        } while elapsed < 1800
        print("RAIL \(open ? "open" : "close") \(Int(elapsed)) ms widths=\(widths.sorted())")
        #expect(abs(cell.bounds.width - (open ? narrowWidth : expandedWidth)) < 1)
        // A sample may catch the initial width before the defaults change is delivered.
        #expect(!hasIntermediateWidth)
        try await Task.sleep(for: .milliseconds(350))
      }

      // Switching panes must keep each day column at its existing width.
      defaults.set(true, forKey: "calendar.workspace.planRail")
      try await Task.sleep(for: .milliseconds(350))
      host.layoutSubtreeIfNeeded()
      try #require(abs(cell.bounds.width - narrowWidth) < 1)
      let event = try #require(store.calendarTimeline?.events.first)
      for selected in [true, false] {
        if selected {
          store.selectCalendarEvent(event)
        } else {
          store.clearSelectedCalendarEvent()
        }
        #expect(store.selectedCalendarEvent?.id == (selected ? event.id : nil))
        var widths = Set<Int>()
        for _ in 0..<25 {
          try await Task.sleep(for: .milliseconds(8))
          host.layoutSubtreeIfNeeded()
          let width = try #require(destination(host)?.bounds.width)
          widths.insert(Int(width.rounded()))
          #expect(abs(width - narrowWidth) < 1)
        }
        print("CALENDAR \(selected ? "event details" : "unplanned tasks") widths=\(widths.sorted())")
      }
    }
  }
#endif
