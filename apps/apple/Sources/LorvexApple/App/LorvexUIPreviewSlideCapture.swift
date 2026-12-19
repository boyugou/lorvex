#if DEBUG
  import AppKit
  import LorvexCore

  extension LorvexUIPreview {
    /// `-uiPreviewSlideCapture <scenario>` makes a `--ui-preview` run close
    /// the main window's inspector itself, four times, so that a capture
    /// driver (`script/ui_slide_capture_macos.sh`) can photograph what the
    /// inspector shows while it slides out. Before each close it prints
    /// `LORVEX_SLIDE_READY=<step>` and waits for `<step>.ack` in the
    /// `-uiPreviewAckDir` directory, the sign that the driver has started
    /// shooting; it then waits 0, 70, 140 or 210 ms, so the frames of the four
    /// closes fall at different points of the slide, and closes. Once the
    /// window has settled it prints `LORVEX_SLIDE_SETTLED=<step>` and waits
    /// for `<step>-end.ack`. It ends with `LORVEX_SLIDE_CAPTURE_DONE`, or
    /// `LORVEX_SLIDE_CAPTURE_ERROR=<reason>`, and exits. The run never
    /// activates. SwiftUI opens the `Window` scene's window only once the app
    /// activates, so where it has not, the run draws the main window's view
    /// in a window of its own, as the tour does (``makeTourWindow(store:settings:)``).
    /// Either window gets the tour's size.
    ///
    /// Scenarios:
    /// - `close`: a task open on All Tasks closes as Escape closes it.
    /// - `close-habit`: a habit open on Habits closes the same way.
    /// - `sidebar`: on a display simulated as too narrow for three columns
    ///   (``simulatedScreenWidth``), where a task open on Today has taken the
    ///   sidebar's place, the sidebar is shown again through the split view's
    ///   own toggle.
    /// - `workspace`: with a task open on Today, Habits is picked in the
    ///   sidebar. `workspace-rapid` makes the pick during the opening.
    /// - `enter-calendar` and `enter-reviews`: from Today, with no inspector
    ///   open, Calendar or Review is picked in the sidebar, so the bursts show
    ///   the window's toolbar and the page's header as the workspace arrives.
    static var slideCaptureScenario: String? {
      let arguments = CommandLine.arguments
      guard let index = arguments.firstIndex(of: "-uiPreviewSlideCapture"), index + 1 < arguments.count
      else { return nil }
      return arguments[index + 1]
    }

    /// The visible screen width the main window reports to its layout in
    /// place of its screen's, while a slide capture simulates a display too
    /// narrow for three columns; nil otherwise.
    @MainActor static var simulatedScreenWidth: CGFloat?

    /// The width of the simulated narrow display, the one the narrow-screen
    /// layout tests use: too narrow for the sidebar, a workspace and a task's
    /// inspector side by side.
    private static let narrowScreenWidth: CGFloat = 1_147

    @MainActor
    static func runSlideCaptureIfRequested(store: AppStore, settings: AppSettingsStore) {
      guard let scenario = slideCaptureScenario else { return }
      Task { @MainActor in
        try? await Task.sleep(for: .seconds(2))
        let window =
          NSApp.windows.first(where: { $0.isVisible && $0.styleMask.contains(.titled) })
          ?? makeTourWindow(store: store, settings: settings)
        var content = tourWindowContentRect
        if scenario == "sidebar" {
          simulatedScreenWidth = narrowScreenWidth
          content.size.width = narrowScreenWidth
        }
        window.setFrame(window.frameRect(forContentRect: content), display: true)
        window.orderFrontRegardless()
        emitSlideLine("LORVEX_UI_PREVIEW_WINDOW=\(window.windowNumber)")
        try? await Task.sleep(for: .seconds(3))
        if let problem = await prepare(scenario, store: store, window: window) { fail(problem) }
        for (round, offset) in [0, 70, 140, 210].enumerated() {
          let step = "\(scenario)-\(round + 1)"
          if !entersWorkspace(scenario) {
            if let problem = await openSubject(scenario, store: store) { fail(problem) }
            try? await Task.sleep(for: scenario == "workspace-rapid" ? .milliseconds(90) : .seconds(1.5))
            guard store.isMainInspectorOpen else { fail("the inspector did not open for \(step)") }
          }
          emitSlideLine("LORVEX_SLIDE_READY=\(step)")
          await waitForAcknowledgement(step)
          try? await Task.sleep(for: .milliseconds(offset))
          if let problem = close(scenario, store: store, window: window) { fail(problem) }
          try? await Task.sleep(for: .seconds(1.5))
          emitSlideLine("LORVEX_SLIDE_SETTLED=\(step)")
          await waitForAcknowledgement("\(step)-end")
          if let problem = await restore(scenario, store: store, window: window) { fail(problem) }
        }
        emitSlideLine("LORVEX_SLIDE_CAPTURE_DONE")
        exit(EXIT_SUCCESS)
      }
    }

    /// Opens the workspace the scenario starts on. Returns what stopped it.
    @MainActor
    private static func prepare(_ scenario: String, store: AppStore, window: NSWindow) async -> String? {
      switch scenario {
      case "close": store.navigateToWorkspace(.tasks)
      case "close-habit": store.navigateToWorkspace(.habits)
      case "sidebar", "workspace", "workspace-rapid", "enter-calendar", "enter-reviews":
        store.navigateToWorkspace(.today)
      default: return "unknown scenario \(scenario)"
      }
      try? await Task.sleep(for: .seconds(2))
      return nil
    }

    /// Opens the scenario's subject in the inspector. Returns what stopped it.
    @MainActor
    private static func openSubject(_ scenario: String, store: AppStore) async -> String? {
      if scenario == "close-habit" {
        guard let habit = store.habits?.habits.first(where: { !$0.archived }) else { return "no habit to open" }
        store.selectedHabitID = habit.id
        return nil
      }
      guard let task = openTasks(in: store).first else { return "no task to open" }
      if store.selection == .tasks {
        store.selectOnlyTaskInWorkspace(task.id)
      } else {
        store.selectOnlyTodayTask(task.id)
      }
      return nil
    }

    /// Makes the scenario's close. Returns what stopped it.
    @MainActor
    private static func close(_ scenario: String, store: AppStore, window: NSWindow) -> String? {
      switch scenario {
      case "sidebar":
        guard let controller = sidebarController(in: window.contentView) else {
          return "no split view with a sidebar"
        }
        controller.toggleSidebar(nil)
        return nil
      case "workspace", "workspace-rapid":
        return pick(.habits, inSidebarOf: window, store: store)
      case "enter-calendar":
        return pick(.calendar, inSidebarOf: window, store: store)
      case "enter-reviews":
        return pick(.reviews, inSidebarOf: window, store: store)
      default:
        store.closeOpenInspector()
        return nil
      }
    }

    /// Returns the window to where the next round starts. Returns what
    /// stopped it.
    @MainActor
    private static func restore(_ scenario: String, store: AppStore, window: NSWindow) async -> String? {
      if scenario == "workspace" || scenario == "workspace-rapid" {
        guard store.selection == .habits, !store.isMainInspectorOpen,
          store.mainWindowLayout?.inspectorRestsClosed == true
        else { return "the workspace switch did not finish with the inspector closed" }
      } else if !entersWorkspace(scenario) {
        return nil
      }
      let problem = pick(.today, inSidebarOf: window, store: store)
      try? await Task.sleep(for: .seconds(1.5))
      return problem
    }

    /// Whether the scenario captures a workspace arriving rather than an
    /// inspector leaving.
    private static func entersWorkspace(_ scenario: String) -> Bool {
      scenario.hasPrefix("enter-")
    }

    /// Waits until the driver creates `<name>.ack`, for up to 30 seconds; at
    /// once when no driver is listening.
    private static func waitForAcknowledgement(_ name: String) async {
      guard let directory = captureAckDirectory else { return }
      let marker = directory.appendingPathComponent("\(name).ack")
      let deadline = ContinuousClock.now.advanced(by: .seconds(30))
      while ContinuousClock.now < deadline {
        if FileManager.default.fileExists(atPath: marker.path) { return }
        try? await Task.sleep(for: .milliseconds(5))
      }
      emitSlideLine("LORVEX_SLIDE_UNACKED=\(name)")
    }

    private static func fail(_ reason: String) -> Never {
      emitSlideLine("LORVEX_SLIDE_CAPTURE_ERROR=\(reason)")
      exit(EXIT_FAILURE)
    }

    private static func emitSlideLine(_ line: String) {
      print(line)
      fflush(stdout)
    }
  }
#endif
