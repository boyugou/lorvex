import AppKit
import LorvexCore
import SwiftUI
import Testing

@testable import LorvexApple

@Suite("Mac adaptive task table")
@MainActor
struct TaskTableLayoutTests {
  @Test("Columns return in reading order and leave the title and deadline intact first")
  func readingOrder() {
    for width in stride(from: 260, through: 1320, by: 10) {
      let layout = TaskTableLayout(width: CGFloat(width))
      let shown = [layout.showsDue, layout.showsPriority, layout.showsStatus, layout.showsList]
      #expect(!shown.drop(while: { $0 }).contains(true))
    }
    #expect(!TaskTableLayout(width: 340).showsDue)
    #expect(TaskTableLayout(width: 390).showsDue)
    #expect(TaskTableLayout(width: 780).showsList)
  }

  @Test("The live table fits when a sorted column folds away and restores its sort arrow and selection")
  func resizeTable() async throws {
    let store = AppStore(core: try await makeSeededInMemoryCore())
    store.setTaskWorkspaceListScope(nil)
    let tasks = (0..<20).map { index in
      LorvexTask(
        id: "item-\(index)", title: "Prepare the materials for workshop \(index)", notes: "",
        priority: .p1, status: .open, dueDate: nil, estimatedMinutes: 30, tags: ["work"])
    }
    let expected = [
      KeyPathComparator(\LorvexTask.priority, order: .reverse),
      KeyPathComparator(\LorvexTask.id),
    ]
    var order = expected
    var selected: Set<LorvexTask.ID> = [tasks[1].id, tasks[3].id]
    let view = TasksTableWorkspaceView(
      store: store, tasks: tasks,
      sortOrder: Binding(get: { order }, set: { order = $0 }),
      selection: Binding(get: { selected }, set: { selected = $0 }))
    let host = NSHostingView(rootView: view)
    let panel = NSPanel(
      contentRect: NSRect(x: 0, y: 0, width: 980, height: 288),
      styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    panel.contentView = host
    defer { panel.contentView = nil }
    for (width, count) in [(980, 5), (710, 4), (580, 3), (440, 2), (360, 1), (980, 5)] {
      panel.setContentSize(NSSize(width: CGFloat(width), height: 288))
      for _ in 0..<100 {
        host.layoutSubtreeIfNeeded()
        if let table = nativeTable(host), table.numberOfColumns == count,
          table.numberOfRows == tasks.count, table.selectedRowIndexes == IndexSet([1, 3]),
          table.frame.width <= table.visibleRect.width + 1,
          table.sortDescriptors.first?.ascending == (count >= 3 ? false : nil)
        {
          break
        }
        try await Task.sleep(for: .milliseconds(10))
      }
      let table = try #require(nativeTable(host))
      #expect(table.numberOfColumns == count)
      #expect(table.numberOfRows == tasks.count)
      #expect(table.tableColumns.first?.title == TasksAuditSortColumn.title.title)
      #expect(table.frame.width <= table.visibleRect.width + 1)
      #expect(table.selectedRowIndexes == IndexSet([1, 3]))
      #expect(selected == [tasks[1].id, tasks[3].id])
      #expect(order == expected)
      if count >= 3 {
        let key = try #require(table.tableColumns[2].sortDescriptorPrototype?.key)
        #expect(table.sortDescriptors.first?.key == key)
        #expect(table.sortDescriptors.first?.ascending == false)
      } else {
        #expect(table.sortDescriptors.isEmpty)
      }
    }
  }

  private func nativeTable(_ view: NSView) -> NSTableView? {
    if let table = view as? NSTableView { return table }
    for child in view.subviews {
      if let table = nativeTable(child) { return table }
    }
    return nil
  }
}
