#if os(macOS)
  import AppKit
  import LorvexCore
  import SwiftUI
  import Testing

  @testable import LorvexApple

  /// How long the main thread is busy when a workspace opens, a task's inspector
  /// opens, or a task is completed, in the main window's own views.
  ///
  /// The window is a panel outside every screen, so nothing appears on the
  /// desktop. The figures cover SwiftUI's update, layout and drawing, not
  /// the display. `script/macos_responsiveness.sh` measures frames in a window
  /// on screen.
  ///
  /// Runs only with `LORVEX_BENCH=1`:
  /// `LORVEX_BENCH=1 script/verify_swift.sh --filter WorkspaceLatencyBenchmarks`.
  /// `LORVEX_BENCH_ONLY=calendar` opens that workspace and Today in turn, for a
  /// profiler to attach to; `LORVEX_BENCH_ROUNDS` sets how often.
  @Suite(.enabled(if: ProcessInfo.processInfo.environment["LORVEX_BENCH"] == "1"), .serialized)
  @MainActor
  struct WorkspaceLatencyBenchmarks {
    private static let environment = ProcessInfo.processInfo.environment
    private static let taskSteps = [
      "inspector.open", "inspector.close", "complete.today", "reopen.today", "complete.tasks", "reopen.tasks",
    ]

    @Test("Opening a workspace and a task on the sample day")
    func sampleDay() async throws {
      try await measure("sample", core: try await LorvexPreviewCoreFactory.makeUIPreviewSeeded(todaySchedule: true))
    }

    /// A long backlog beside a year of meetings, and a day on which a thousand
    /// tasks were finished.
    @Test(
      "Opening a workspace and a task on a full store",
      arguments: [
        StoreLatencyBenchmarks.Profile(
          name: "backlog", openTasks: 400, completedTasks: 20, habits: 8, habitDays: 30, events: 1_000),
        StoreLatencyBenchmarks.Profile(
          name: "longDay", openTasks: 40, completedTasks: 1_000, habits: 8, habitDays: 30, events: 100),
      ])
    func full(_ profile: StoreLatencyBenchmarks.Profile) async throws {
      let directory = FileManager.default.temporaryDirectory
        .appendingPathComponent("lorvex-workspace-bench-\(UUID().uuidString)", isDirectory: true)
      try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
      defer { try? FileManager.default.removeItem(at: directory) }
      let core = SwiftLorvexCoreService(databasePath: directory.appendingPathComponent("db.sqlite").path)
      try await StoreLatencyBenchmarks.seed(core, profile)
      try await measure(profile.name, core: core)
    }

    private func measure(_ profile: String, core: any LorvexCoreServicing) async throws {
      let suite = "com.lorvex.tests.workspaces.\(UUID().uuidString)"
      let defaults = try #require(UserDefaults(suiteName: suite))
      defer { defaults.removePersistentDomain(forName: suite) }
      let store = AppStore(
        core: core, widgetSnapshotPublisher: NoopWidgetSnapshotPublisher(), defaults: defaults)
      await store.refresh()

      let frame = NSRect(x: -20_000, y: -20_000, width: 1440, height: 900)
      let window = OffscreenPanel(
        contentRect: frame,
        styleMask: [.titled, .resizable, .fullSizeContentView, .nonactivatingPanel], backing: .buffered, defer: false)
      window.isReleasedWhenClosed = false
      window.titleVisibility = .hidden
      window.titlebarAppearsTransparent = true
      window.toolbarStyle = .unified
      window.appearance = NSAppearance(named: .aqua)
      defer { window.close() }
      let host = NSHostingView(
        rootView: ContentView(store: store, settings: AppSettingsStore(defaults: defaults))
          .tint(.accentColor)
          .lorvexClockLocale()
          .lorvexProductTimeZone(from: store)
          .defaultAppStorage(defaults))
      host.sceneBridgingOptions = [.toolbars]
      host.sizingOptions = [.minSize]
      window.contentView = host
      // A titled window starts on a screen, and its content sizes it.
      window.setFrame(frame, display: false)
      try #require(!NSScreen.screens.contains { $0.frame.intersects(window.frame) })
      window.orderBack(nil)
      try #require(!NSScreen.screens.contains { $0.frame.intersects(window.frame) })
      try await Task.sleep(for: .milliseconds(500))
      window.setFrame(frame, display: true)
      try await Task.sleep(for: .milliseconds(1000))
      try #require(window.frame == frame, "The window is \(window.frame)")

      if let directory = Self.environment["LORVEX_SCRATCH_DIR"] {
        for (name, destination) in [
          ("calendar", SidebarSelection.calendar), ("tasks", .tasks), ("reviews", .reviews), ("habits", .habits),
          ("today", .today),
        ] {
          store.navigateToWorkspace(destination)
          try await Task.sleep(for: .milliseconds(800))
          let content = try #require(host.superview)
          let bitmap = try #require(content.bitmapImageRepForCachingDisplay(in: content.bounds))
          content.cacheDisplay(in: content.bounds, to: bitmap)
          let png = try #require(bitmap.representation(using: .png, properties: [:]))
          try png.write(to: URL(fileURLWithPath: directory).appendingPathComponent("\(profile)-\(name).png"))
        }
      }

      let meter = MainThreadMeter()
      let all: [(String, SidebarSelection)] = [
        ("calendar", .calendar), ("tasks", .tasks), ("reviews", .reviews), ("habits", .habits),
        ("memory", .memory), ("today", .today),
      ]
      let only = Self.environment["LORVEX_BENCH_ONLY"]
      let steps = only.map { only in all.filter { $0.0 == only || $0.0 == "today" } } ?? all
      let rounds = Self.environment["LORVEX_BENCH_ROUNDS"].flatMap { Int($0) } ?? 9
      var samples: [String: [MainThreadMeter.Sample]] = [:]
      for _ in 0..<rounds {
        for (name, destination) in steps {
          samples[name, default: []].append(
            try await meter.measure { store.navigateToWorkspace(destination) })
        }
      }
      if only == nil {
        let task = try #require(store.today.tasks.first)
        for _ in 0..<rounds {
          samples["inspector.open", default: []].append(
            try await meter.measure { store.selectedTaskID = task.id })
          samples["inspector.close", default: []].append(
            try await meter.measure { store.selectedTaskID = nil })
        }
        for (name, destination) in [("today", SidebarSelection.today), ("tasks", .tasks)] {
          store.navigateToWorkspace(destination)
          try await Task.sleep(for: .milliseconds(600))
          for _ in 0..<rounds {
            samples["complete.\(name)", default: []].append(
              try await meter.measure { Task { await store.toggleTaskCompletion(task) } })
            let done = try #require(try await core.loadTask(id: task.id))
            samples["reopen.\(name)", default: []].append(
              try await meter.measure { Task { await store.toggleTaskCompletion(done) } })
          }
        }
      }
      for name in steps.map(\.0) + (only == nil ? Self.taskSteps : []) {
        guard let measured = samples[name], let first = measured.first else { continue }
        let later = measured.dropFirst()
        func median(_ value: (MainThreadMeter.Sample) -> Double) -> String {
          let sorted = later.map(value).sorted()
          return String(format: "%.0f", sorted[sorted.count / 2])
        }
        print(
          "[BENCH] workspace.\(name) @ \(profile): longest \(median(\.longest)) ms, busy \(median(\.busy)) ms"
            + String(format: " (first visit %.0f, %.0f)", first.longest, first.busy))
      }
    }
  }

  /// A window with the main window's toolbar that AppKit leaves where it is put.
  private final class OffscreenPanel: NSPanel {
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
  }

  /// Times the main run loop's work between two waits.
  @MainActor
  private final class MainThreadMeter {
    struct Sample {
      var longest = 0.0
      var busy = 0.0
    }

    private var sample = Sample()
    private var woke: DispatchTime?

    func measure(_ action: () -> Void) async throws -> Sample {
      sample = Sample()
      woke = nil
      let observer = CFRunLoopObserverCreateWithHandler(
        nil, CFRunLoopActivity.afterWaiting.rawValue | CFRunLoopActivity.beforeWaiting.rawValue, true, 0
      ) { [weak self] _, activity in
        MainActor.assumeIsolated { self?.note(activity) }
      }
      CFRunLoopAddObserver(CFRunLoopGetMain(), observer, .commonModes)
      defer { CFRunLoopRemoveObserver(CFRunLoopGetMain(), observer, .commonModes) }
      woke = .now()
      action()
      try await Task.sleep(for: .milliseconds(450))
      return sample
    }

    private func note(_ activity: CFRunLoopActivity) {
      if activity == .afterWaiting {
        woke = .now()
      } else if let woke {
        let stretch = Double(DispatchTime.now().uptimeNanoseconds - woke.uptimeNanoseconds) / 1_000_000
        sample.longest = max(sample.longest, stretch)
        sample.busy += stretch
        self.woke = nil
      }
    }
  }
#endif
