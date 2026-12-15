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
    for (count, delta, publish) in [(24, 28, false), (120, 28, false), (120, 108, false), (120, 28, true), (120, 108, true)] {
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
      let root = WorkspaceReviewList(taskNavigation: store.arrowKeyTaskNavigation(on: .taskWorkspace)) {
        TaskOpenRows(tasks: tasks, store: store, showsLoadMore: false)
      }
      let window = NSWindow(contentRect: NSRect(x: -20000, y: -20000, width: 900, height: 560),
        styleMask: [.titled, .resizable], backing: .buffered, defer: false)
      window.isReleasedWhenClosed = false
      defer { window.close() }
      let host = NSHostingView(rootView: root.defaultAppStorage(defaults))
      window.contentView = host
      window.orderBack(nil)
      try await Task.sleep(for: .milliseconds(450))
      let scroll = try #require(findScroll(in: host))
      let clip = scroll.contentView
      let document = try #require(scroll.documentView)
      let distance = document.bounds.height - clip.bounds.height
      try #require(distance > 500)
      let steps = Int(min(distance / CGFloat(delta), 180))
      var samples: [Double] = []
      var work: [Double] = []
      var updated: [Double] = []
      var last = CACurrentMediaTime()
      var furthest: CGFloat = 0
      for n in 1...(2 * steps) {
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
        let delay = 1.0 / 120 - (CACurrentMediaTime() - last)
        if delay > 0 { try await Task.sleep(for: .seconds(delay)) }
        else { await Task.yield() }
        let end = CACurrentMediaTime()
        samples.append((end - last) * 1000)
        last = end
      }
      #expect(furthest > 500)
      #expect(clip.bounds.minY < 2)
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
#endif
