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
  let activate: (LorvexTask.ID) -> Void

  var body: some View {
    WorkspaceReviewList(taskNavigation: .init(
      orderedTaskIDs: tasks.map(\.id), selectedTaskID: store.selectedTaskID,
      selectOnly: { store.selectedTaskID = $0 }, extendSelection: { _ in }
    )) {
      ForEach(tasks) { task in
        WorkspaceSelectableTaskRow(
          task: task, store: store, selectionSurface: .taskWorkspace, isBatchSelected: false,
          batchAccessibilityIdentifier: "test.batch", toggleBatchSelection: {},
          openTask: { activate(task.id) })
          .id(task.id)
      }
    }
    .padding(20)
    .frame(width: 440, height: 185)
    .background(Color(nsColor: .windowBackgroundColor))
  }
}

// The AppKit key-view loop and lazy layout need time on the main run loop.
// Run separately from the rest of the app suite:
// LORVEX_TEST_TASK_NAVIGATION_FOCUS=1 script/verify_swift.sh --filter macTaskNavigationFocusFollowsSelection
@MainActor
@Test(.enabled(if: ProcessInfo.processInfo.environment["LORVEX_TEST_TASK_NAVIGATION_FOCUS"] == "1",
  "Run the offscreen window test in isolation with LORVEX_TEST_TASK_NAVIGATION_FOCUS=1."))
func macTaskNavigationFocusFollowsSelection() async throws {
  let core = try await makeSeededInMemoryCore()
  var tasks: [LorvexTask] = []
  for number in 1...20 {
    tasks.append(try await core.createTask(title: "Task \(number)", notes: ""))
  }
  let store = AppStore(core: core, taskSearchIndexer: NoopTaskSearchIndexer(),
    widgetSnapshotPublisher: NoopWidgetSnapshotPublisher())
  var activatedTaskID: LorvexTask.ID?
  let host = NSHostingView(rootView: TaskNavigationFixture(tasks: tasks, store: store) {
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
    let event = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [],
      timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil,
      characters: key, charactersIgnoringModifiers: key, isARepeat: false, keyCode: code))
    window.sendEvent(event)
  }
  window.recalculateKeyViewLoop()
  window.selectNextKeyView(nil)
  try await Task.sleep(for: .milliseconds(200))
  try press("\r", code: 36)
  try await Task.sleep(for: .milliseconds(120))
  try #require(activatedTaskID == tasks[0].id)
  let steps: [(key: String, code: UInt16, expected: Int)] = [
    ("\u{F701}", 125, 1), // Down
    ("\u{F72B}", 119, 19), // End, past the initially realized rows
    ("\u{F700}", 126, 18), // Up
    ("\u{F729}", 115, 0), // Home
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
    activatedTaskID = nil
    try press("\r", code: 36)
    try #require(activatedTaskID == tasks[expected].id, "Activation after key code \(code)")
  }
}
