import AppKit
import SwiftUI
import Testing

@testable import LorvexApple
@testable import LorvexCore
@testable import LorvexMobile

@Suite("Today work disclosure")
struct TodayWorkloadTests {
  @Test("The phone gives the weekday and the calendar date their own localized lines")
  func dayLines() throws {
    for (identifier, weekday, date) in [
      ("en_US", "Tuesday", "September 22"), ("es_ES", "Martes", "22 de septiembre"),
      ("zh_CN", "星期二", "9月22日"),
    ] {
      let lines = try #require(TodayDateLines(logicalDay: "2026-09-22", locale: Locale(identifier: identifier)))
      #expect(lines.weekday == weekday)
      #expect(lines.monthDay == date)
    }
    #expect(TodayDateLines(logicalDay: "unavailable") == nil)
  }

  @Test("Only the last calendar count is outside the work control on both platforms")
  func separatesCalendar() {
    for work in [120, nil] as [Int?] {
      for hide in [true, false] {
        for meetings in [0, 2] {
          let input = LorvexCalmToday.Facts.day(tasks: 4, workMinutes: work, meetings: meetings)
          for facts in [
            TodayCalmCopy.facts(input, workIsStated: hide),
            MobileTodayCalmCopy.facts(input, workIsStated: hide),
          ] {
            let label = TodayWorkloadHeadline(facts: facts, hasMeetings: meetings > 0)
            #expect(label.tasks == "4 tasks left")
            #expect(label.work.count == (work != nil && !hide ? 2 : 1))
            #expect(label.events == (meetings > 0 ? "2 timed events left" : nil))
          }
        }
      }
    }
  }

  private func item(_ id: String, estimate: Int? = nil, time: Range<Int>? = nil, held: Bool = false) -> LorvexTask {
    var task = LorvexTask(
      id: id, title: id, notes: "", priority: .p2, status: .open, dueDate: nil,
      plannedDate: time == nil ? nil : LorvexDateFormatters.ymdUTC.date(from: "2026-12-20"),
      plannedTime: time, estimatedMinutes: estimate, tags: [])
    if held { task.delegation = .init(state: .assistant) }
    return task
  }

  private func day(_ tasks: [LorvexTask], at minutes: Int) -> LorvexCalmToday {
    LorvexCalmToday.build(
      tasks: tasks, events: [], doneToday: 0, nowMinutes: minutes,
      logicalDay: "2026-12-20", workingHours: 540..<1020)
  }

  @Test("The breakdown reconciles the exact total across a block boundary")
  func reconciles() {
    let tasks = [
      item("Working", estimate: 90, time: 540..<600),
      item("Check in", estimate: 40, time: 600..<615, held: true),
      item("Waiting", estimate: 120, held: true),
      item("Unscheduled", estimate: 16),
      item("Needs a time"),
    ]
    for (clock, expected) in [(565, [35, 15, nil, 16, nil]), (615, [90, nil, nil, 16, nil])] {
      let page = day(tasks, at: clock)
      let rows = page.items.map { $0.workMinutes(nowMinutes: clock) }
      #expect(rows == expected)
      #expect(rows.compactMap { $0 }.reduce(0, +) == page.workMinutes)
    }
  }

  @Test("Only unreserved personal work qualifies a duration as partial")
  func partialTime() {
    let booked = item("On the calendar", time: 560..<600)
    let unknown = item("Unscheduled")
    let held = item("With assistant", held: true)
    func estimate(_ tasks: [LorvexTask]) -> TodayWorkloadEstimate {
      TodayWorkloadEstimate(page: day(tasks, at: 565), missingEstimate: "No estimate")
    }
    let partial = estimate([booked, unknown, held])
    #expect(partial.summary == LorvexDurationFormat.minutes(35) + "+")
    #expect(partial.spoken == [LorvexDurationFormat.minutes(35, style: .spoken), "No estimate · 1"])
    let complete = estimate([booked, held])
    #expect(complete.summary == LorvexDurationFormat.minutes(35))
    #expect(complete.missing == nil)
    let none = estimate([unknown, held, item("Zero", estimate: 0)])
    #expect(none.summary == nil)
    #expect(none.missing == "No estimate · 2")
  }

