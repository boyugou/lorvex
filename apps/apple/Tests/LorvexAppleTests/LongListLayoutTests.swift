#if os(macOS)
  import AppKit
  import LorvexCore
  import SwiftUI
  import Testing

  @testable import LorvexApple
  @testable import LorvexMobile

  /// Lists without a limit, on screens that open often, build the rows on screen
  /// and not every row: a day with hundreds of finished tasks once held the main
  /// thread for seconds each time Today opened.
  @Suite(.serialized)
  @MainActor
  final class LongListLayoutTests {
    private static let width: CGFloat = 640
    private let suite = "com.lorvex.tests.long-lists.\(UUID().uuidString)"
    private let defaults: UserDefaults

    init() throws { defaults = try #require(UserDefaults(suiteName: suite)) }

    deinit { UserDefaults.standard.removePersistentDomain(forName: suite) }

    private func tasks(_ count: Int, status: LorvexTask.Status = .open) -> [LorvexTask] {
      (0..<count).map { index in
        LorvexTask(
          id: "row-\(index)",
          title: index % 3 == 1
            ? "Send the notes about the venue and the guest list to everyone who asked for them last week \(index)"
            : "Send the notes \(index)",
          notes: "", priority: .p2, status: status, dueDate: nil, estimatedMinutes: index % 4 == 0 ? 20 : nil,
          tags: index % 5 == 0 ? ["work"] : [])
      }
    }

    private func store(open: Int = 0, done: Int = 0) throws -> AppStore {
      let store = AppStore(
        core: try makeInMemoryCore(), widgetSnapshotPublisher: NoopWidgetSnapshotPublisher(), defaults: defaults)
      show(open, in: store)
      store.doneTodayTasks = tasks(done, status: .completed)
      return store
    }

    private func show(_ count: Int, in store: AppStore) {
      var today = store.today
      today.tasks = tasks(count)
      store.today = today
    }

    private func today(_ store: AppStore) -> some View {
      LorvexScrollView { TodayColumn(store: store, content: store.todayColumnContent(at: Date())) }
        .frame(width: Self.width, height: 700)
    }

    private func strip(_ count: Int) -> some View {
      MobileCalendarAllDayStrip(
        columns: [
          CalendarGridDay(
            date: Date(), dayKey: "2026-12-22", timedBlocks: [], allDayEvents: [], scheduledTasks: tasks(count))
        ],
        logicalDay: "2026-12-22", gutterWidth: 50, pageWidth: 360, eventColor: { _ in .blue }, onTapEvent: { _ in },
        deletion: .inert, onTapTask: { _ in }, onToggleTask: { _ in }, onDropTask: { _, _ in }
      )
      .frame(width: 360)
    }

    private func allDayOverflow(_ count: Int) -> some View {
      CalendarAllDayOverflow(
        date: "Dec 22", events: [], tasks: tasks(count), selectEvent: { _ in }, openTask: { _ in })
    }

    private func dayAgenda(_ count: Int) -> some View {
      CalendarDayAgenda(
        date: "Dec 22", rows: tasks(count).map { .init(.task($0), day: "2026-12-22") }, selectEvent: { _ in },
        openTask: { _ in })
    }

    private func host(_ view: some View) -> (panel: NSPanel, view: NSView) {
      let panel = NSPanel(
        contentRect: NSRect(x: -20_000, y: -20_000, width: Self.width, height: 700),
        styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
      panel.isReleasedWhenClosed = false
      let host = NSHostingView(rootView: view)
      panel.contentView = host
      panel.orderBack(nil)
      host.layoutSubtreeIfNeeded()
      panel.displayIfNeeded()
      return (panel, host)
    }

    /// How many AppKit views `view` has after its first layout. A row that is
    /// built brings at least one; the time to open would also depend on the
    /// build and on what else the machine runs.
    private func viewCount(_ view: some View) -> Int {
      func count(_ view: NSView) -> Int { view.subviews.reduce(1) { $0 + count($1) } }
      let shown = host(view)
      defer { shown.panel.close() }
      return count(shown.view)
    }

    private func expectOnlyVisibleRows(
      _ name: Comment, _ list: (Int) throws -> some View, sourceLocation: SourceLocation = #_sourceLocation
    ) throws {
      let (short, long) = (viewCount(try list(400)), viewCount(try list(800)))
      #expect(short > 20 && long < short + 100, name, sourceLocation: sourceLocation)
    }

    @Test("A long list builds only the rows on screen")
    func opening() throws {
      try #require(!(try store()).isTodayDoneCollapsed)
      try expectOnlyVisibleRows("Done in Today", { self.today(try self.store(done: $0)) })
      try expectOnlyVisibleRows("Menu bar panel", { self.menu(try self.store(open: $0)) })
      try expectOnlyVisibleRows("All-day strip", { self.strip($0) })
      try expectOnlyVisibleRows("All-day popover", { self.allDayOverflow($0) })
      try expectOnlyVisibleRows("Day popover", { self.dayAgenda($0) })
    }

    // Measure final sizes, even when offscreen panels receive no animation frames.
    private func menu(_ store: AppStore) -> some View {
      MenuBarStatusView(capture: QuickCaptureModel(store: store, surface: .menuBar))
        .defaultAppStorage(defaults)
        .transaction { $0.disablesAnimations = true }
    }

    @Test("The menu bar panel's height follows its rows")
    func panelHeight() async throws {
      let live = try store(open: 11)
      let shown = host(menu(live))
      defer { shown.panel.close() }
      for count in [11, 4, 9, 40, 2] {
        show(count, in: live)
        let fresh = host(menu(try store(open: count)))
        defer { fresh.panel.close() }
        let follows = try await waitUntil {
          shown.view.layoutSubtreeIfNeeded()
          fresh.view.layoutSubtreeIfNeeded()
          return shown.view.fittingSize.height == fresh.view.fittingSize.height
        }
        let actual = shown.view.fittingSize.height
        let expected = fresh.view.fittingSize.height
        #expect(follows, "\(count) tasks, live height \(actual), fresh height \(expected)")
      }
    }

    @Test("End reaches the last finished task")
    func lastRow() async throws {
      let store = try store(open: 3, done: 200)
      var proxy: ScrollViewProxy?
      let shown = host(
        ScrollViewReader { reader in
          self.today(store).onAppear { proxy = reader }
        })
      defer { shown.panel.close() }
      #expect(try await waitUntil { proxy != nil })
      let last = try #require(store.todayArrowKeyStops().ids.last)
      #expect(last == "row-199")
      try #require(proxy).scrollTo(last, anchor: nil)
      let scroll = try #require(findScroll(in: shown.view))
      let document = try #require(scroll.documentView)
      let reached = try await waitUntil {
        document.bounds.height > 5_000 && document.bounds.height - scroll.documentVisibleRect.maxY < 60
      }
      #expect(reached, "at \(scroll.documentVisibleRect.maxY) of \(document.bounds.height)")
    }

    private func waitUntil(_ condition: () -> Bool) async throws -> Bool {
      for _ in 0..<1_000 {
        if condition() { return true }
        try await Task.sleep(for: .milliseconds(20))
      }
      return condition()
    }

    private func findScroll(in view: NSView) -> NSScrollView? {
      if let scroll = view as? NSScrollView { return scroll }
      return view.subviews.lazy.compactMap { self.findScroll(in: $0) }.first
    }
  }
#endif
