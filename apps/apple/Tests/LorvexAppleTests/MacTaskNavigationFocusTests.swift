import AppKit
import SwiftUI
import Testing
@testable import LorvexApple
@testable import LorvexCore

// Runs a SwiftUI key view loop without activating or covering the desktop.
@MainActor
private final class TaskNavigationTestPanel: NSPanel {
  override var isKeyWindow: Bool { true }
  override var canBecomeKey: Bool { true }
}

private struct TaskNavigationFixture: View {
  let tasks: [LorvexTask]
  let store: AppStore
  let style: WorkspaceTaskRowStyle
  let reviewQueue: Bool
  let activate: (LorvexTask.ID) -> Void

  var body: some View {
    let limit = TasksView.reviewQueuePreviewLimit
    let expanded = tasks.count > limit
    WorkspaceReviewList(
      taskNavigation: .init(
        orderedTaskIDs: tasks.map(\.id), selectedTaskID: store.selectedTaskID,
        selectOnly: { store.selectedTaskID = $0 }, extendSelection: { _ in }
      ), previewIDs: reviewQueue ? tasks.prefix(limit).map(\.id) : nil
    ) {
      if reviewQueue {
        TaskOpenRows(tasks: Array(tasks.prefix(limit)), store: store, showsLoadMore: false)
        TaskFoldSection(
          isExpanded: .constant(expanded), title: "Backlog",
          tasks: expanded ? Array(tasks.dropFirst(limit)) : [tasks[0]], pagedSections: [.open],
          store: store, accessibilityIdentifier: "test.backlog")
      } else {
        sampleRows
      }
    }
    .padding(20)
    .frame(width: 440, height: 185)
    .background(Color(nsColor: .windowBackgroundColor))
  }

  private var sampleRows: some View {
    ForEach(tasks) { task in
      WorkspaceSelectableTaskRow(
        task: task, store: store, selectionSurface: .taskWorkspace, isBatchSelected: false,
        batchAccessibilityIdentifier: "test.batch", toggleBatchSelection: {},
        openTask: { activate(task.id) }, style: style
      ) {
        if style == .featured {
          Text("Action detail").padding(.bottom, LorvexDesign.Spacing.s)
        }
      }
      .id(task.id)
    }
  }
}

// The AppKit key-view loop and lazy layout need time on the main run loop.
// Run separately from the rest of the app suite:
// LORVEX_TEST_TASK_NAVIGATION_FOCUS=1 script/verify_swift.sh --filter macTaskNavigationFocusFollowsSelection
@MainActor
@Test(
  .enabled(
    if: ProcessInfo.processInfo.environment["LORVEX_TEST_TASK_NAVIGATION_FOCUS"] == "1",
    "Run the offscreen window test in isolation with LORVEX_TEST_TASK_NAVIGATION_FOCUS=1."))
func macTaskNavigationFocusFollowsSelection() async throws {
  try await checkTaskNavigation(style: .row)
  try await checkTaskNavigation(style: .featured)
  try await checkTaskNavigation(style: .row, reviewCount: TasksView.reviewQueuePreviewLimit)
  try await checkTaskNavigation(style: .row, reviewCount: 60)
  try await checkSupplementClick()
  try await checkBatchControl()
}

@MainActor
private func checkTaskNavigation(style: WorkspaceTaskRowStyle, reviewCount: Int? = nil) async throws {
  let core = try await makeSeededInMemoryCore()
  var tasks: [LorvexTask] = []
  let reviewQueue = reviewCount != nil
  let count = reviewCount ?? 20
  for number in 1...count {
    tasks.append(try await core.createTask(title: "Task \(number)", notes: ""))
  }
  let store = AppStore(
    core: core, taskSearchIndexer: NoopTaskSearchIndexer(),
    widgetSnapshotPublisher: NoopWidgetSnapshotPublisher())
  var activatedTaskID: LorvexTask.ID?
  let host = NSHostingView(
    rootView: TaskNavigationFixture(tasks: tasks, store: store, style: style, reviewQueue: reviewQueue) {
      activatedTaskID = $0
    })
  let window = TaskNavigationTestPanel(
    contentRect: NSRect(x: -16000, y: -16000, width: 440, height: 185),
    styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
  window.contentView = host
  window.orderBack(nil)
  defer { window.orderOut(nil); window.contentView = nil }
  try await Task.sleep(for: .milliseconds(350))
  func press(_ key: String, code: UInt16) throws {
    let event = try #require(
      NSEvent.keyEvent(
        with: .keyDown, location: .zero, modifierFlags: [],
        timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil,
        characters: key, charactersIgnoringModifiers: key, isARepeat: false, keyCode: code))
    window.sendEvent(event)
  }
  window.recalculateKeyViewLoop()
  window.selectNextKeyView(nil)
  try await Task.sleep(for: .milliseconds(200))
  try press("\r", code: 36)
  try await Task.sleep(for: .milliseconds(120))
  // The production rows write the batch selection on activation, while
  // the arrow handler in this fixture only writes the inspector selection.
  func activatedID() -> String? {
    reviewQueue ? store.taskWorkspaceSelectedTaskIDs.first : activatedTaskID
  }
  try #require(activatedID() == tasks[0].id)
  let captureName = reviewQueue ? (count > TasksView.reviewQueuePreviewLimit ? "expanded" : "preview") : "\(style)"
  try saveCapture(host, name: "\(captureName)-focused")
  let steps: [(key: String, code: UInt16, expected: Int)] = [
    ("\u{F701}", 125, 1),  // Down
    ("\u{F72B}", 119, count - 1),  // End, past the initially realized rows
    ("\u{F700}", 126, count - 2),  // Up
    ("\u{F729}", 115, 0),  // Home
  ]
  for (key, code, expected) in steps {
    let previousResponder = window.firstResponder
    try press(key, code: code)
    let deadline = ContinuousClock.now + .seconds(5)
    while ContinuousClock.now < deadline {
      if let responder = window.firstResponder,
        responder !== previousResponder, responder !== host, responder !== window
      {
        break
      }
      try await Task.sleep(for: .milliseconds(25))
    }
    try #require(store.selectedTaskID == tasks[expected].id, "Selection after key code \(code)")
    if expected == 1 { try saveCapture(host, name: "\(captureName)-selected") }
    activatedTaskID = nil
    try press("\r", code: 36)
    try #require(activatedID() == tasks[expected].id, "Activation after key code \(code)")
  }
}

