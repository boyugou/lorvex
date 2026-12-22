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

    /// The shortest of several openings, in milliseconds.
    private func openingTimes(_ short: () -> some View, _ long: () -> some View) -> (short: Double, long: Double) {
      func open(_ view: some View) -> Double {
        let start = DispatchTime.now().uptimeNanoseconds
        let panel = host(view).panel
        defer { panel.close() }
        return Double(DispatchTime.now().uptimeNanoseconds - start) / 1_000_000
      }
      var best = (short: Double.infinity, long: Double.infinity)
      for _ in 0..<4 {
        best.short = min(best.short, open(short()))
        best.long = min(best.long, open(long()))
      }
      return best
    }

    @Test("A long list opens about as fast as a short one")
    func opening() throws {
      let (few, many) = (try store(done: 20), try store(done: 800))
      try #require(!many.isTodayDoneCollapsed)
      let done = openingTimes({ today(few) }, { today(many) })
      #expect(done.long < done.short * 5, "Done in Today: \(done)")

      let (light, heavy) = (try store(open: 20), try store(open: 800))
      let panel = openingTimes({ MenuBarStatusView(store: light) }, { MenuBarStatusView(store: heavy) })
      #expect(panel.long < panel.short * 5, "Menu bar panel: \(panel)")

      let allDay = openingTimes({ strip(20) }, { strip(800) })
      #expect(allDay.long < allDay.short * 5, "All-day strip: \(allDay)")
    }

    @Test("The menu bar panel's height follows its rows")
    func panelHeight() async throws {
      let live = try store(open: 11)
      let shown = host(MenuBarStatusView(store: live))
      defer { shown.panel.close() }
      for count in [11, 4, 9, 40, 2] {
        show(count, in: live)
        try await Task.sleep(for: .milliseconds(500))
        let fresh = host(MenuBarStatusView(store: try store(open: count)))
        defer { fresh.panel.close() }
        #expect(shown.view.fittingSize.height == fresh.view.fittingSize.height, "\(count) tasks")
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
      try await Task.sleep(for: .milliseconds(200))
      let last = try #require(store.todayArrowKeyStops().ids.last)
      #expect(last == "row-199")
      try #require(proxy).scrollTo(last, anchor: nil)
      try await Task.sleep(for: .milliseconds(400))
      let scroll = try #require(findScroll(in: shown.view))
      let document = try #require(scroll.documentView)
      #expect(document.bounds.height > 5_000)
      #expect(document.bounds.height - scroll.documentVisibleRect.maxY < 60)
    }

    private func findScroll(in view: NSView) -> NSScrollView? {
      if let scroll = view as? NSScrollView { return scroll }
      return view.subviews.lazy.compactMap { self.findScroll(in: $0) }.first
    }
  }
#endif
