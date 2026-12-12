#if os(macOS)
import AppKit
import LorvexCore
import SwiftUI
import Testing
@testable import LorvexApple

/// Production split view and inspector in an isolated, offscreen window.
@MainActor
struct WorkspaceToolbarGeometryTests {
  @Test func changingTimeScalePreservesTheControlFootprint() throws {
    func checkSize<M: Hashable>(_ options: [M], _ title: @escaping (M) -> String) throws {
      let sizes = options.map { mode in
        NSHostingController(rootView: WorkspaceModeControl(selection: .constant(mode),
          options: options, label: "Period", title: title))
          .sizeThatFits(in: CGSize(width: 1000, height: 80))
      }
      let first = try #require(sizes.first)
      #expect(first.height >= 28)
      #expect(first.width > 0)
      #expect(sizes.allSatisfy { $0 == first }, "Mode sizes \(sizes)")
    }
    try checkSize(CalendarPresentationMode.allCases) { $0.rawValue }
    try checkSize(ReviewMode.allCases) { $0 == .daily ? "Täglich" : "Wöchentlich" }
  }

  @Test(.enabled(if: ProcessInfo.processInfo.environment["LORVEX_TEST_WORKSPACE_TOOLBAR"] == "1"))
  func workspaceItemsStayBeforeTheLiveInspectorDivider() async throws {
    let core = try await LorvexPreviewCoreFactory.makeUIPreviewSeeded(todaySchedule: true, plannedDay: true)
    let suite = "com.lorvex.tests.toolbarGeometry.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let store = AppStore(core: core, defaults: defaults)
    let calendarEvent = try await core.createCalendarEvent(
      title: "Design review", startDate: "2020-01-01", endDate: nil, startTime: "09:00",
      endTime: "10:00", allDay: false, location: nil, notes: nil)
    await store.refresh()
    let settings = AppSettingsStore(defaults: defaults)
    settings.setupCompleted = true
    let layout = MainWindowLayout()
    let host = NSHostingView(rootView: ContentView(store: store, settings: settings, layout: layout).defaultAppStorage(defaults))
    host.sceneBridgingOptions = [.toolbars]
    let window = NSWindow(contentRect: NSRect(x: -20000, y: -20000, width: 1440, height: 800),
      styleMask: [.titled, .closable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.toolbarStyle = .unified
    window.titleVisibility = .hidden
    window.contentView = host
    window.orderBack(nil)
    defer { window.close() }
    try await settle(window, store: store)
    let tasks = try await core.listTasks(status: "all", listID: nil, priority: nil, text: nil, limit: 100, offset: 0)
    let task = try #require(tasks.tasks.first)

    for page in [SidebarSelection.tasks, .calendar, .today, .habits, .reviews, .memory, .lists] {
      if page == .calendar { store.calendarPendingDayKey = "2020-01-01" }
      store.navigateToWorkspace(page)
      try await settle(window, store: store)
      try check(window, page: page, inspector: false)
      if page == .calendar {
        let original = try navigationFrame(window, id: "calendar.periodNavigation")
        for day in [store.logicalTodayDateString, "2026-12-30", "2027-01-13", "2020-01-01"] {
          store.calendarPendingDayKey = day
          try await settle(window, store: store)
          let frame = try navigationFrame(window, id: "calendar.periodNavigation")
          #expect(frame == original)
        }
        let week = try #require(LorvexDateFormatters.ymdUTC.date(from: "2019-12-29"))
        try await store.refreshCalendarTimeline(anchorDate: week, dayCount: 7, ingestingEventKit: false)
        let event = try #require(store.calendarTimeline?.events.first { $0.eventID == calendarEvent.id })
        defaults.set(true, forKey: "calendar.workspace.planRail")
        try await settle(window, store: store)
        store.selectCalendarEvent(event)
        try await settle(window, store: store)
        #expect(store.inspectorCalendarEvent?.id == event.id)
        try check(window, page: page, inspector: true)
        window.setContentSize(NSSize(width: 1320, height: 800))
        try await settle(window, store: store)
        try check(window, page: page, inspector: true)
        store.dismissOpenInspector()
        try await settle(window, store: store)
        #expect(store.inspectorCalendarEvent == nil)
        try check(window, page: page, inspector: false)
        defaults.set(false, forKey: "calendar.workspace.planRail")
        window.setContentSize(NSSize(width: 1440, height: 800))
        try await settle(window, store: store)
      }
      if page == .reviews {
        var weeklyImage: Data?
        for mode in [ReviewMode.weekly, .daily] {
          store.mainReviewMode = mode
          try await settle(window, store: store)
          let item = try #require(window.toolbar?.items.first {
            $0.itemIdentifier.rawValue == "reviews.mode"
          }?.view)
          let visual = try #require(marker(in: item))
          let bounds = visual.convert(visual.bounds, to: item)
          let bitmap = try #require(item.bitmapImageRepForCachingDisplay(in: bounds))
          item.cacheDisplay(in: bounds, to: bitmap)
          let image = try #require(bitmap.representation(using: .png, properties: [:]))
          if mode == .weekly { weeklyImage = image }
          else { #expect(image != weeklyImage, "Programmatic navigation must update the selected segment") }
          if mode == .weekly {
            let original = try navigationFrame(window, id: "reviews.periodNavigation")
            await store.selectReviewWeek(of: "2025-01-02")
            try await settle(window, store: store)
            let frame = try navigationFrame(window, id: "reviews.periodNavigation")
            #expect(frame == original)
          }
        }
        try clickMode("reviews.mode", fraction: 0.75, in: window)
        try await settle(window, store: store)
        #expect(store.mainReviewMode == .weekly)
        try clickMode("reviews.mode", fraction: 0.25, in: window)
        try await settle(window, store: store)
        #expect(store.mainReviewMode == .daily)
      }
      if [.tasks, .calendar, .today, .habits, .reviews].contains(page) {
        if page == .habits {
          store.habits = try await core.loadHabits(date: store.logicalTodayDateString)
          store.selectedHabitID = try #require(store.orderedHabits.first).id
        } else {
          store.selectedTaskID = task.id
        }
        try await settle(window, store: store)
        try check(window, page: page, inspector: true)
        window.setContentSize(NSSize(width: 1320, height: 800))
        try await settle(window, store: store)
        try check(window, page: page, inspector: true)
        let separator = try inspectorSeparator(window)
        let split = separator.splitView
        for width in [MainWindowLayoutMetrics.inspectorMinWidth, MainWindowLayoutMetrics.inspectorMaxWidth] {
          split.setPosition(split.bounds.width - width, ofDividerAt: separator.dividerIndex)
          try await settle(window, store: store)
          try check(window, page: page, inspector: true)
          if page == .calendar && width == MainWindowLayoutMetrics.inspectorMaxWidth {
            let search = try #require(window.toolbar?.items.compactMap { $0 as? NSSearchToolbarItem }.first)
            store.beginSearch()
            try await settle(window, store: store)
            try check(window, page: page, inspector: true)
            #expect(search.searchField.currentEditor() != nil)
            search.endSearchInteraction()
          }
        }
        if page == .calendar {
          let width = MainWindowLayoutMetrics.taskInspectorMaxWidth
          window.setContentSize(NSSize(width: 1440, height: 800))
          try await settle(window, store: store)
          let separator = try inspectorSeparator(window)
          let split = separator.splitView
          split.setPosition(split.bounds.width - width - split.dividerThickness,
            ofDividerAt: separator.dividerIndex)
          try await settle(window, store: store)
          let pane = split.arrangedSubviews[separator.dividerIndex + 1]
          #expect(abs(pane.frame.width - width) <= 2, "The divider must reach the new task inspector width")
          let search = try #require(window.toolbar?.items.compactMap { $0 as? NSSearchToolbarItem }.first)
          store.beginSearch()
          try await settle(window, store: store)
          try check(window, page: page, inspector: true)
          #expect(search.searchField.currentEditor() != nil)
          search.endSearchInteraction()
          window.setContentSize(NSSize(width: layout.minimumContentWidth(inspectorOpen: true), height: 800))
          try await settle(window, store: store)
          try check(window, page: page, inspector: true)
        }
        layout.columnVisibility = .detailOnly
        try await settle(window, store: store)
        try check(window, page: page, inspector: true)
        store.dismissOpenInspector()
        try await settle(window, store: store)
        try check(window, page: page, inspector: false)
        if page == .calendar {
          try clickMode("calendar.viewmode", fraction: 0.85, in: window)
          try await settle(window, store: store)
          #expect(defaults.string(forKey: "calendar.workspace.mode") == CalendarPresentationMode.month.rawValue)
          try check(window, page: page, inspector: false)
        }
        layout.columnVisibility = .all
        window.setContentSize(NSSize(width: 1440, height: 800))
      }
    }
  }

  private func navigationFrame(_ window: NSWindow, id: String) throws -> CGRect {
    let view = try #require(window.toolbar?.visibleItems?.first { $0.itemIdentifier.rawValue == id }?.view)
    return view.convert(view.bounds, to: nil)
  }

  private func marker(in view: NSView) -> NSView? {
    if view is WorkspaceToolbarControlMarker.MarkerView { return view }
    return view.subviews.lazy.compactMap { marker(in: $0) }.first
  }

  private func clickMode(_ id: String, fraction: CGFloat, in window: NSWindow) throws {
    let view = try #require(window.toolbar?.items.first { $0.itemIdentifier.rawValue == id }?.view)
    let visual = try #require(marker(in: view))
    let point = visual.convert(NSPoint(x: visual.bounds.width * fraction, y: visual.bounds.midY), to: nil)
    for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
      let event = try #require(NSEvent.mouseEvent(with: type, location: point, modifierFlags: [],
        timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
        context: nil, eventNumber: 1, clickCount: 1, pressure: 1))
      window.sendEvent(event)
    }
  }

  private func settle(_ window: NSWindow, store: AppStore) async throws {
    var last: CGRect?
    var stable = 0
    for _ in 0..<120 {
      try await Task.sleep(for: .milliseconds(50))
      guard let separator = window.toolbar?.items.first(where: {
        $0.itemIdentifier == .inspectorTrackingSeparator
      }) as? NSTrackingSeparatorToolbarItem, separator.splitView.window === window,
        separator.splitView.arrangedSubviews.count > separator.dividerIndex + 1 else { continue }
      let split = separator.splitView
      let pane = split.arrangedSubviews[separator.dividerIndex + 1]
      let rect = pane.convert(pane.bounds, to: nil)
      let open = !split.isSubviewCollapsed(pane) && rect.minX < window.contentLayoutRect.maxX - 1
      guard open == store.isMainInspectorOpen else { stable = 0; continue }
      if rect == last { stable += 1 } else { stable = 0 }
      last = rect
      if stable >= 8 { return }
    }
    Issue.record("Inspector did not settle in its current native split view")
  }

  private func inspectorSeparator(_ window: NSWindow) throws -> NSTrackingSeparatorToolbarItem {
    try #require(window.toolbar?.items.first {
      $0.itemIdentifier == .inspectorTrackingSeparator
    } as? NSTrackingSeparatorToolbarItem)
  }

  private func check(_ window: NSWindow, page: SidebarSelection, inspector: Bool) throws {
    let toolbar = try #require(window.toolbar)
    let separator = try inspectorSeparator(window)
    let split = separator.splitView
    #expect(split.window === window)
    let column = split.arrangedSubviews[separator.dividerIndex + 1]
    let right = inspector ? column.convert(column.bounds, to: nil).minX : window.contentLayoutRect.maxX
    func boundary(in view: NSView) -> NSView? {
      if view is WorkspaceToolbarBoundary.BoundaryView { return view }
      return view.subviews.lazy.compactMap { boundary(in: $0) }.first
    }
    let workspace = try #require(window.contentView.flatMap { boundary(in: $0) })
    let workspaceRect = workspace.convert(workspace.bounds, to: nil)
    // When the sidebar is hidden, the leading window controls still own a
    // strip of toolbar; centering starts after the sidebar-toggle hit target.
    let sidebarDivider = toolbar.items.firstIndex {
      $0 is NSTrackingSeparatorToolbarItem && $0.itemIdentifier != .inspectorTrackingSeparator
    }
    let leadingChrome = sidebarDivider.map { divider in
      toolbar.items[..<divider].compactMap { item -> CGFloat? in
        guard let view = item.view, view.window === window else { return nil }
        return view.convert(view.bounds, to: nil).maxX
      }.max() ?? 0
    } ?? 0
    let left = max(workspaceRect.minX, leadingChrome + LorvexDesign.Spacing.s)
    #expect(abs(workspaceRect.maxX - right) <= 1)
    var occupied: [CGRect] = []
    for item in toolbar.visibleItems ?? [] {
      guard let view = (item as? NSSearchToolbarItem)?.searchField ?? item.view,
        view.window === window else { continue }
      var rect = view.convert(view.bounds, to: nil)
      print("toolbar geometry \(page.rawValue) inspector=\(inspector) \(item.itemIdentifier.rawValue) \(rect) workspace=\(left)...\(right)")
      #expect(rect.maxX <= right, "\(page.rawValue): toolbar item crosses inspector")
      if toolbar.centeredItemIdentifiers.contains(item.itemIdentifier) {
        let visual = try #require(marker(in: view))
        let visualRect = visual.convert(visual.bounds, to: nil)
        print("visual mode \(visualRect), native \(rect), correction \((visual as? WorkspaceToolbarControlMarker.MarkerView)?.layoutState?.centerOffset ?? 0)")
        rect = visualRect
        #expect(abs(visualRect.midX - (left + right) / 2) <= 0.5,
          "\(page.rawValue): mode control is not centered")
      }
      if rect.minX >= left {
        for other in occupied {
          #expect(!rect.intersects(other), "\(page.rawValue): toolbar controls overlap")
        }
        occupied.append(rect)
      }
    }
    if AppStore.searchableSelections.contains(page) {
      #expect(toolbar.visibleItems?.compactMap { $0 as? NSSearchToolbarItem }.count == 1)
    }
    if page == .calendar {
      let mode = try #require(toolbar.items.first { $0.itemIdentifier.rawValue == "calendar.viewmode" })
      #expect(toolbar.visibleItems?.contains(where: { $0 === mode }) == true)
    }
  }
}
#endif
