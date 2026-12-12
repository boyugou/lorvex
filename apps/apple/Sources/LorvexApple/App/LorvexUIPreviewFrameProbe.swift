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
    /// is the state a click sets. The probe's window is the only main window
    /// while it measures.
    ///
    /// Scenarios, each on `<workspace>` (`today` when none is named):
    /// - `workspaces`: opens Calendar, All Tasks, Review, Habits, Memory, and
    ///   Today in turn, three rounds, 0.8 s apart. The first round is each
    ///   workspace's first visit in the process, except Today's, which the
    ///   window opened on.
    /// - `sidebar`: hides and shows the sidebar four times through the split
    ///   view's own toggle, the action the toolbar button sends.
    /// - `inspector`: opens the first task's inspector and closes it, four
    ///   times.
    /// - `complete`: completes three tasks one after another, then reopens
    ///   them.
    /// - `capture`: adds four tasks through the workspace's quick-add path.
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
    static func runFrameProbeIfRequested(store: AppStore, settings: AppSettingsStore) {
      guard let request = frameProbeRequest else { return }
      Task { @MainActor in
        try? await Task.sleep(for: .seconds(2))
        let window = makeTourWindow(store: store, settings: settings)
        window.orderFrontRegardless()
        closeOtherMainWindows(keeping: window)
        try? await Task.sleep(for: .seconds(3))
        if request.workspace != .today {
          store.navigateToWorkspace(request.workspace)
          try? await Task.sleep(for: .seconds(2))
        }
        let probe = DebugFrameProbe()
        probe.begin(in: window)
        let label = "\(request.scenario):\(request.workspace.rawValue)"
        switch request.scenario {
        case "workspaces": await switchWorkspaces(store, probe: probe)
        case "sidebar": await toggleSidebar(in: window, probe: probe)
        case "inspector": await openInspector(store, probe: probe)
        case "complete": await completeTasks(store, probe: probe)
        case "capture": await captureTasks(store, probe: probe)
        default: emitProbeLine("LORVEX_FRAME_PROBE_ERROR=unknown scenario \(request.scenario)")
        }
        // The last change finishes drawing.
        await pause(1)
        for line in probe.end(scenario: label) { emitProbeLine(line) }
        emitProbeLine("LORVEX_FRAME_PROBE_DONE")
        exit(EXIT_SUCCESS)
      }
    }

    /// Closes the window the app's own scene opened at launch. It draws the
    /// same store as the probe's window, so while it is open every change is
    /// laid out and drawn twice, which nobody with one main window pays for.
    @MainActor
    static func closeOtherMainWindows(keeping window: NSWindow) {
      for other in NSApp.windows
      where other !== window && other.isVisible && other.styleMask.contains(.titled) {
        other.close()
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
    private static func switchWorkspaces(_ store: AppStore, probe: DebugFrameProbe) async {
      for round in 1...3 {
        for destination in [SidebarSelection.calendar, .tasks, .reviews, .habits, .memory, .today] {
          probe.mark("\(destination.rawValue).\(round)")
          store.navigateToWorkspace(destination)
          await pause(0.8)
        }
      }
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
