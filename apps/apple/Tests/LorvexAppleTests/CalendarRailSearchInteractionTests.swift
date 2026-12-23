#if os(macOS)
  import AppKit
  import SwiftUI
  import Testing
  @testable import LorvexApple
  import LorvexCore

  @MainActor
  struct CalendarRailSearchInteractionTests {
    @Test(.enabled(if: ProcessInfo.processInfo.environment["LORVEX_TEST_CALENDAR_RAIL_SEARCH"] == "1"))
    func editingTheSearchFieldFiltersAndRestoresTheRail() async throws {
      let core = try makeInMemoryCore()
      let target = try await core.createTask(title: "Call the supplier", notes: "Atlas shipment")
      let others = CalendarPlanRail.glance
      for number in 1...others { _ = try await core.createTask(title: "Book room \(number)", notes: "") }
      let store = AppStore(
        core: core, taskSearchIndexer: NoopTaskSearchIndexer(),
        widgetSnapshotPublisher: NoopWidgetSnapshotPublisher())
      let width = MainWindowLayoutMetrics.inspectorIdealWidth
      let host = NSHostingView(
        rootView: CalendarPlanRail(store: store, openTask: { _ in })
          .frame(width: width, height: 500))
      let window = NSWindow(
        contentRect: NSRect(x: -20_000, y: -20_000, width: width, height: 500),
        styleMask: [.titled], backing: .buffered, defer: false)
      window.isReleasedWhenClosed = false
      window.contentView = host
      defer { window.contentView = nil }

      func waitForRows(_ count: Int) async throws {
        let deadline = ContinuousClock.now + .seconds(5)
        while store.calendarUnplannedTasks?.count != count, ContinuousClock.now < deadline {
          host.layoutSubtreeIfNeeded()
          try await Task.sleep(for: .milliseconds(25))
        }
        try #require(store.calendarUnplannedTasks?.count == count)
      }
      func editableField(in view: NSView) -> NSTextField? {
        if let field = view as? NSTextField, field.isEditable { return field }
        return view.subviews.lazy.compactMap { editableField(in: $0) }.first
      }

      try await waitForRows(others + 1)
      host.layoutSubtreeIfNeeded()
      let field = try #require(editableField(in: host))
      try #require(window.makeFirstResponder(field))
      let editor = try #require(field.currentEditor() as? NSTextView)
      editor.insertText("Atlas", replacementRange: NSRange(location: 0, length: 0))
      try await waitForRows(1)
      #expect(store.calendarUnplannedTasks?.first?.id == target.id)
      editor.insertText("", replacementRange: NSRange(location: 0, length: 5))
      try await waitForRows(others + 1)
    }
  }
#endif
