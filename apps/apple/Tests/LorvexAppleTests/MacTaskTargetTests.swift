#if os(macOS)
  import AppKit
  import SwiftUI
  import Testing
  @testable import LorvexApple
  @testable import LorvexCore

  @MainActor
  @Test(.enabled(if: ProcessInfo.processInfo.environment["LORVEX_SCROLL_BENCH"] == "1"))
  func taskRowCompletionHitTarget() async throws {
    let today = PlannedDayBridge.storageDate(forLocalInstant: Date(), timeZone: .current)
    let titles = [
      "Book the room", "Share the day plan · 讨论每周任务进度",
      "Review the proposed program for the conference and send comments to the planning team",
      "Ask about train times", "Pay invoice", "Recheck itinerary",
    ]
    let tasks = titles.enumerated().map { n, title in
      var task = LorvexTask(
        id: "row-\(n)", title: title, notes: "",
        priority: .p2, status: n == 4 ? .completed : .open,
        dueDate: n == 0 || n == 5 ? nil : today.addingTimeInterval(86400),
        plannedDate: n == 1 || n == 2 ? today : nil,
        estimatedMinutes: n == 0 ? nil : 25, tags: n == 0 ? [] : ["planning", "draft", "shortlist"])
      if n == 1 { task.plannedTime = 540..<690 }
      if n == 5 {
        task.plannedDate = today.addingTimeInterval(172800)
        task.plannedTime = 780..<805
      }
      return task
    }
    let sizes: [CGFloat] = [300, 516, 600, 900]
    for (width, dark) in sizes.flatMap({ [($0, false), ($0, true)] }) {
      var toggles = [String]()
      var opens = [String]()
      let rows = VStack(spacing: 0) {
        ForEach(tasks) { task in
          LorvexTaskRow(
            task: task, isBlocked: task.id == "row-3",
            owningList: task.id == "row-0" ? nil : .init(name: "Studio", icon: nil, tint: .blue),
            onToggleComplete: { toggles.append(task.id) }
          )
          .onTapGesture { opens.append(task.id) }
        }
      }
      .frame(width: width, height: 750, alignment: .topLeading)
      .background(dark ? Color(nsColor: .windowBackgroundColor) : .white)
      let host = NSHostingView(rootView: rows)
      let panel = NSPanel(
        contentRect: NSRect(x: -20000, y: -20000, width: width, height: 750),
        styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
      panel.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
      panel.contentView = host
      panel.orderBack(nil)
      defer { panel.orderOut(nil); panel.contentView = nil }
      try await Task.sleep(for: .milliseconds(260))
      if let dir = ProcessInfo.processInfo.environment["LORVEX_TEST_TASK_ROW_CAPTURES"] {
        let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: bitmap)
        let png = try #require(bitmap.representation(using: .png, properties: [:]))
        try png.write(
          to: URL(fileURLWithPath: dir).appendingPathComponent("rows-\(dark ? "dark-" : "")\(Int(width)).png"))
      }
      func click(x: CGFloat) throws {
        let point = host.convert(NSPoint(x: x, y: 26), to: nil)
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
          let event = try #require(
            NSEvent.mouseEvent(
              with: type, location: point, modifierFlags: [],
              timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: panel.windowNumber, context: nil,
              eventNumber: 1, clickCount: 1, pressure: 1))
          panel.sendEvent(event)
        }
      }
      try click(x: 20)
      try await Task.sleep(for: .milliseconds(100))
      #expect(toggles == ["row-0"])
      #expect(opens.isEmpty)
      try click(x: 64)
      try await Task.sleep(for: .milliseconds(100))
      #expect(toggles == ["row-0"])
      #expect(opens == ["row-0"])
    }
  }
#endif
