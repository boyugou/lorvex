#if DEBUG
  import AppKit
  import LorvexCore

  extension LorvexUIPreview {
    /// `-uiPreviewFrameProbe <scenario>[:<workspace>]` makes a `--ui-preview`
    /// run perform one interaction itself in the real main window, over the
    /// seeded in-memory store, and measure the main thread meanwhile
    /// (``DebugFrameProbe``). It prints one `FRAMEPROBE|…` line per step, then
    /// `LORVEX_FRAME_PROBE_DONE`, and exits.
    ///
    /// The app drives the interaction so that nothing else runs on its main
    /// thread while it is measured, and it never activates, so a run does not
    /// take the keyboard from whoever is at the Mac. The state each step sets
    /// is the state a click sets. The window is the one the app's own scene
    /// opened, at the tour's size, so the store has one window drawing it, as
    /// it has outside a preview. Its view options are a new install's: All
    /// Tasks is a list with History collapsed, and Calendar shows a week.
    ///
    /// Scenarios, each on `<workspace>` (`today` when none is named):
    /// - `workspaces`: opens Calendar, All Tasks, Review, Habits, Memory, and
    ///   Today in turn, three rounds, 0.8 s apart, each the way a click on its
    ///   sidebar row does; Memory, which has no row, opens through the store.
    ///   The first round is each workspace's first visit in the process,
    ///   except Today's, which the window opened on.
    /// - `sidebar`: hides and shows the sidebar four times through the split
    ///   view's own toggle, the action the toolbar button sends.
    /// - `inspector`: opens the first task's inspector and closes it, four
    ///   times.
    /// - `complete`: completes three tasks one after another, 0.8 s apart,
    ///   which on Today stay where they stand, shown done; then ends that hold
    ///   the way its timer does (`leave`), and reopens the three.
    /// - `capture`: adds four tasks through the workspace's quick-add path.
    /// - `lists`: opens up to four of the store's lists in turn, three rounds,
    ///   0.8 s apart, each the way a click on its sidebar row does. Each step
    ///   also prints `LISTPROBE|<step>|shown_ms=…`: the time from the pick
    ///   until the list's rows are in the store and the frame after that is
    ///   committed, or `none` when that took longer than the step.
    static var frameProbeRequest: (scenario: String, workspace: SidebarSelection)? {
      let arguments = CommandLine.arguments
      guard let index = arguments.firstIndex(of: "-uiPreviewFrameProbe"), index + 1 < arguments.count
      else { return nil }
      let parts = arguments[index + 1].split(separator: ":", maxSplits: 1).map(String.init)
      guard let scenario = parts.first else { return nil }
      let workspace = parts.count > 1 ? SidebarSelection.matching(parts[1]) : nil
      return (scenario, workspace ?? .today)
    }

    @MainActor
    static func runFrameProbeIfRequested(store: AppStore) {
      guard let request = frameProbeRequest else { return }
      Task { @MainActor in
        try? await Task.sleep(for: .seconds(2))
        guard let window = NSApp.windows.first(where: { $0.isVisible && $0.styleMask.contains(.titled) })
        else {
          emitProbeLine("LORVEX_FRAME_PROBE_ERROR=no main window")
          exit(EXIT_FAILURE)
        }
        window.setFrame(window.frameRect(forContentRect: tourWindowContentRect), display: true)
        window.orderFrontRegardless()
        try? await Task.sleep(for: .seconds(3))
        if request.workspace != .today {
          store.navigateToWorkspace(request.workspace)
          try? await Task.sleep(for: .seconds(2))
        }
        let probe = DebugFrameProbe()
        probe.begin(in: window)
        let label = "\(request.scenario):\(request.workspace.rawValue)"
        switch request.scenario {
        case "workspaces": await switchWorkspaces(store, in: window, probe: probe)
        case "sidebar": await toggleSidebar(in: window, probe: probe)
        case "inspector": await openInspector(store, probe: probe)
        case "complete": await completeTasks(store, probe: probe)
        case "capture": await captureTasks(store, probe: probe)
        case "lists": await switchLists(store, in: window, probe: probe)
        default: emitProbeLine("LORVEX_FRAME_PROBE_ERROR=unknown scenario \(request.scenario)")
        }
        // The last change finishes drawing.
        await pause(1)
        for line in probe.end(scenario: label) { emitProbeLine(line) }
        emitProbeLine("LORVEX_FRAME_PROBE_DONE")
        exit(EXIT_SUCCESS)
      }
    }

    private static func emitProbeLine(_ line: String) {
      print(line)
      fflush(stdout)
    }

    private static func pause(_ seconds: Double) async {
      try? await Task.sleep(for: .seconds(seconds))
    }

    @MainActor
    private static func switchWorkspaces(
      _ store: AppStore, in window: NSWindow, probe: DebugFrameProbe
    ) async {
      for round in 1...3 {
        for destination in [SidebarSelection.calendar, .tasks, .reviews, .habits, .memory, .today] {
          probe.mark("\(destination.rawValue).\(round)")
          if let problem = pick(destination, inSidebarOf: window, store: store) {
            emitProbeLine("LORVEX_FRAME_PROBE_ERROR=\(problem)")
            return
          }
          await pause(0.8)
          if store.selection != destination {
            emitProbeLine("LORVEX_FRAME_PROBE_ERROR=the sidebar did not open \(destination.rawValue)")
            return
          }
        }
      }
    }

    /// Picks `destination` in the window's sidebar without an event, by
    /// selecting its row in the source list, which the list reports as it
    /// reports a click. A destination that has no row opens through the store.
    /// Returns what stopped the pick, or nil when it was made.
    ///
    /// The list's rows are the first group's destinations in order, after
    /// however many rows the list puts ahead of them. The selected row gives
    /// that number while the store is on one of those destinations, unscoped,
    /// and it is kept for a pick made from anywhere else.
    @MainActor
    private static func pick(
      _ destination: SidebarSelection, inSidebarOf window: NSWindow, store: AppStore
    ) -> String? {
      let rows = SidebarSelection.sidebarGroups.first?.items ?? []
      guard let index = rows.firstIndex(of: destination) else {
        store.navigateToWorkspace(destination)
        return nil
      }
      guard
        let sidebar = sidebarController(in: window.contentView)?.splitViewItems
          .first(where: { $0.behavior == .sidebar })?.viewController.view,
        let list = firstDescendant(of: sidebar, as: NSTableView.self)
      else { return "the window has no sidebar list" }
      if let current = rows.firstIndex(of: store.selection), store.taskWorkspaceListScopeID == nil,
        list.selectedRow >= current
      {
        rowsAheadOfDestinations = list.selectedRow - current
      }
      guard let ahead = rowsAheadOfDestinations else {
        return "the scenario has to start on a workspace with a sidebar row, not \(store.selection.rawValue)"
      }
      guard ahead + index < list.numberOfRows else { return "the sidebar list has no row for \(destination.rawValue)" }
      list.selectRowIndexes([ahead + index], byExtendingSelection: false)
      return nil
    }

    @MainActor private static var rowsAheadOfDestinations: Int?

    @MainActor
    private static func firstDescendant<V: NSView>(of view: NSView, as type: V.Type) -> V? {
      if let match = view as? V { return match }
      for subview in view.subviews {
        if let match = firstDescendant(of: subview, as: type) { return match }
      }
      return nil
    }

    @MainActor
    private static func toggleSidebar(in window: NSWindow, probe: DebugFrameProbe) async {
      guard let controller = sidebarController(in: window.contentView) else {
        emitProbeLine("LORVEX_FRAME_PROBE_ERROR=no split view with a sidebar")
        return
      }
      for round in 1...4 {
        for step in ["hide", "show"] {
          probe.mark("\(step).\(round)")
          controller.toggleSidebar(nil)
          await pause(0.9)
        }
      }
    }

    /// The split view controller that owns the window's sidebar: the one a
    /// `NavigationSplitView` builds, found through its split view's delegate.
    @MainActor
    private static func sidebarController(in view: NSView?) -> NSSplitViewController? {
      guard let view else { return nil }
      if let split = view as? NSSplitView, let controller = split.delegate as? NSSplitViewController,
        controller.splitViewItems.contains(where: { $0.behavior == .sidebar })
      {
        return controller
      }
      for subview in view.subviews {
        if let controller = sidebarController(in: subview) { return controller }
      }
      return nil
    }

    /// The tasks the store's current workspace lists first: Today's unfinished
    /// tasks, or the Tasks workspace's open ones.
    @MainActor
    private static func openTasks(in store: AppStore) -> [LorvexTask] {
      store.selection == .tasks
        ? store.taskWorkspaceOpenTasks
        : store.today.tasks.filter { $0.status.isActionable }
    }

    @MainActor
    private static func openInspector(_ store: AppStore, probe: DebugFrameProbe) async {
      guard let task = openTasks(in: store).first else {
        emitProbeLine("LORVEX_FRAME_PROBE_ERROR=no task to open")
        return
      }
      for round in 1...4 {
        probe.mark("open.\(round)")
        if store.selection == .tasks {
          store.selectOnlyTaskInWorkspace(task.id)
        } else {
          store.selectOnlyTodayTask(task.id)
        }
        await pause(0.9)
        probe.mark("close.\(round)")
        store.dismissOpenInspector()
        await pause(0.9)
      }
    }

    @MainActor
    private static func completeTasks(_ store: AppStore, probe: DebugFrameProbe) async {
      let tasks = Array(openTasks(in: store).prefix(3))
      guard !tasks.isEmpty else {
        emitProbeLine("LORVEX_FRAME_PROBE_ERROR=no task to complete")
        return
      }
      for (index, task) in tasks.enumerated() {
        probe.mark("complete.\(index + 1)")
        await store.toggleTaskCompletion(task)
        // Past the step's window, within the hold, which each completion restarts.
        await pause(0.8)
      }
      if !store.todayStorage.completionHold.isEmpty {
        probe.mark("leave")
        store.releaseTodayCompletionHold()
        await pause(1)
      }
      for (index, task) in tasks.enumerated() {
        guard let done = try? await store.core.loadTask(id: task.id) else { continue }
        probe.mark("reopen.\(index + 1)")
        await store.toggleTaskCompletion(done)
        await pause(1)
      }
    }

    @MainActor
    private static func switchLists(_ store: AppStore, in window: NSWindow, probe: DebugFrameProbe) async {
      let lists = Array(store.orderedLists.prefix(4))
      guard lists.count >= 2 else {
        emitProbeLine("LORVEX_FRAME_PROBE_ERROR=the store has fewer than two lists")
        return
      }
      guard
        let sidebar = sidebarController(in: window.contentView)?.splitViewItems
          .first(where: { $0.behavior == .sidebar })?.viewController.view,
        let table = firstDescendant(of: sidebar, as: NSTableView.self)
      else {
        emitProbeLine("LORVEX_FRAME_PROBE_ERROR=the window has no sidebar list")
        return
      }
      // The lists follow the plan section's destinations, after however many
      // rows the list puts between them, which selecting each candidate row
      // until the first list opens finds. This also opens the first list once
      // before the measured steps.
      let destinations = SidebarSelection.sidebarGroups.first?.items ?? []
      guard let current = destinations.firstIndex(of: store.selection), table.selectedRow >= current else {
        emitProbeLine("LORVEX_FRAME_PROBE_ERROR=the scenario has to start on a workspace with a sidebar row")
        return
      }
      let afterPlan = table.selectedRow - current + destinations.count
      var firstListRow: Int?
      for candidate in afterPlan..<max(afterPlan, min(afterPlan + 3, table.numberOfRows)) {
        table.selectRowIndexes([candidate], byExtendingSelection: false)
        await pause(0.8)
        if store.taskWorkspaceListScopeID == lists[0].id {
          firstListRow = candidate
          break
        }
      }
      guard let firstListRow else {
        emitProbeLine("LORVEX_FRAME_PROBE_ERROR=no sidebar row after the destinations opened the first list")
        return
      }
      // Each round starts from the second list, since the first is open.
      for round in 1...3 {
        for index in Array(lists.indices.dropFirst()) + [0] {
          let list = lists[index]
          let row = firstListRow + index
          let step = "list\(index + 1).\(round)"
          // The last round leaves each list scrolled to its bottom, so the
          // line after it shows whether the next list starts at its top.
          var scrolledFrom: Double?
          if round == 3, let scrollView = taskScrollView(in: window, besides: table) {
            scrolledFrom = scrollToBottom(scrollView)
            await pause(0.2)
          }
          probe.mark(step)
          let start = CACurrentMediaTime()
          table.selectRowIndexes([row], byExtendingSelection: false)
          var shown: Double?
          while CACurrentMediaTime() - start < 0.75 {
            if store.selection == .tasks, store.taskWorkspaceListScopeID == list.id, store.taskWorkspaceHasLoaded {
              await withCheckedContinuation { done in MainRunLoop.afterNextCommit { done.resume() } }
              shown = (CACurrentMediaTime() - start) * 1000
              break
            }
            try? await Task.sleep(for: .milliseconds(2))
          }
          let offset = taskScrollView(in: window, besides: table).map(offsetFromTop)
          emitProbeLine(
            "LISTPROBE|\(step)|shown_ms=\(shown.map { String(format: "%.1f", $0) } ?? "none")"
              + "|scrolled_from=\(scrolledFrom.map { String(format: "%.0f", $0) } ?? "-")"
              + "|offset=\(offset.map { String(format: "%.0f", $0) } ?? "-")")
          await pause(max(0, 0.8 - (CACurrentMediaTime() - start)))
          if store.taskWorkspaceListScopeID != list.id {
            emitProbeLine("LORVEX_FRAME_PROBE_ERROR=the sidebar did not open list \(index + 1)")
            return
          }
        }
      }
    }

    /// The window's task list: its largest scroll view other than the
    /// sidebar's.
    @MainActor
    private static func taskScrollView(in window: NSWindow, besides sidebar: NSTableView) -> NSScrollView? {
      var found: [NSScrollView] = []
      func collect(_ view: NSView) {
        if let scrollView = view as? NSScrollView, scrollView !== sidebar.enclosingScrollView,
          !(scrollView.documentView is NSTableView)
        {
          found.append(scrollView)
        }
        view.subviews.forEach(collect)
      }
      window.contentView.map(collect)
      return found.max { $0.frame.width * $0.frame.height < $1.frame.width * $1.frame.height }
    }

    /// How far, in points, `scrollView` shows below the top of its content.
    @MainActor
    private static func offsetFromTop(_ scrollView: NSScrollView) -> Double {
      guard let document = scrollView.documentView else { return 0 }
      let visible = scrollView.contentView.bounds
      return document.isFlipped ? visible.minY : document.frame.height - visible.maxY
    }

    /// Scrolls `scrollView` to the bottom of its content and returns how far
    /// that is below its top.
    @MainActor
    private static func scrollToBottom(_ scrollView: NSScrollView) -> Double {
      guard let document = scrollView.documentView else { return 0 }
      let travel = max(0, document.frame.height - scrollView.contentView.bounds.height)
      scrollView.contentView.scroll(to: NSPoint(x: 0, y: document.isFlipped ? travel : 0))
      scrollView.reflectScrolledClipView(scrollView.contentView)
      return offsetFromTop(scrollView)
    }

    @MainActor
    private static func captureTasks(_ store: AppStore, probe: DebugFrameProbe) async {
      let destination: InlineCaptureDestination = store.selection == .tasks ? .inbox : .today
      for round in 1...4 {
        probe.mark("add.\(round)")
        await store.createInlineTask("Frame probe task \(round)", destination: destination)
        await pause(1)
      }
    }
  }
#endif