@MainActor
private func saveCapture(_ host: NSView, name: String) throws {
  guard let directory = ProcessInfo.processInfo.environment["LORVEX_TEST_TASK_ROW_CAPTURES"] else { return }
  let url = URL(fileURLWithPath: directory, isDirectory: true)
  try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
  let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
  host.cacheDisplay(in: host.bounds, to: bitmap)
  let png = try #require(bitmap.representation(using: .png, properties: [:]))
  try png.write(to: url.appendingPathComponent("\(name).png"))
}

@MainActor
private func checkSupplementClick() async throws {
  let core = try makeInMemoryCore()
  let task = try await core.createTask(title: "Write a draft", notes: "")
  let store = AppStore(core: core)
  store.selectedTaskID = task.id
  var starts = 0
  var buttonFrame: CGRect?
  let row = WorkspaceSelectableTaskRow(
    task: task, store: store, selectionSurface: .today, isBatchSelected: false,
    batchAccessibilityIdentifier: "test.batch", toggleBatchSelection: {},
    openTask: { store.selectedTaskID = task.id }, style: .featured
  ) {
    Button("Start") { starts += 1 }
      .buttonStyle(LorvexWorkButtonStyle())
      .onGeometryChange(for: CGRect.self) { proxy in
        proxy.frame(in: .named("clickFixture"))
      } action: {
        buttonFrame = $0
      }
      .padding(.leading, LorvexTaskRow.titleInset)
      .padding(.bottom, LorvexDesign.Spacing.s)
  }
  .padding(20)
  .frame(width: 440, height: 180)
  .coordinateSpace(name: "clickFixture")
  let host = NSHostingView(rootView: row)
  let window = TaskNavigationTestPanel(
    contentRect: NSRect(x: -16000, y: -16000, width: 440, height: 180),
    styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
  window.contentView = host
  window.orderBack(nil)
  defer { window.orderOut(nil); window.contentView = nil }
  try await Task.sleep(for: .milliseconds(350))
  let button = try #require(buttonFrame)
  try await click(host, in: window, at: CGPoint(x: button.midX, y: button.midY))
  #expect(starts == 1)
  #expect(store.selectedTaskID == task.id, "The action must not toggle the enclosing row closed")
}

/// Start a batch with rows already in view. The trailing control should
/// appear in place and handle its own click without opening the inspector.
@MainActor
private func checkBatchControl() async throws {
  let core = try makeInMemoryCore()
  let task = try await core.createTask(title: "Review the next draft", notes: "")
  let store = AppStore(core: core)
  var toggled = 0
  var opened = 0
  let row = WorkspaceSelectableTaskRow(
    task: task, store: store, selectionSurface: .taskWorkspace, isBatchSelected: true,
    batchAccessibilityIdentifier: "test.batch", toggleBatchSelection: { toggled += 1 },
    openTask: { opened += 1 }
  )
  .frame(width: 440, height: 160, alignment: .topLeading)
  let host = NSHostingView(rootView: row)
  let window = TaskNavigationTestPanel(
    contentRect: NSRect(x: -16000, y: -16000, width: 440, height: 160),
    styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
  window.contentView = host
  window.orderBack(nil)
  defer { window.orderOut(nil); window.contentView = nil }
  try await Task.sleep(for: .milliseconds(200))
  store.taskWorkspaceStorage.selectedTaskIDs = [task.id, "another"]
  try await Task.sleep(for: .milliseconds(350))
  typealias Metrics = WorkspaceSelectableTaskRowMetrics
  let x = host.bounds.width - Metrics.batchControlTrailingPadding - Metrics.controlSize / 2
  let y = Metrics.batchControlTopPadding + Metrics.controlSize / 2
  try await click(host, in: window, at: CGPoint(x: x, y: y))
  #expect(toggled == 1)
  #expect(opened == 0)
}

@MainActor
private func click(_ host: NSView, in window: NSWindow, at position: CGPoint) async throws {
  let point = host.convert(
    NSPoint(
      x: position.x, y: host.isFlipped ? position.y : host.bounds.height - position.y), to: nil)
  for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
    let event = try #require(
      NSEvent.mouseEvent(
        with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
        windowNumber: window.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1))
    window.sendEvent(event)
  }
  try await Task.sleep(for: .milliseconds(150))
}
