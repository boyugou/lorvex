import AppKit
import SwiftUI
import Testing
@testable import LorvexApple
@testable import LorvexCore

@MainActor
// Use an isolated AppKit scroll view and the main window's split reports.
// Seven earlier titles grow by one line apiece as the inspector opens.
@Test(.enabled(if: ProcessInfo.processInfo.environment["LORVEX_SCROLL_BENCH"] == "1"))
func taskStaysInSight() async throws {
  let core = try await LorvexPreviewCoreFactory.makeUIPreviewSeeded(todaySchedule: false)
  let suite = "com.lorvex.tests.sight.\(UUID().uuidString)"
  let defaults = try #require(UserDefaults(suiteName: suite))
  defer { defaults.removePersistentDomain(forName: suite) }
  let store = AppStore(core: core, defaults: defaults)
  await store.refresh()
  let list = try #require(store.orderedLists.first)
  let tasks = (0..<120).map { index in
    LorvexTask(
      id: "row-\(index)",
      title: "\(index) · Review the proposed program for the conference and send comments to the planning team",
      notes: "", priority: .p2, status: .open, dueDate: nil,
      estimatedMinutes: 25, tags: ["planning", "draft"], listID: list.id)
  }
  store.taskWorkspaceStorage.openTasks = tasks
  for (folded, index) in [(true, 7), (false, 7), (true, 4)] {
    store.setTaskWorkspaceSelection([])
    let layout = MainWindowLayout()
    layout.windowWidth = 1382
    layout.windowDidAppear(inspectorOpen: false)
    let host = NSHostingView(
      rootView: ReadingFixture(store: store, tasks: tasks, folded: folded)
        .environment(layout).defaultAppStorage(defaults).accentColor(.blue).background(.white))
    let window = NSPanel(
      contentRect: NSRect(x: -20000, y: -20000, width: 1150, height: 385),
      styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    window.appearance = NSAppearance(named: .aqua)
    window.contentView = host
    window.orderBack(nil)
    defer { window.orderOut(nil); window.contentView = nil }
    try await Task.sleep(for: .milliseconds(380))
    func find(_ view: NSView) -> NSScrollView? {
      if let scroll = view as? NSScrollView { return scroll }
      for sub in view.subviews { if let found = find(sub) { return found } }
      return nil
    }
    let scroll = try #require(find(host))
    let clip = scroll.contentView
    for step in 1...6 {
      clip.scroll(to: CGPoint(x: 0, y: CGFloat(25 * step)))
      scroll.reflectScrolledClipView(clip)
      window.displayIfNeeded()
      try await Task.sleep(for: .milliseconds(20))
    }
    try await Task.sleep(for: .milliseconds(260))
    try #require(clip.bounds.minY > 140)
    let initialOffset = clip.bounds.minY
    store.selectOnlyTaskInWorkspace(tasks[index].id)
    var initialHeight = 0
    for (step, width) in [1150, 766, 1150].enumerated() {
      let open = step == 1
      if step > 0 {
        layout.inspectorDidChange(isOpen: open)
        #expect(layout.inspectorIsOpening == open)
      }
      window.setContentSize(CGSize(width: width, height: 385))
      window.displayIfNeeded()
      layout.workspaceSplitDidLayOut(
        .init(
          width: 1150, dividerThickness: 1, workspaceWidth: CGFloat(width),
          inspectorWidth: open ? 383 : nil, inspectorEndWidth: open ? 383 : nil
        ), showsTask: true)
      #expect(!layout.inspectorIsOpening)
      #expect(layout.inspectorStandsOpen == open)
      try await Task.sleep(for: .milliseconds(350))
      let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
      host.cacheDisplay(in: host.bounds, to: bitmap)
      let scale = CGFloat(bitmap.pixelsWide) / host.bounds.width
      // Sample the selected background inside its leading edge, before
      // the completion circle. The fixture fixes both the tint and paper.
      let ys = (0..<Int(host.bounds.height)).filter { y in
        let color = bitmap.colorAt(x: Int(19 * scale), y: Int(CGFloat(y) * scale))
        guard let pixel = color?.usingColorSpace(.deviceRGB) else { return false }
        return pixel.blueComponent - pixel.redComponent > 0.06
      }
      try #require(!ys.isEmpty, "Selection missing at width \(width), folded \(folded)")
      if step == 0 { initialHeight = ys.count }
      if open {
        #expect(ys.count > initialHeight + 10)
        if index == 4 {
          #expect(abs(clip.bounds.minY - initialOffset) < 1)
        } else {
          #expect(ys.last == Int(host.bounds.height) - 1)
        }
      }
      if step == 2 { #expect(abs(ys.count - initialHeight) <= 1) }
      if let dir = ProcessInfo.processInfo.environment["LORVEX_TEST_TASK_ROW_CAPTURES"] {
        let png = try #require(bitmap.representation(using: .png, properties: [:]))
        let name = "sight-\(folded)-\(index)-\(step).png"
        try png.write(to: URL(fileURLWithPath: dir).appendingPathComponent(name))
      }
      if open && index == 4 {
        // An inspector left open must not pull the reader back, even
        // when the pane changes width again.
        clip.scroll(to: .zero)
        scroll.reflectScrolledClipView(clip)
        window.setContentSize(CGSize(width: 750, height: 385))
        try await Task.sleep(for: .milliseconds(250))
        #expect(clip.bounds.minY == 0)
      }
    }
  }
}

private struct ReadingFixture: View {
  let store: AppStore
  let tasks: [LorvexTask]
  let folded: Bool
  var body: some View {
    let limit = TasksView.reviewQueuePreviewLimit
    WorkspaceReviewList(
      taskNavigation: store.arrowKeyTaskNavigation(on: .taskWorkspace),
      previewIDs: tasks.prefix(limit).map(\.id),
      revealInspectorSelection: true
    ) {
      TaskOpenRows(tasks: Array(tasks.prefix(limit)), store: store, showsLoadMore: false)
      TaskFoldSection(
        isExpanded: .constant(!folded), title: "Backlog",
        tasks: Array(tasks.dropFirst(limit)), pagedSections: [.open], store: store,
        accessibilityIdentifier: "test.backlog")
    }
  }
}
