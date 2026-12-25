import AppKit
import SwiftUI
import Testing
@testable import LorvexApple
@testable import LorvexCore

@MainActor
@Suite("Search result legibility")
struct SearchResultSurfaceTests {
  private func pixels<V: View>(_ view: V, width: CGFloat, name: String, dark: Bool = false) throws -> Data {
    let renderer = ImageRenderer(
      content: view.frame(width: width, alignment: .leading)
        .padding(8).background(dark ? Color.black : Color.white)
        .environment(\.colorScheme, dark ? .dark : .light))
    renderer.scale = 2
    let image = try #require(renderer.cgImage)
    if let folder = ProcessInfo.processInfo.environment["LORVEX_SEARCH_CAPTURES"] {
      let directory = URL(fileURLWithPath: folder)
      try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
      try NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?
        .write(to: directory.appending(path: "\(name).png"))
    }
    return try #require(image.dataProvider?.data) as Data
  }

  @Test("Unplanned tasks with the same title show their list and the note that matched")
  func calendarRailMatches() async throws {
    let core = try makeInMemoryCore()
    let first = try await core.createList(name: "Studio", description: nil)
    let second = try await core.createList(name: "Field trip", description: nil)
    let task = try await core.createTask(
      .init(title: "Confirm the booking", notes: "Ask Atlas about the group rate", listID: first.id))
    let store = AppStore(
      core: core, taskSearchIndexer: NoopTaskSearchIndexer(),
      widgetSnapshotPublisher: NoopWidgetSnapshotPublisher())
    await store.refresh()
    let rail = CalendarPlanRail(store: store, openTask: { _ in })
    let idle = try pixels(rail.row(task), width: 256, name: "rail-idle")
    await store.showCalendarUnplannedTasks(matching: "  Atlas ")
    let result = try pixels(rail.row(task), width: 256, name: "rail-result")
    #expect((result == idle) == false)
    var other = task
    other.listID = second.id
    let differentList = try pixels(rail.row(other), width: 256, name: "rail-other")
    #expect((result == differentList) == false)
    other = task
    other.notes = "Atlas studio, 10 people"
    let differentNote = try pixels(rail.row(other), width: 256, name: "rail-note")
    #expect((result == differentNote) == false)
  }

  @Test("An optional tag can disappear at narrow widths but the reason for a match must stay")
  func tagResult() async throws {
    let core = try makeInMemoryCore()
    let store = AppStore(core: core)
    var task = try await core.createTask(title: "Choose a venue", notes: "")
    task.tags = ["neighborhood-planning-committee", "lantern", "outdoors"]
    task.estimatedMinutes = 25
    func row(_ query: String) -> some View {
      TaskRowItem(store: store, task: task, searchQuery: query)
    }
    let idle = try pixels(row(""), width: 250, name: "idle")
    let result = try pixels(row("lantern"), width: 250, name: "tag")
    _ = try pixels(row("lantern"), width: 540, name: "wide", dark: true)
    #expect((result == idle) == false)
  }

  @Test("The middle term stays visible between two long fragments", arguments: [false, true])
  func middleTerm(accessibility: Bool) throws {
    func quote(_ term: String) throws -> Data {
      let task = LorvexTask(
        id: "t", title: "Review options",
        notes: "After the morning briefing check \(term) and call the venue.",
        priority: .p2, status: .open, dueDate: nil, estimatedMinutes: nil, tags: [])
      let match = try #require(task.searchMatch(for: term))
      let line = LorvexSearchExcerptLine(match: match)
        .dynamicTypeSize(accessibility ? .accessibility2 : .large)
      return try pixels(line, width: 160, name: "\(term)-\(accessibility)")
    }
    let first = try quote("lighting")
    let second = try quote("seating")
    #expect((first == second) == false)
  }

  @Test("Two notes that differ only at a late match draw different pixels")
  func lateTerm() throws {
    func quote(_ term: String, width: CGFloat) throws -> Data {
      let task = LorvexTask(
        id: "t", title: "列出备选方案",
        notes: "等各小组完成第一轮走访之后，我们需要一起讨论下个月的安排，重点确认" + term,
        priority: .p2, status: .open, dueDate: nil, estimatedMinutes: nil, tags: [])
      let match = try #require(task.searchMatch(for: term))
      return try pixels(LorvexSearchExcerptLine(match: match), width: width, name: "\(term)-\(Int(width))")
    }
    for width: CGFloat in [112, 220, 560] {
      let first = try quote("预算", width: width)
      let second = try quote("场地", width: width)
      #expect((first == second) == false)
    }
  }
}
