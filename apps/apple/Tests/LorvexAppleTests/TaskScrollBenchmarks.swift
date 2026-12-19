#if os(macOS)
  import AppKit
  import Darwin
  import LorvexCore
  import SwiftUI
  import Testing
  @testable import LorvexApple

  /// Run with LORVEX_SCROLL_BENCH=1 script/verify_swift.sh --filter TaskScrollBenchmarks.
  /// Exercise the production review lane and task rows without touching a
  /// user's store. Compare distributions on the same machine and build mode.
  /// An offscreen panel measures main-thread work, not display refresh rate.
  /// AppKit can move titled windows back onto a display. A stationary mouse
  /// then changes the hovered row and invalidates the pixel comparison.
  @MainActor
  struct TaskScrollBenchmarks {
    @Test
    func onlyTheDefaultQueueKeepsATenRowPreview() throws {
      let store = AppStore(core: try makeInMemoryCore(), widgetSnapshotPublisher: NoopWidgetSnapshotPublisher())
      let rows = store.taskWorkspaceStorage
      let view = TasksView(store: store)
      let tasks = (0...TasksView.reviewQueuePreviewLimit).map { index in
        LorvexTask(
          id: "row-\(index)", title: "Agenda", notes: "", priority: .p2, status: .open,
          dueDate: nil, estimatedMinutes: nil, tags: [])
      }
      rows.openTasks = tasks
      #expect(view.usesReviewQueuePreview)
      #expect(view.visibleReviewQueueTasks == Array(tasks.dropLast()))
      #expect(view.visibleOpenBacklogTasks == Array(tasks.suffix(1)))
      rows.openTasks.removeLast()
      #expect(view.visibleReviewQueueTasks == rows.openTasks)
      #expect(view.visibleOpenBacklogTasks.isEmpty)
      rows.listScopeID = "studio"
      rows.openTasks = tasks
      #expect(!view.usesReviewQueuePreview)
      #expect(view.visibleReviewQueueTasks == tasks)
      #expect(view.visibleOpenBacklogTasks.isEmpty)
    }

    // Exercise the geometry independently of the opt-in AppKit run.
    @Test
    func previewKeepsTheFirstSurvivingVisibleTask() {
      typealias Row = PreviewReadingPosition.Row
      func rows(_ ids: [String], width: CGFloat = 680) -> [Row] {
        var y: CGFloat = 4
        return ids.map { id in
          let height: CGFloat = id == "long" ? 82 : 65
          defer { y += height }
          return Row(id: id, frame: CGRect(x: 12, y: y, width: width, height: height))
        }
      }
      let original = rows(["first", "second", "third", "fourth"])
      let inserted = rows(["long", "first", "second", "third"])
      func target(_ after: [Row], at offset: CGFloat = 90) -> CGFloat? {
        PreviewReadingPosition.target(
          before: .init(rows: original, backlogStart: nil),
          after: .init(rows: after, backlogStart: nil), previousOffset: offset, offset: offset)
      }
      #expect(target(inserted) == 172)
      #expect(target(rows(["second", "third", "fourth"])) == 25)
      // If the partially visible second row leaves too, use the third
      // and clamp the result to the start of the list.
      #expect(target(rows(["third", "fourth"])) == 0)
      #expect(target(inserted, at: 0) == nil)
      #expect(target(inserted, at: -6) == nil)
      #expect(target(rows(["first", "second", "long", "third"])) == nil)
      #expect(target(rows(["third", "second", "first", "fourth"])) == nil)
      #expect(target(rows(["long", "first", "second"], width: 540)) == nil)
      #expect(target(rows(["long"])) == nil)
      #expect(target(original) == nil)
    }

    @Test
    func expandedQueueAccountsForTheHeaderOnce() {
      typealias Preview = PreviewReadingPosition.Preview
      func snapshot(_ ids: [String]) -> Preview {
        var y: CGFloat = 0
        let rows = ids.map { id in
          let frame = CGRect(x: 0, y: y, width: 650, height: id == "new" ? 82 : 65)
          y = frame.maxY
          return PreviewReadingPosition.Row(id: id, frame: frame)
        }
        return Preview(rows: rows, backlogStart: y + 33)
      }
      let original = snapshot(["a", "b", "c"])
      let inserted = snapshot(["new", "a", "b"])
      // At the disclosure the viewport still needs the whole 82 pt.
      // Just inside the lazy stack it has already moved by 65 pt.
      #expect(
        PreviewReadingPosition.target(
          before: original, after: inserted, previousOffset: 220, offset: 220) == 302)
      #expect(
        PreviewReadingPosition.target(
          before: original, after: inserted, previousOffset: 246, offset: 311) == 328)
      // The reverse can place us above the disclosure during layout.
      #expect(
        PreviewReadingPosition.target(
          before: inserted, after: original, previousOffset: 285, offset: 220) == 203)
      #expect(
        PreviewReadingPosition.target(
          before: original, after: snapshot(["short", "a", "b"]), previousOffset: 300, offset: 365) == nil)
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["LORVEX_SCROLL_BENCH"] == "1"))
    func readingPosition() async throws {
      let core = try makeInMemoryCore()
      let store = AppStore(core: core, widgetSnapshotPublisher: NoopWidgetSnapshotPublisher())
      let tasks = (0..<120).map { index -> LorvexTask in
        let text =
          index.isMultiple(of: 4)
          ? String(repeating: "Arrange a time for the product walkthrough ", count: 3) : "Prepare the agenda"
        return LorvexTask(
          id: "row-\(index)", title: "\(index) · \(text)", notes: "",
          priority: .p2, status: .open, dueDate: nil, estimatedMinutes: 25, tags: ["planning", "draft"])
      }
      // A single list shows all its rows even when it grows from ten to
      // eleven. Inserting above the viewport must keep the same title still.
      let cases: [(name: String, offset: Int, scoped: Bool, count: Int)] = [
        ("preview", 166, false, 120), ("expanded", 2655, false, 120),
        ("nearFold", 92, false, 120),
        ("atFold", 698, false, 120), ("pastFold", 739, false, 120),
        ("longInsertion", 2655, false, 120),
        ("eleven", 92, false, TasksView.reviewQueuePreviewLimit),
        ("unfold", 350, false, 120),
        ("single", 2655, true, 120), ("short", 92, true, 9),
        ("boundary", 92, true, TasksView.reviewQueuePreviewLimit),
        ("animated", 166, false, 120), ("top", 0, false, 120),
      ]
      for (name, offset, whole, length) in cases {
        let tall = name == "pastFold" || name == "longInsertion"
        let expanded = tall || ["expanded", "nearFold", "eleven", "atFold"].contains(name)
        let animate = tall || name == "animated" || name == "top"
        store.taskWorkspaceStorage.listScopeID = whole ? "test" : nil
        store.taskWorkspaceStorage.openTasks = Array(tasks.prefix(length))
        let backlog = ScrollFoldState(expanded: expanded)
        let root = ScrollFoldPage {
          let rows = store.taskWorkspaceStorage.openTasks
          let view = TasksView(store: store)
          let measured = view.usesReviewQueuePreview
          let limit = whole ? rows.count : TasksView.reviewQueuePreviewLimit
          return WorkspaceReviewList(
            taskNavigation: store.arrowKeyTaskNavigation(on: .taskWorkspace),
            previewIDs: measured ? rows.prefix(limit).map(\.id) : nil
          ) {
            TaskOpenRows(tasks: Array(rows.prefix(limit)), store: store, showsLoadMore: false)
            if !whole {
              TaskFoldSection(
                isExpanded: .constant(backlog.isOpen), title: "Backlog",
                tasks: Array(rows.dropFirst(limit)), pagedSections: [.open], store: store,
                accessibilityIdentifier: "test.backlog")
            }
          }
        }
        let window = NSPanel(
          contentRect: NSRect(x: -20000, y: -20000, width: 700, height: 390),
          styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: animate ? .darkAqua : .aqua)
        defer { window.close() }
        let host = NSHostingView(rootView: root.background(LorvexDesign.Palette.card))
        window.contentView = host
        window.orderBack(nil)
        try #require(!NSScreen.screens.contains { $0.frame.intersects(window.frame) })
        try await Task.sleep(for: .milliseconds(350))
        let scroll = try #require(findScroll(in: host))
        let clip = scroll.contentView
        if name == "animated" {
          // The preview still tracks visible tasks after the group closes.
          for open in [true, false] {
            withAnimation(LorvexDesign.Motion.quick) { backlog.isOpen = open }
            try await Task.sleep(for: .milliseconds(450))
            let height = try #require(scroll.documentView).bounds.height
            #expect((height > 2_000) == open)
          }
        }
        clip.scroll(to: CGPoint(x: 0, y: offset))
        scroll.reflectScrolledClipView(clip)
        // A lazy list may revise both its height estimate and its offset.
        // Compare the same rendered title area within this run, excluding
        // the changing scroll thumb. No reference image or user data.
        func capture(_ stage: String) async throws -> Data {
          try await Task.sleep(for: .milliseconds(350))
          print("[POSITION] \(name) \(stage) \(clip.bounds.minY)")
          let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
          host.cacheDisplay(in: host.bounds, to: bitmap)
          if let directory = ProcessInfo.processInfo.environment["LORVEX_TEST_TASK_ROW_CAPTURES"] {
            let png = try #require(bitmap.representation(using: .png, properties: [:]))
            try png.write(to: URL(fileURLWithPath: directory).appendingPathComponent("\(name)-\(stage).png"))
          }
          let image = try #require(bitmap.cgImage)
          let bounds = CGRect(x: 0, y: 0, width: image.width, height: image.height)
          let band = bounds.insetBy(dx: bounds.width / 8, dy: bounds.height / 3).integral
          let crop = try #require(image.cropping(to: band))
          return try #require(NSBitmapImageRep(cgImage: crop).representation(using: .png, properties: [:]))
        }
        if name == "animated" {
          // Cross several row boundaries in both directions before an
          // update. Protect the current reading position, not the furthest.
          for y in [295, 62, 248, offset] {
            clip.scroll(to: CGPoint(x: 0, y: y))
            scroll.reflectScrolledClipView(clip)
            window.displayIfNeeded()
            try await Task.sleep(for: .milliseconds(30))
          }
        }
        let initial = try await capture("before")
        let before = clip.bounds.minY
        if name == "unfold" {
          for open in [true, false] {
            withAnimation(LorvexDesign.Motion.quick) { backlog.isOpen = open }
            let image = try await capture(open ? "expanded" : "folded")
            #expect(image == initial, "Toggling Backlog should not move earlier tasks")
            #expect(abs(clip.bounds.minY - before) < 1)
          }
          continue
        }
        let title = tall ? String(repeating: "A long priority ", count: 14) : "New priority"
        let added = LorvexTask(
          id: "added", title: title, notes: "", priority: .p1,
          status: .open, dueDate: nil, estimatedMinutes: 20, tags: [])
        let animation = animate ? TaskRowChangeAnimation.animation : nil
        withAnimation(animation) { store.taskWorkspaceStorage.openTasks.insert(added, at: 0) }
        let inserted = try await capture("insert")
        if offset == 0 {
          #expect(initial != inserted, "A new first task must appear at the top")
          #expect(clip.bounds.minY == 0)
        } else {
          #expect(initial == inserted, "Reading position after insertion in \(name)")
        }
        withAnimation(animation) { _ = store.taskWorkspaceStorage.openTasks.removeFirst() }
        let removed = try await capture("delete")
        #expect(initial == removed, "Reading position after deletion in \(name)")
        if !whole && !expanded { #expect(abs(clip.bounds.minY - before) < 1) }
      }
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["LORVEX_SCROLL_BENCH"] == "1"))
    func scrollAllTasks() async throws {
      let core = try await LorvexPreviewCoreFactory.makeUIPreviewSeeded(todaySchedule: false)
      let suite = "com.lorvex.tests.scroll.\(UUID().uuidString)"
      let defaults = try #require(UserDefaults(suiteName: suite))
      defer { defaults.removePersistentDomain(forName: suite) }
      let store = AppStore(core: core, widgetSnapshotPublisher: NoopWidgetSnapshotPublisher(), defaults: defaults)
      await store.refresh()
      let list = try #require(store.orderedLists.first)
      let now = Date()
      enum Surface: String { case list, search, lazyReference, preview, expanded, scheduled }
      let displayClock = ProcessInfo.processInfo.environment["LORVEX_SCROLL_CLOCK"] == "1"
      let timed = displayClock && ProcessInfo.processInfo.environment["LORVEX_SCROLL_TIMED"] == "1"
      let checkMotion = ProcessInfo.processInfo.environment["LORVEX_SCROLL_MOTION"] == "1"
      let datesOnly = ProcessInfo.processInfo.environment["LORVEX_SCROLL_DATES"] == "1"
      let searching = ProcessInfo.processInfo.environment["LORVEX_SCROLL_SEARCH"] == "1"
      let runs: [(Surface, Int, Int, Bool)] =
        timed
        ? [
          (.scheduled, 120, 108, false), (.scheduled, 120, 28, false),
        ]
        : displayClock
          ? [
            (.expanded, 120, 108, false), (.scheduled, 120, 108, false),
            (.list, 120, 108, false), (.scheduled, 120, 28, false), (.preview, 120, 26, false),
          ]
          : searching
            ? [
              (.list, 120, 28, false), (.search, 120, 28, false),
              (.search, 120, 108, false), (.list, 120, 108, false),
            ]
            : checkMotion
              ? [
                (.preview, 120, 26, false), (.expanded, 120, 28, false), (.expanded, 120, 108, false),
              ]
              : datesOnly
                ? [
                  (.scheduled, 120, 28, false), (.scheduled, 120, 108, false), (.scheduled, 120, 108, true),
                ]
                : [
                  (.list, 24, 28, false), (.list, 120, 28, false), (.list, 120, 108, false),
                  (.list, 120, 28, true), (.list, 120, 108, true),
                  (.lazyReference, 120, 26, false), (.preview, 120, 26, false), (.expanded, 120, 108, false),
                ]
      for (surface, count, delta, publish) in runs {
        let scheduled = surface == .scheduled
        let today = PlannedDayBridge.storageDate(forLocalInstant: now, timeZone: .current)
        let tasks = (0..<count).map { index -> LorvexTask in
          let title =
            index.isMultiple(of: 4)
            ? String(repeating: "Review the checklist for tomorrow · 核对会议记录 ", count: 4)
            : "Review proposal · 核对本周进度"
          let offset = timed ? (index.isMultiple(of: 3) ? 2 : 0) : index % 14 - 5
          let plan = today.addingTimeInterval(Double(offset) * 86_400)
          let due = plan.addingTimeInterval(Double(index % 4) * 86_400)
          return LorvexTask(
            id: "row-\(index)", title: "\(title) \(index)", notes: "",
            priority: .p2, status: .open, dueDate: scheduled ? due : (index.isMultiple(of: 3) ? nil : now),
            plannedDate: scheduled ? plan : nil, plannedTime: timed ? 540..<565 : nil,
            estimatedMinutes: 25, tags: ["planning", "draft"], listID: list.id)
        }
        // Stress a Today-only publication while scrolling. The task list,
        // blocked set and times are unchanged. No network or database waits.
        var snapshot = store.today
        if publish || timed {
          if timed { snapshot.logicalDay = LorvexDateFormatters.ymdUTC.string(from: today) }
          snapshot.tasks = tasks
          store.today = snapshot
        }
        // Compare the same folded page with and without estimated row heights.
        if searching {
          store.searchText = surface == .search ? "Review 核对" : ""
          store.taskWorkspaceStorage.loadedQuery = store.trimmedSearchText
        }
        let preview = surface != .list && surface != .search
        let folded = surface == .preview || surface == .lazyReference
        let limit = preview ? TasksView.reviewQueuePreviewLimit : tasks.count
        let expanded = ScrollFoldState(expanded: surface == .expanded || scheduled)
        func page() -> some View {
          WorkspaceReviewList(
            taskNavigation: store.arrowKeyTaskNavigation(on: .taskWorkspace),
            previewIDs: preview && surface != .lazyReference ? tasks.prefix(limit).map(\.id) : nil,
            searchContext: .init(
              query: store.taskWorkspaceResultQuery ?? "", typing: store.hasActiveSearch,
              includes: { id in tasks.contains { $0.id == id } })
          ) {
            TaskOpenRows(tasks: Array(tasks.prefix(limit)), store: store, showsLoadMore: false)
            if preview {
              TaskFoldSection(
                isExpanded: .constant(expanded.isOpen), title: "Backlog",
                tasks: Array(tasks.dropFirst(limit)), pagedSections: [.open], store: store,
                accessibilityIdentifier: "test.backlog")
              TaskFoldSection(
                isExpanded: .constant(false), title: "Later", tasks: [tasks[0]],
                pagedSections: [.deferred], store: store, accessibilityIdentifier: "test.later")
              TaskFoldSection(
                isExpanded: .constant(false), title: "History", tasks: [tasks[1]],
                pagedSections: [.completed], store: store, accessibilityIdentifier: "test.history")
            }
          }
        }
        let root = ScrollFoldPage(content: page)
        let height: CGFloat = preview ? 438 : 560
        let window = NSPanel(
          contentRect: NSRect(x: -20000, y: -20000, width: 900, height: height),
          styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        let mounting = CACurrentMediaTime()
        let host = NSHostingView(rootView: root.defaultAppStorage(defaults))
        window.contentView = host
        window.orderBack(nil)
        try #require(!NSScreen.screens.contains { $0.frame.intersects(window.frame) })
        window.displayIfNeeded()
        let mount = Int((CACurrentMediaTime() - mounting) * 1000)
        try await Task.sleep(for: .milliseconds(450))
        let scroll = try #require(findScroll(in: host))
        let clip = scroll.contentView
        let document = try #require(scroll.documentView)
        let distance = document.bounds.height - clip.bounds.height
        let minimum: CGFloat = folded ? 120 : 500
        try #require(distance > minimum)
        if displayClock {
          // Keep both midpoints fixed across layouts. Estimating travel
          // from the stack height compared different tasks after a pause.
          let count = folded ? min(9, Int(distance * 0.8 / CGFloat(delta))) : (delta == 108 ? 60 : 100)
          try #require(count >= 3)
          let pause = !folded && ProcessInfo.processInfo.environment["LORVEX_SCROLL_RESUME"] == "1"
          try await TaskScrollCadence().measure(
            scroll, name: surface.rawValue, delta: delta, steps: count, pauseMidway: pause)
          continue
        }
        let steps = folded ? 14 : Int(min(distance / CGFloat(delta), 180))
        if checkMotion {
          // Never include rendering a bitmap in the timing distribution.
          let forward = Array(repeating: delta, count: steps)
          try await checkTravel(host, scroll: scroll, distances: forward, name: String(delta))
          if surface == .expanded && delta == 108 {
            // Reverse direction before the long list reaches its end, with
            // both selection treatments and the trailing controls on screen.
            let selection: Set = [tasks[1].id, tasks[3].id, tasks[9].id, tasks[13].id]
            store.setTaskWorkspaceSelection(selection)
            try await Task.sleep(for: .milliseconds(350))
            let flick = [12, 37, 76, 104, 72, 32, 9, -15, -43, -94, 47, 83, 105, 76, 31, 4]
            try await checkTravel(host, scroll: scroll, distances: flick, name: "batch")
            #expect(store.taskWorkspaceSelectedTaskIDs == selection)
            store.setTaskWorkspaceSelection([])
          }
          continue
        }
        var timings: [ScrollStep] = []
        var last = CACurrentMediaTime()
        var furthest: CGFloat = 0
        var heightDrift: CGFloat = 0
        let cycles = folded ? 4 : 1
        for step in 1...(cycles * 2 * steps) {
          let n = (step - 1) % (2 * steps) + 1
          let requested = CGFloat(min(n, 2 * steps - n)) * CGFloat(delta)
          let y = min(requested, max(0, document.bounds.height - clip.bounds.height))
          let startCPU = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
          let begin = CACurrentMediaTime()
          let isUpdate = publish && n.isMultiple(of: 4)
          if isUpdate {
            snapshot.briefing = "Update \(n)"
            store.today = snapshot
          }
          clip.scroll(to: CGPoint(x: 0, y: y))
          scroll.reflectScrolledClipView(clip)
          let beforeDisplay = CACurrentMediaTime()
          window.displayIfNeeded()
          let shown = CACurrentMediaTime()
          let cpu = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - startCPU
          furthest = max(clip.bounds.minY, furthest)
          heightDrift = max(heightDrift, abs(document.bounds.height - clip.bounds.height - distance))
          let delay = 1.0 / 120 - (CACurrentMediaTime() - last)
          if delay > 0 { try await Task.sleep(for: .seconds(delay)) } else { await Task.yield() }
          let end = CACurrentMediaTime()
          timings.append(
            ScrollStep(
              index: step, updated: isUpdate, interval: (end - last) * 1000,
              work: (shown - begin) * 1000, display: (shown - beforeDisplay) * 1000,
              cpu: Double(cpu) / 1_000_000))
          last = end
        }
        #expect(furthest > minimum)
        if surface == .preview {
          // The short overview has no deferred heights. The scroll thumb
          // should keep its size as the last disclosure comes into view.
          #expect(heightDrift < 1)
        }
        #expect(clip.bounds.minY < 2)
        if surface == .preview {
          clip.scroll(to: CGPoint(x: 0, y: distance - 20))
          scroll.reflectScrolledClipView(clip)
          try await Task.sleep(for: .milliseconds(250))
          let before = clip.bounds.minY
          for open in [true, false] {
            withAnimation(LorvexDesign.Motion.quick) { expanded.isOpen = open }
            try await Task.sleep(for: .milliseconds(450))
            print(
              "[FOLD] open=\(open) before=\(before) after=\(clip.bounds.minY) range=\(document.bounds.height - clip.bounds.height)"
            )
            #expect(abs(clip.bounds.minY - before) < 2)
            #expect((document.bounds.height - clip.bounds.height > 500) == open)
          }
        }
        // The longest interval can include a delayed wake-up. Keep the
        // synchronous cost paired with the interval at that same step.
        let peak = try #require(timings.max { $0.work < $1.work })
        let longest = try #require(timings.max { $0.interval < $1.interval })
        let start = timings.prefix(4)
        func format(_ ms: Double) -> String { String(format: "%.2f", ms) }
        print(
          "[SCROLL-START] surface=\(surface.rawValue) delta=\(delta) publish=\(publish)"
            + " first4=\(format(start.map(\.work).reduce(0, +) / Double(start.count)))"
            + " peakStep=\(peak.index) work=\(format(peak.work)) display=\(format(peak.display))"
            + " cpu=\(format(peak.cpu)) over120HzBudget=\(timings.filter { $0.work > 1000.0 / 120 }.count)"
            + " longestStep=\(longest.index) interval=\(format(longest.interval))"
            + " intervalWork=\(format(longest.work))")
        let firstPass = timings.prefix(2 * steps)
        let first = format(firstPass.map(\.work).reduce(0, +) / Double(firstPass.count))
        let samples = timings.map(\.interval).sorted()
        let work = timings.map(\.work).sorted()
        let updated = timings.filter(\.updated).map(\.work).sorted()
        let cost = String(format: "%.2f", work.reduce(0, +) / Double(work.count))
        let p95 = String(format: "%.2f", work[work.count * 95 / 100])
        let slow = samples.filter { $0 > 16.67 }.count
        func ms(_ q: Double) -> String { String(format: "%.2f", samples[Int(Double(samples.count - 1) * q)]) }
        if !updated.isEmpty {
          let mean = String(format: "%.2f", updated.reduce(0, +) / Double(updated.count))
          let tail = String(format: "%.2f", updated[updated.count * 95 / 100])
          print("[SCROLL-WRITE] delta=\(delta) updates=\(updated.count) mean=\(mean) p95=\(tail)")
        }
        print(
          "[SCROLL] rows=\(count) delta=\(delta) publish=\(publish) workMean=\(cost) work95=\(p95) steps=\(samples.count)"
            + " surface=\(surface.rawValue) drift=\(Int(heightDrift)) mount=\(mount) first=\(first)"
            + " p50=\(ms(0.5)) p95=\(ms(0.95)) p99=\(ms(0.99)) max=\(ms(1)) over16=\(slow)")
      }
    }

    private struct ScrollStep {
      let index: Int
      let updated: Bool
      let interval, work, display, cpu: Double
    }

    // Compare the same patch of text before and after each relative step.
    // A lazy list can revise its total height while keeping text perfectly
    // still relative to the gesture. The scrollbar is outside this patch.
    private func checkTravel(_ host: NSView, scroll: NSScrollView, distances: [Int], name: String) async throws {
      let clip = scroll.contentView
      let band = CGRect(x: 54, y: 140, width: 224, height: 144)
      func pixels(_ origin: CGFloat) throws -> [UInt8] {
        let rect = band.offsetBy(dx: 0, dy: host.isFlipped ? origin : -origin)
        let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: rect))
        host.cacheDisplay(in: rect, to: bitmap)
        let image = try #require(bitmap.cgImage)
        let width = Int(band.width), height = Int(band.height)
        let context = try #require(
          CGContext(
            data: nil, width: width, height: height,
            bitsPerComponent: 8, bytesPerRow: width, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0))
        context.draw(image, in: CGRect(origin: .zero, size: band.size))
        let bytes = try #require(context.data).assumingMemoryBound(to: UInt8.self)
        return withExtendedLifetime(context) {
          Array(UnsafeBufferPointer(start: bytes, count: width * height))
        }
      }
      let roundTrip = distances + distances.reversed().map { -$0 }
      let document = try #require(scroll.documentView)
      var furthest: CGFloat = 0
      for (step, delta) in roundTrip.enumerated() {
        // AppKit accepts synthetic offsets beyond the document. The last
        // few lazy rows can shorten it, so compare just the part of the
        // step that fits, including the partial step back to the top.
        let limit = max(0, document.bounds.height - clip.bounds.height)
        let y = min(limit, max(0, clip.bounds.minY + CGFloat(delta)))
        let dy = y - clip.bounds.minY
        guard dy != 0 else { continue }
        let before = try pixels(dy)
        try #require(
          before.contains { $0 < 128 } && before.contains { $0 > 128 }, "Empty title band in \(name) at step \(step)")
        clip.scroll(to: CGPoint(x: 0, y: y))
        scroll.reflectScrolledClipView(clip)
        host.window?.displayIfNeeded()
        try await Task.sleep(for: .milliseconds(10))
        furthest = max(furthest, clip.bounds.minY)
        let after = try pixels(0)
        var difference = 0
        for i in before.indices { difference += abs(Int(before[i]) - Int(after[i])) }
        // Allow small antialiasing differences. A one-point displacement
        // changes the average by over 20 levels in the mixed title fixture.
        if difference >= before.count * 5,
          let dir = ProcessInfo.processInfo.environment["LORVEX_TEST_TASK_ROW_CAPTURES"]
        {
          let prefix = URL(fileURLWithPath: dir).appendingPathComponent("travel-\(name)-\(step)")
          try Data(before).write(to: prefix.appendingPathExtension("before"))
          try Data(after).write(to: prefix.appendingPathExtension("after"))
          try await Task.sleep(for: .milliseconds(120))
          let later = try pixels(0)
          try Data(later).write(to: prefix.appendingPathExtension("later"))
          print("[TRAVEL] step=\(step) before=\(y-dy) expected=\(y) after=\(clip.bounds.minY) difference=\(difference)")
        }
        try #require(difference < before.count * 5, "Text drift at step \(step), delta \(dy)")
      }
      #expect(furthest >= CGFloat(distances.max() ?? 0) * 3)
      #expect(clip.bounds.minY < 2)
    }

    private func findScroll(in view: NSView) -> NSScrollView? {
      if let scroll = view as? NSScrollView { return scroll }
      for child in view.subviews {
        if let scroll = findScroll(in: child) { return scroll }
      }
      return nil
    }
  }
  @MainActor
  @Observable
  private final class ScrollFoldState {
    var isOpen: Bool
    init(expanded: Bool) { isOpen = expanded }
  }

  private struct ScrollFoldPage<Content: View>: View {
    let content: () -> Content
    var body: some View { content() }
  }
#endif
