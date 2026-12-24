import AppKit
import LorvexCore
import SwiftUI
import Testing

@testable import LorvexApple

@MainActor
struct TaskInspectorReadingTests {
  @Test("Copy assistant context preserves the source, including Markdown and line breaks")
  func copyAssistantContext() throws {
    let board = NSPasteboard(name: .init("lorvex.test.context.\(UUID().uuidString)"))
    defer { board.releaseGlobally() }
    let markdown = "**Draft**\n\n- [ ] 确认时间\n- [x] Check the [route](https://example.org)"
    let panel = TaskDetailAINotesPanel(aiNotes: markdown)
    #expect(panel.copySource(to: board))
    #expect(board.string(forType: .string) == markdown)
  }

  @Test("Today restores the title when switching long tasks and keeps the reading position on refresh")
  func switchLongTasks() async throws {
    let core = try makeInMemoryCore()
    let store = AppStore(
      core: core, taskSearchIndexer: NoopTaskSearchIndexer(),
      widgetSnapshotPublisher: NoopWidgetSnapshotPublisher())
    let today = try #require(LorvexDateFormatters.ymdUTC.date(from: store.logicalTodayDateString))
    let first = try await core.createTask(
      TaskCreateDraft(
        title: "Plan the coastal walk",
        notes: String(repeating: "Check the tide tables.\n", count: 20),
        plannedDate: today))
    let second = try await core.createTask(
      TaskCreateDraft(
        title: "Prepare the field guide",
        notes: String(repeating: "Mark the accessible route.\n", count: 20),
        plannedDate: today))
    await store.refresh()
    store.selectOnlyTodayTask(first.id)
    await store.loadSelectedTaskDetail()
    let host = NSHostingView(
      rootView: TaskDetailView(store: store).frame(width: 360, height: 480).background(
        Color(nsColor: .windowBackgroundColor)))
    let window = NSPanel(
      contentRect: NSRect(x: -16000, y: -16000, width: 360, height: 480),
      styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    window.contentView = host
    window.orderBack(nil)
    defer { window.orderOut(nil); window.contentView = nil }

    func title(_ text: String, in view: NSView) -> NSTextField? {
      if let field = view as? NSTextField, field.stringValue == text { return field }
      for child in view.subviews {
        if let field = title(text, in: child) { return field }
      }
      return nil
    }
    func settle() async throws {
      try await Task.sleep(for: .milliseconds(250))
      host.layoutSubtreeIfNeeded()
    }
    try await settle()
    let field = try #require(title(first.title, in: host))
    let scroll = try #require(field.enclosingScrollView)
    let top = field.convert(field.bounds, to: host).minY
    scroll.contentView.scroll(to: NSPoint(x: 0, y: 270))
    scroll.reflectScrolledClipView(scroll.contentView)
    try await settle()
    let offset = scroll.contentView.bounds.minY
    try #require(offset > 150)
    // A new revision of the same task is still the same page.
    let revised = try await core.updateTask(TaskUpdateDraft(id: first.id, title: "Plan the ridge walk"))
    await store.loadSelectedTaskDetail()
    try await settle()
    let updated = try #require(title(revised.title, in: host)?.enclosingScrollView)
    #expect(abs(updated.contentView.bounds.minY - offset) < 1)

    store.selectOnlyTodayTask(second.id)
    await store.loadSelectedTaskDetail()
    try await settle()
    let next = try #require(title(second.title, in: host))
    let position = next.convert(next.bounds, to: host).minY
    #expect(abs(position - top) < 1)
  }
}
