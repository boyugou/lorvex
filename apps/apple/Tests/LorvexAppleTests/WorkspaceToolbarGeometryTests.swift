#if os(macOS)
  import AppKit
  import LorvexCore
  import SwiftUI
  import Testing
  @testable import LorvexApple

  /// Production split view and inspector in an isolated, offscreen window.
  @MainActor
  struct WorkspaceToolbarGeometryTests {
    @Test func viewOptionsKeepTheTitleAndStayInPlaceWhenFiltering() {
      func size(_ title: String, symbol: String, active: Bool) -> CGSize {
        NSHostingController(
          rootView: WorkspaceViewOptionsMenu(title: title, symbol: symbol, active: active) {
            Button("Test") {}
          }
        )
        .sizeThatFits(in: CGSize(width: 600, height: 60))
      }

      let iconOnly = size("", symbol: "slider.horizontal.3", active: false)
      for title in ["视图选项", "View Options", "Darstellungsoptionen"] {
        let resting = size(title, symbol: "slider.horizontal.3", active: false)
        #expect(resting.width > iconOnly.width)
        #expect(resting.height >= 26)
        for symbol in ["line.3.horizontal.decrease.circle.fill", "tablecells"] {
          #expect(size(title, symbol: symbol, active: true) == resting)
        }
      }
    }

    @Test func narrowCalendarCanCenterBesideTheInspector() {
      let mode = WorkspaceModeControl(
        selection: .constant("Week"), options: ["Day", "Week", "Month"], label: "Period", title: { $0 })
      let size = NSHostingController(rootView: mode).sizeThatFits(in: CGSize(width: 600, height: 60))
      // 1000 pt window, 446 pt inspector and 140 pt of window chrome.
      let available = 1000 - 446 - WorkspaceToolbarSizing.chromeReservation(140)
      let padding = WorkspaceToolbarSizing.paddingLimit(for: available, controlWidth: size.width)
      #expect(padding >= 140 / 2)
      #expect(size.width + 2 * padding + 124 <= available)
    }

    @Test func changingTimeScalePreservesTheControlFootprint() throws {
      func checkSize<M: Hashable>(_ options: [M], _ title: @escaping (M) -> String) throws {
        let sizes = options.map { mode in
          NSHostingController(
            rootView: WorkspaceModeControl(
              selection: .constant(mode),
              options: options, label: "Period", title: title)
          )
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
      let (window, layout) = hostMainWindow(store: store, defaults: defaults)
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
            let item = try #require(
              window.toolbar?.items.first {
                $0.itemIdentifier.rawValue == "reviews.mode"
              }?.view)
            let visual = try #require(marker(in: item))
            let bounds = visual.convert(visual.bounds, to: item)
            let bitmap = try #require(item.bitmapImageRepForCachingDisplay(in: bounds))
            item.cacheDisplay(in: bounds, to: bitmap)
            let image = try #require(bitmap.representation(using: .png, properties: [:]))
            if mode == .weekly {
              weeklyImage = image
            } else {
              #expect(image != weeklyImage, "Programmatic navigation must update the selected segment")
            }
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
          if #available(macOS 26, *) {
            func trailingEdge() throws -> CGFloat {
              let item = try #require(window.toolbar?.visibleItems?.compactMap { $0 as? NSSearchToolbarItem }.first)
              return item.searchField.convert(item.searchField.bounds, to: nil).maxX
            }
            let edge = try trailingEdge()
            for query in ["No such journal entry", ""] {
              store.searchText = query
              try await settle(window, store: store)
              let current = try trailingEdge()
              #expect(abs(current - edge) <= 1)
            }
          }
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
            split.setPosition(
              split.bounds.width - width - split.dividerThickness,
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
            let compact = min(CGFloat(1000), layout.screenWidth ?? .infinity)
            #expect(layout.minimumContentWidth == compact)
            window.setContentSize(NSSize(width: compact, height: 800))
            try await settle(window, store: store, sidebarHidden: true)
            #expect(window.frame.width == compact)
            #expect(layout.columnVisibility == .detailOnly)
            try check(window, page: page, inspector: true)
            window.setContentSize(NSSize(width: 1320, height: 800))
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

    /// A destination that clears the subject must get the full pane in one
    /// step. Sampling only after the native split settles misses the empty
    /// inspector sliding across the incoming workspace.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["LORVEX_TEST_WORKSPACE_TOOLBAR"] == "1"))
    func navigationRemovesTheInspectorInOneStep() async throws {
      let core = try await LorvexPreviewCoreFactory.makeUIPreviewSeeded(todaySchedule: true, plannedDay: true)
      let suite = "com.lorvex.tests.inspectorNavigation.\(UUID().uuidString)"
      let defaults = try #require(UserDefaults(suiteName: suite))
      defer { defaults.removePersistentDomain(forName: suite) }
      let store = AppStore(core: core, defaults: defaults)
      let meeting = try await core.createCalendarEvent(
        title: "Morning check-in", startDate: store.logicalTodayDateString, endDate: nil,
        startTime: "09:00", endTime: "10:00", allDay: false, location: nil, notes: nil)
      await store.refresh()
      let (window, layout) = hostMainWindow(store: store, defaults: defaults, useDisplayFrame: true)
      defer { window.close() }
      try await settle(window, store: store)
      let tasks = try await core.listTasks(status: "open", listID: nil, priority: nil, text: nil, limit: 1, offset: 0)
      store.selectedTaskID = try #require(tasks.tasks.first).id

      for destination in [SidebarSelection.habits, .calendar, .reviews] {
        try await settle(window, store: store)
        for _ in 0..<40 where !layout.inspectorStandsOpen {
          try await Task.sleep(for: .milliseconds(25))
        }
        try #require(layout.inspectorStandsOpen)
        let initial = try #require(layout.readWorkspaceSplit?()?.layout.inspectorWidth)
        #expect(initial >= MainWindowLayoutMetrics.inspectorMinWidth - 1)
        store.navigateToWorkspace(destination)
        var intermediate: [CGFloat] = []
        for _ in 0..<100 {
          try await Task.sleep(for: .milliseconds(4))
          if let width = layout.readWorkspaceSplit?()?.layout.inspectorWidth, width > 1, width < initial - 1 {
            intermediate.append(width)
          }
        }
        #expect(store.selection == destination)
        #expect(store.mainInspectorSubject == nil)
        #expect(intermediate.isEmpty, "Blank column entering \(destination.rawValue) at widths \(intermediate)")
        try await settle(window, store: store)
        let final = try #require(layout.readWorkspaceSplit?()?.layout)
        #expect(final.inspectorWidth == nil)
        #expect(abs(final.workspaceWidth - final.width) <= 1)
        for _ in 0..<40 where !layout.inspectorRestsClosed {
          try await Task.sleep(for: .milliseconds(25))
        }
        #expect(layout.inspectorRestsClosed)
        if destination == .habits {
          store.habits = try await core.loadHabits(date: store.logicalTodayDateString)
          store.selectedHabitID = try #require(store.orderedHabits.first).id
        } else if destination == .calendar {
          let day = try #require(LorvexDateFormatters.ymdUTC.date(from: store.logicalTodayDateString))
          try await store.refreshCalendarTimeline(anchorDate: day, dayCount: 1, ingestingEventKit: false)
          let event = try #require(store.calendarTimeline?.events.first { $0.eventID == meeting.id })
          store.selectCalendarEvent(event)
        }
      }
    }

    /// The first frame should match the settled one even without any saved
    /// geometry, or when another workspace has resized the window. That
    /// holds after a visit that ended with the inspector open, which leaving the
    /// workspace closes, and in a narrow window entered straight from Tasks,
    /// whose search field stays in the toolbar at a wider width.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["LORVEX_TEST_WORKSPACE_TOOLBAR"] == "1"))
    func aReturnVisitDrawsTheToolbarWhereItSettled() async throws {
      let core = try await LorvexPreviewCoreFactory.makeUIPreviewSeeded(todaySchedule: true, plannedDay: true)
      let suite = "com.lorvex.tests.toolbarReturn.\(UUID().uuidString)"
      let defaults = try #require(UserDefaults(suiteName: suite))
      defer { defaults.removePersistentDomain(forName: suite) }
      let store = AppStore(core: core, defaults: defaults)
      await store.refresh()
      let (window, layout) = hostMainWindow(store: store, defaults: defaults)
      defer { window.close() }
      try await settle(window, store: store)
      let tasks = try await core.listTasks(status: "all", listID: nil, priority: nil, text: nil, limit: 1, offset: 0)
      let task = try #require(tasks.tasks.first)

      let pages: [(SidebarSelection, navigation: String, mode: String)] = [
        (.calendar, "calendar.periodNavigation", "calendar.viewmode"),
        (.reviews, "reviews.periodNavigation", "reviews.mode"),
      ]
      for (page, navigation, mode) in pages {
        store.navigateToWorkspace(page)
        let first = try await framesDrawn(window, navigation: navigation, mode: mode)
        try await settle(window, store: store)
        let settled = try #require(toolbarFrames(window, navigation: navigation, mode: mode))
        #expect(settled.mode != nil)
        expect(first, toMatch: settled, installingSearch: page == .calendar, visit: "first visit to \(page.rawValue)")
        for leavesWithInspector in [false, true] {
          if leavesWithInspector {
            store.selectedTaskID = task.id
            try await settle(window, store: store)
            #expect(store.isMainInspectorOpen)
          }
          store.navigateToWorkspace(.today)
          try await settle(window, store: store)

          store.navigateToWorkspace(page)
          let drawn = try await framesDrawn(window, navigation: navigation, mode: mode)
          expect(drawn, toMatch: settled, visit: "\(page.rawValue)\(leavesWithInspector ? " after the inspector" : "")")
          try await settle(window, store: store)
        }
      }

      window.setContentSize(NSSize(width: layout.minimumContentWidth, height: 800))
      store.navigateToWorkspace(.tasks)
      try await settle(window, store: store)
      let tasksSearch = try #require(window.toolbar?.items.compactMap { $0 as? NSSearchToolbarItem }.first)
      let tasksSearchWidth = tasksSearch.searchField.bounds.width
      store.navigateToWorkspace(.calendar)
      let resized = try await framesDrawn(window, navigation: "calendar.periodNavigation", mode: "calendar.viewmode")
      try await settle(window, store: store)
      let narrow = try #require(
        toolbarFrames(window, navigation: "calendar.periodNavigation", mode: "calendar.viewmode"))
      expect(resized, toMatch: narrow, visit: "calendar after resizing in Tasks")
      let narrowSearch = try #require(narrow.search)
      #expect(narrowSearch.width < tasksSearchWidth, "The narrow window must narrow Calendar's search field")
      store.navigateToWorkspace(.tasks)
      try await settle(window, store: store)
      store.navigateToWorkspace(.calendar)
      let drawn = try await framesDrawn(window, navigation: "calendar.periodNavigation", mode: "calendar.viewmode")
      expect(drawn, toMatch: narrow, visit: "calendar from tasks in a narrow window")

      store.navigateToWorkspace(.today)
      try await settle(window, store: store)
      layout.columnVisibility = .detailOnly
      try await settle(window, store: store, sidebarHidden: true)
      for (page, navigation, mode) in pages {
        store.navigateToWorkspace(page)
        let arrival = try await framesDrawn(window, navigation: navigation, mode: mode)
        try await settle(window, store: store)
        let final = try #require(toolbarFrames(window, navigation: navigation, mode: mode))
        expect(arrival, toMatch: final, installingSearch: page == .calendar, visit: "\(page.rawValue) without sidebar")
        try check(window, page: page, inspector: false)
      }
    }

    /// The workspace's toolbar frames sampled about every millisecond for 300 ms
    /// after a change of workspace, from when its period controls arrive.
    private func framesDrawn(_ window: NSWindow, navigation: String, mode: String) async throws -> [ToolbarFrames] {
      var drawn: [ToolbarFrames] = []
      for _ in 0..<300 {
        try await Task.sleep(for: .milliseconds(1))
        if let frames = toolbarFrames(window, navigation: navigation, mode: mode) { drawn.append(frames) }
      }
      return drawn
    }

    /// During first installation AppKit can report a compact search item
    /// before it expands, or move the magnifier as the window controls settle.
    /// Neither change may move the date, move the picker, or cover either.
    /// Return visits additionally require the same search frame (below).
    private func expect(
      _ drawn: [ToolbarFrames], toMatch settled: ToolbarFrames,
      installingSearch: Bool = false, visit: String
    ) {
      #expect(!drawn.isEmpty, "\(visit): the toolbar never arrived")
      let moved = drawn.filter { !$0.matches(settled, installingSearch: installingSearch) }
      #expect(moved.isEmpty, "\(visit): settled at \(settled), drawn at \(Array(Set(moved.map { "\($0)" })))")
    }

    /// The frames, in window coordinates, of a workspace's period navigation,
    /// its mode control’s visible content, and the search field. A nil
    /// navigation frame represents Calendar’s compact header placement.
    private struct ToolbarFrames: Equatable {
      var navigation: CGRect?
      var mode: CGRect?
      var search: CGRect?

      func matches(_ settled: ToolbarFrames, installingSearch: Bool) -> Bool {
        guard navigation == settled.navigation, let mode, let settledMode = settled.mode,
          mode.size == settledMode.size, abs(mode.minX - settledMode.minX) <= 0.5,
          (search == nil) == (settled.search == nil)
        else { return false }
        if let navigation, navigation.maxX > mode.minX { return false }
        guard let search, let settledSearch = settled.search else { return true }
        guard search.minX >= mode.maxX else { return false }
        if installingSearch, search.width == search.height {
          return settledSearch.width == settledSearch.height || abs(search.maxX - settledSearch.maxX) <= 0.5
        }
        // AppKit can round the trailing edge by half a point while keeping
        // the leading edge fixed. Bound each edge independently.
        return search.height == settledSearch.height && abs(search.minX - settledSearch.minX) <= 0.5
          && abs(search.maxX - settledSearch.maxX) <= 0.5
      }
    }

    private func toolbarFrames(_ window: NSWindow, navigation id: String, mode modeID: String) -> ToolbarFrames? {
      guard let items = window.toolbar?.visibleItems else { return nil }
      func frame(_ view: NSView?) -> CGRect? {
        guard let view, view.window === window else { return nil }
        return view.convert(view.bounds, to: nil)
      }
      let navigation = frame(items.first { $0.itemIdentifier.rawValue == id }?.view)
      let control = items.first { $0.itemIdentifier.rawValue == modeID }?.view.flatMap { marker(in: $0) }
      if navigation == nil {
        guard id == "calendar.periodNavigation", let model = control?.layoutState,
          model.workspace == .calendar, !model.isRetired, model.ownerWindow === window,
          WorkspacePeriodNavigationMetrics.needsHeader(available: model.navigationWidth)
        else { return nil }
      }
      return ToolbarFrames(
        navigation: navigation,
        mode: frame(control),
        search: frame(items.compactMap { $0 as? NSSearchToolbarItem }.first?.searchField))
    }

    /// Keep the window behind the desktop. For the inspector transition use
    /// a real display origin. Far offscreen AppKit can give both the entire
    /// window and the pane beside a visible inspector the same width.
    private func hostMainWindow(
      store: AppStore, defaults: UserDefaults, useDisplayFrame: Bool = false
    ) -> (NSWindow, MainWindowLayout) {
      let settings = AppSettingsStore(defaults: defaults)
      settings.setupCompleted = true
      let layout = MainWindowLayout()
      let host = NSHostingView(
        rootView: ContentView(store: store, settings: settings, layout: layout).defaultAppStorage(defaults))
      host.sceneBridgingOptions = [.toolbars]
      var frame = NSRect(x: -20000, y: -20000, width: 1440, height: 800)
      if useDisplayFrame, let screen = NSScreen.screens.max(by: { $0.visibleFrame.width < $1.visibleFrame.width }) {
        frame.origin = screen.visibleFrame.origin
        frame.size.height = min(900, screen.visibleFrame.height)
      }
      let window = NSWindow(
        contentRect: frame,
        styleMask: [.titled, .closable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
      window.isReleasedWhenClosed = false
      window.toolbarStyle = .unified
      window.titleVisibility = .hidden
      if useDisplayFrame {
        window.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)) - 1)
      }
      window.contentView = host
      window.orderBack(nil)
      return (window, layout)
    }

    private func navigationFrame(_ window: NSWindow, id: String) throws -> CGRect {
      let view = try #require(window.toolbar?.visibleItems?.first { $0.itemIdentifier.rawValue == id }?.view)
      return view.convert(view.bounds, to: nil)
    }

    private func marker(in view: NSView) -> WorkspaceToolbarControlMarker.MarkerView? {
      if let marker = view as? WorkspaceToolbarControlMarker.MarkerView { return marker }
      return view.subviews.lazy.compactMap { marker(in: $0) }.first
    }

    private func clickMode(_ id: String, fraction: CGFloat, in window: NSWindow) throws {
      let view = try #require(window.toolbar?.items.first { $0.itemIdentifier.rawValue == id }?.view)
      let visual = try #require(marker(in: view))
      let point = visual.convert(NSPoint(x: visual.bounds.width * fraction, y: visual.bounds.midY), to: nil)
      for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
        let event = try #require(
          NSEvent.mouseEvent(
            with: type, location: point, modifierFlags: [],
            timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
            context: nil, eventNumber: 1, clickCount: 1, pressure: 1))
        window.sendEvent(event)
      }
    }

    private func settle(_ window: NSWindow, store: AppStore, sidebarHidden: Bool = false) async throws {
      var last: CGRect?
      var stable = 0
      for _ in 0..<120 {
        try await Task.sleep(for: .milliseconds(50))
        guard
          let separator = window.toolbar?.items.first(where: {
            $0.itemIdentifier == .inspectorTrackingSeparator
          }) as? NSTrackingSeparatorToolbarItem, separator.splitView.window === window,
          separator.splitView.arrangedSubviews.count > separator.dividerIndex + 1
        else { continue }
        let split = separator.splitView
        // An inspector can stay still throughout a sidebar animation. Check
        // the workspace's leading edge as well before testing a page change.
        if sidebarHidden, split.convert(split.bounds, to: nil).minX > 1 {
          stable = 0
          continue
        }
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
      try #require(
        window.toolbar?.items.first {
          $0.itemIdentifier == .inspectorTrackingSeparator
        } as? NSTrackingSeparatorToolbarItem)
    }

    private func check(_ window: NSWindow, page: SidebarSelection, inspector: Bool) throws {
      let toolbar = try #require(window.toolbar)
      let separator = try inspectorSeparator(window)
      let split = separator.splitView
      #expect(split.window === window)
      let column = split.arrangedSubviews[separator.dividerIndex + 1]
      if inspector, page == .tasks || page == .habits {
        // Check the actual title field. The inspector pane itself can extend
        // all the way to the top of the window with a zero safe area.
        func fieldTops(in view: NSView) -> [CGFloat] {
          if let field = view as? NSTextField, field.isEditable {
            return [field.convert(field.bounds, to: nil).maxY]
          }
          return view.subviews.flatMap { fieldTops(in: $0) }
        }
        let titleTop = try #require(fieldTops(in: column).max())
        let gap = window.contentLayoutRect.maxY - titleTop
        #expect(abs(gap - InspectorColumnMetrics.topPadding) <= 2, "\(page): title inset \(gap)")
      }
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
      let leadingChrome =
        sidebarDivider.map { divider in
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
          view.window === window
        else { continue }
        var rect = view.convert(view.bounds, to: nil)
        print(
          "toolbar geometry \(page.rawValue) inspector=\(inspector) \(item.itemIdentifier.rawValue) \(rect) workspace=\(left)...\(right)"
        )
        #expect(rect.maxX <= right, "\(page.rawValue): toolbar item crosses inspector")
        if toolbar.centeredItemIdentifiers.contains(item.itemIdentifier) {
          let visual = try #require(marker(in: view))
          let visualRect = visual.convert(visual.bounds, to: nil)
          print("visual mode \(visualRect), native \(rect), correction \(visualRect.midX - rect.midX)")
          rect = visualRect
          #expect(
            abs(visualRect.midX - (left + right) / 2) <= 0.5,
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
