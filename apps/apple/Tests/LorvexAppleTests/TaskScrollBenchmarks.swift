#if os(macOS)
import AppKit
import LorvexCore
import SwiftUI
import Testing
@testable import LorvexApple

/// Run with LORVEX_SCROLL_BENCH=1 script/verify_swift.sh --filter TaskScrollBenchmarks.
/// Exercise the production review lane and task rows without touching a
/// user's store. Compare distributions on the same machine and build mode.
/// An offscreen window measures main-thread work, not display refresh rate.
@MainActor
struct TaskScrollBenchmarks {
  @Test(.enabled(if: ProcessInfo.processInfo.environment["LORVEX_SCROLL_BENCH"] == "1"))
  func scrollAllTasks() async throws {
    let core = try await LorvexPreviewCoreFactory.makeUIPreviewSeeded(todaySchedule: false)
    let suite = "com.lorvex.tests.scroll.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let store = AppStore(core: core, defaults: defaults)
    await store.refresh()
    let list = try #require(store.orderedLists.first)
    let now = Date()
    enum Surface: String { case list, lazyReference, preview, expanded }
    let runs: [(Surface, Int, Int, Bool)] = [
      (.list, 24, 28, false), (.list, 120, 28, false), (.list, 120, 108, false),
      (.list, 120, 28, true), (.list, 120, 108, true),
      (.lazyReference, 120, 26, false), (.preview, 120, 26, false), (.expanded, 120, 108, false),
    ]
    for (surface, count, delta, publish) in runs {
      let tasks = (0..<count).map { index -> LorvexTask in
        let title = index.isMultiple(of: 4)
          ? String(repeating: "Review the checklist for tomorrow · 核对会议记录 ", count: 4)
          : "Review proposal · 核对本周进度"
        return LorvexTask(id: "row-\(index)", title: "\(title) \(index)", notes: "",
          priority: .p2, status: .open, dueDate: index.isMultiple(of: 3) ? nil : now,
          estimatedMinutes: 25, tags: ["planning", "draft"], listID: list.id)
      }
      // Stress a Today-only publication while scrolling. The task list,
      // blocked set and times are unchanged. No network or database waits.
      var snapshot = store.today
      if publish {
        snapshot.tasks = tasks
        store.today = snapshot
      }
      // Compare the same folded page with and without estimated row heights.
      let preview = surface != .list
      let folded = surface == .preview || surface == .lazyReference
      let limit = preview ? TasksView.reviewQueuePreviewLimit : tasks.count
      let expanded = ScrollFoldState(expanded: surface == .expanded)
      func page() -> some View {
        WorkspaceReviewList(
          taskNavigation: store.arrowKeyTaskNavigation(on: .taskWorkspace), fixedPreview: surface == .preview && !expanded.isOpen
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
      let window = NSWindow(contentRect: NSRect(x: -20000, y: -20000, width: 900, height: height),
        styleMask: [.titled, .resizable], backing: .buffered, defer: false)
      window.isReleasedWhenClosed = false
      defer { window.close() }
      let mounting = CACurrentMediaTime()
      let host = NSHostingView(rootView: root.defaultAppStorage(defaults))
      window.contentView = host
      window.orderBack(nil)
      window.displayIfNeeded()
      let mount = Int((CACurrentMediaTime() - mounting) * 1000)
      try await Task.sleep(for: .milliseconds(450))
      let scroll = try #require(findScroll(in: host))
      let clip = scroll.contentView
      let document = try #require(scroll.documentView)
      let distance = document.bounds.height - clip.bounds.height
      let minimum: CGFloat = folded ? 120 : 500
      try #require(distance > minimum)
      let steps = folded ? 14 : Int(min(distance / CGFloat(delta), 180))
      var samples: [Double] = []
      var work: [Double] = []
      var updated: [Double] = []
      var last = CACurrentMediaTime()
      var furthest: CGFloat = 0
      var heightDrift: CGFloat = 0
      let cycles = folded ? 4 : 1
      for step in 1...(cycles * 2 * steps) {
        let n = (step - 1) % (2 * steps) + 1
        let y = CGFloat(min(n, 2 * steps - n)) * CGFloat(delta)
        let begin = CACurrentMediaTime()
        let isUpdate = publish && n.isMultiple(of: 4)
        if isUpdate {
          snapshot.briefing = "Update \(n)"
          store.today = snapshot
        }
        clip.scroll(to: CGPoint(x: 0, y: y))
        scroll.reflectScrolledClipView(clip)
        window.displayIfNeeded()
        work.append((CACurrentMediaTime() - begin) * 1000)
        if isUpdate, let sample = work.last { updated.append(sample) }
        furthest = max(clip.bounds.minY, furthest)
        heightDrift = max(heightDrift, abs(document.bounds.height - clip.bounds.height - distance))
        let delay = 1.0 / 120 - (CACurrentMediaTime() - last)
        if delay > 0 { try await Task.sleep(for: .seconds(delay)) }
        else { await Task.yield() }
        let end = CACurrentMediaTime()
        samples.append((end - last) * 1000)
        last = end
      }
      #expect(furthest > minimum)
      if surface == .preview {
        // The short overview has no deferred heights. The scroll thumb
        // should keep its size as the last disclosure comes into view.
        #expect(heightDrift < 1)
      }
      #expect(clip.bounds.minY < 2)
      let firstPass = work.prefix(2 * steps)
      let first = String(format: "%.2f", firstPass.reduce(0, +) / Double(firstPass.count))
      if surface == .preview {
        clip.scroll(to: CGPoint(x: 0, y: distance - 20))
        scroll.reflectScrolledClipView(clip)
        try await Task.sleep(for: .milliseconds(250))
        let before = clip.bounds.minY
        for open in [true, false] {
          withAnimation(LorvexDesign.Motion.quick) { expanded.isOpen = open }
          try await Task.sleep(for: .milliseconds(450))
          print("[FOLD] open=\(open) before=\(before) after=\(clip.bounds.minY) range=\(document.bounds.height - clip.bounds.height)")
          #expect(abs(clip.bounds.minY - before) < 2)
          #expect((document.bounds.height - clip.bounds.height > 500) == open)
        }
      }
      samples.sort()
      work.sort()
      let cost = String(format: "%.2f", work.reduce(0, +) / Double(work.count))
      let p95 = String(format: "%.2f", work[work.count * 95 / 100])
      let slow = samples.filter { $0 > 16.67 }.count
      func ms(_ q: Double) -> String { String(format: "%.2f", samples[Int(Double(samples.count - 1) * q)]) }
      if !updated.isEmpty {
        updated.sort()
        let mean = String(format: "%.2f", updated.reduce(0, +) / Double(updated.count))
        let tail = String(format: "%.2f", updated[updated.count * 95 / 100])
        print("[SCROLL-WRITE] delta=\(delta) updates=\(updated.count) mean=\(mean) p95=\(tail)")
      }
      print("[SCROLL] rows=\(count) delta=\(delta) workMean=\(cost) work95=\(p95) steps=\(samples.count)"
        + " surface=\(surface.rawValue) drift=\(Int(heightDrift)) mount=\(mount) first=\(first)"
        + " p50=\(ms(0.5)) p95=\(ms(0.95)) p99=\(ms(0.99)) max=\(ms(1)) over16=\(slow)")
    }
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