  @MainActor
  private func scrollView(in view: NSView) -> NSScrollView? {
    if let scroll = view as? NSScrollView { return scroll }
    for child in view.subviews {
      if let scroll = scrollView(in: child) { return scroll }
    }
    return nil
  }

  @MainActor
  @Test("A short popover hugs its rows and a long one scrolls within the screen")
  func fits() async throws {
    _ = NSApplication.shared
    func height(_ tasks: [LorvexTask]) async throws -> CGFloat {
      var selected = [String]()
      let page = day(tasks, at: 565)
      let view = TodayWorkloadPanel(
        page: page, nowMinutes: 565, title: "\(tasks.count) tasks left", missingEstimate: "No estimate",
        delegated: "With assistant", open: { selected.append($0) }
      ).frame(width: 358).background(Color.white)
      let host = NSHostingView(rootView: view)
      host.setFrameSize(host.fittingSize)
      host.layoutSubtreeIfNeeded()
      #expect(host.frame.width == 358)
      guard tasks.count == 5 else { return host.frame.height }
      let panel = WorkloadPanelHost(
        contentRect: NSRect(origin: NSPoint(x: -20000, y: -20000), size: host.frame.size),
        styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
      panel.appearance = NSAppearance(named: .aqua)
      panel.contentView = host
      panel.orderBack(nil)
      defer { panel.orderOut(nil); panel.contentView = nil }
      let deadline = ContinuousClock.now + .seconds(5)
      while scrollView(in: host)?.documentView == nil, ContinuousClock.now < deadline {
        try await Task.sleep(for: .milliseconds(25))
      }
      let scroll = try #require(scrollView(in: host))
      panel.displayIfNeeded()
      host.layoutSubtreeIfNeeded()
      if let dir = ProcessInfo.processInfo.environment["LORVEX_TEST_SCREEN_DIR"] {
        let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: bitmap)
        try bitmap.representation(using: .png, properties: [:])?.write(
          to: URL(fileURLWithPath: dir).appendingPathComponent("panel.png"))
      }
      // Locate the first row relative to the actual viewport. The header
      // and the system scroller have different metrics across hosts.
      let viewport = host.convert(scroll.contentView.bounds, from: scroll.contentView)
      let point = host.convert(NSPoint(x: viewport.midX, y: viewport.minY + 24), to: nil)
      try #require(host.hitTest(host.convert(point, from: nil)) != nil)
      for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
        let event = try #require(
          NSEvent.mouseEvent(
            with: type, location: point, modifierFlags: [],
            timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: panel.windowNumber, context: nil,
            eventNumber: 1, clickCount: 1, pressure: 1))
        panel.sendEvent(event)
      }
      let timeout = ContinuousClock.now + .seconds(5)
      while selected.isEmpty, ContinuousClock.now < timeout {
        try await Task.sleep(for: .milliseconds(25))
      }
      #expect(selected == [tasks[0].id])
      return host.frame.height
    }
    let one = try await height([item("Edit the draft", estimate: 10)])
    let five = try await height([
      item("Review the agenda", estimate: 90, time: 540..<600), item("Write the updated schedule", estimate: 25),
      item("Check in with the venue"), item("Research train connections", estimate: 60, held: true),
      item("Follow up on the recordings and prepare a transcript", estimate: 10),
    ])
    let many = try await height((0..<60).map { item("Step \($0)", estimate: 15) })
    #expect(one > 48)
    #expect(one < five)
    #expect(five < many)
    #expect(many < 460)
  }
}

// An offscreen nonactivating panel needs the same key-window state as the
// popover the user just opened, without competing for the desktop.
@MainActor
private final class WorkloadPanelHost: NSPanel {
  override var isKeyWindow: Bool { true }
  override var canBecomeKey: Bool { true }
}
