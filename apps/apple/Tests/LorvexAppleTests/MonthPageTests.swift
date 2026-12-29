import AppKit
import SwiftUI
import Testing

@testable import LorvexApple
@testable import LorvexCore

@Suite("Mac date controls")
struct MonthPageTests {
  @Test("History stops on each exact boundary, including months that only partly overlap it")
  func historyLimits() throws {
    let window = try #require(HabitHistoryWindow(today: "2026-12-29"))
    let calendar = LorvexDateFormatters.displayCalendar(timeZone: .gmt, locale: Locale(identifier: "zh_CN"))
    let first = MonthPage(containing: window.dates.lowerBound, calendar: calendar, bounds: window.dates)
    let last = MonthPage(containing: window.dates.upperBound, calendar: calendar, bounds: window.dates)
    #expect(first.adjacent(-1) == nil)
    #expect(last.adjacent(1) == nil)
    #expect(first.adjacent(1) != nil)
    #expect(last.adjacent(-1) != nil)
    let december = (0..<6).flatMap(last.days)
    let allowed = december.filter(last.allows)
    #expect(allowed.last == window.dates.upperBound)
    let monday = try #require(PlannedDayBridge.storageDate(forLogicalDay: "2026-12-28"))
    #expect(allowed.contains(monday))
    #expect((0..<6).flatMap(first.days).first(where: first.allows) == window.dates.lowerBound)
    let following = MonthPage(containing: try #require(first.adjacent(1)), calendar: calendar, bounds: window.dates)
    #expect(following.adjacent(-1) == first.start)
  }

  @Test(
    "Each week starts on the local first weekday and every cell retains its date across daylight saving",
    arguments: ["America/Los_Angeles", "Asia/Shanghai", "Pacific/Auckland", "GMT"])
  func localCalendar(_ zoneName: String) throws {
    let zone = try #require(TimeZone(identifier: zoneName))
    let calendar = LorvexDateFormatters.displayCalendar(timeZone: zone, locale: Locale(identifier: "en_GB"))
    let march = try #require(PlannedDayBridge.displayDate(forLogicalDay: "2024-03-01", timeZone: zone))
    let page = MonthPage(containing: march, calendar: calendar, bounds: nil)
    let days = (0..<6).flatMap(page.days)
    #expect(days.count == 42)
    let start = try #require(days.first)
    #expect(calendar.component(.weekday, from: start) == calendar.firstWeekday)
    #expect(days.allSatisfy(page.allows))
    for (i, day) in days.enumerated() {
      let key = PlannedDayBridge.storageDate(forLocalInstant: day, timeZone: zone)
      #expect(key == PlannedDayBridge.storageDate(forLogicalDay: "2024-02-26", addingDays: i))
    }
  }
}

/// Send events only to an offscreen test panel. Start at zero so the first
/// press removes the Skip action and can change the position of the counter.
@MainActor
@Test(.enabled(if: ProcessInfo.processInfo.environment["LORVEX_SCRATCH_DIR"] != nil))
func habitDayPointerTargets() async throws {
  let core = try makeInMemoryCore()
  let habit = try await core.createHabit(
    name: "Walk", cue: nil, icon: nil, color: nil, targetCount: 5, cadence: .daily)
  let store = AppStore(core: core)
  await store.refresh()
  let today = store.logicalTodayDateString
  let yesterday = try #require(LorvexDateFormatters.ymdUTCAddingDays(today, days: -1))
  let view = HabitHistoryEditor(store: store, habit: habit, selection: HabitHistorySelection(id: today))
  try await withHabitPanel(view) { host, click in
    let compact = host.fittingSize
    let plus = CGPoint(x: compact.width - 30, y: compact.height - 31)
    try await click(plus)
    try await click(plus)
    #expect(await store.habitHistoryReading(id: habit.id, key: today)?.count == 2)
    let dateRow = compact.height / 2
    try await click(CGPoint(x: 31, y: dateRow))
    try await click(plus)
    #expect(await store.habitHistoryReading(id: habit.id, key: yesterday)?.count == 1)
    #expect(await store.habitHistoryReading(id: habit.id, key: today)?.count == 2)
    try await click(CGPoint(x: compact.width / 2, y: dateRow))
    let expanded = host.fittingSize
    #expect(expanded.width == compact.width)
    try #require(expanded.height > compact.height)
    try await click(CGPoint(x: 35, y: expanded.height - 28))
    #expect(host.fittingSize == compact)
    try await click(plus)
    #expect(await store.habitHistoryReading(id: habit.id, key: today)?.count == 3)
  }
}

@MainActor
private func withHabitPanel(
  _ view: some View,
  run: (NSView, (CGPoint) async throws -> Void) async throws -> Void
) async throws {
  let host = NSHostingView(rootView: view.environment(\.layoutDirection, .leftToRight))
  let panel = NSPanel(
    contentRect: NSRect(origin: CGPoint(x: -20000, y: -20000), size: host.fittingSize),
    styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
  panel.contentView = host
  panel.orderBack(nil)
  defer { panel.orderOut(nil); panel.contentView = nil }

  func settle() async throws {
    try await Task.sleep(for: .milliseconds(250))
    panel.setContentSize(host.fittingSize)
    host.layoutSubtreeIfNeeded()
  }
  func click(_ point: CGPoint) async throws {
    for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
      let event = try #require(
        NSEvent.mouseEvent(
          with: type, location: host.convert(point, to: nil), modifierFlags: [],
          timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: panel.windowNumber, context: nil,
          eventNumber: 1, clickCount: 1, pressure: 1))
      panel.sendEvent(event)
    }
    try await settle()
  }
  try await settle()
  try await run(host, click)
}

/// Exercise actual hit testing, including the inspector gesture on the row.
@MainActor
@Test(.enabled(if: ProcessInfo.processInfo.environment["LORVEX_SCRATCH_DIR"] != nil))
func habitTodayPointerTargets() async throws {
  let core = try makeInMemoryCore()
  let store = AppStore(core: core)
  let today = store.logicalTodayDateString
  let habit = try await core.createHabit(name: "Walk", cue: nil, icon: nil, color: nil, targetCount: 1, cadence: .daily)
  let stats = try await core.getHabitStats(id: habit.id)
  for (width, count, target, skipped, loaded) in [
    (900, 0, 1, false, true), (900, 1, 1, false, true), (900, 0, 1, true, false),
    (900, 1, 3, false, true), (900, 3, 3, false, true), (320, 0, 1, false, true),
  ] {
    let width = CGFloat(width)
    var item = habit
    item.completionsToday = count
    item.targetCount = target
    item.isSkipped = skipped
    let layout = HabitBoardLayout(width: width, habit: item, day: today)
    var adjustments: [Int] = []
    var selected = false
    let card = HabitMomentumCard(
      habit: item, stats: loaded ? stats : nil, isSelected: false,
      adjust: { adjustments.append($0) }, reset: {}, toggleSkip: {}, select: { selected = true },
      edit: {}, archive: {}, delete: {}, canMoveUp: false, canMoveDown: false,
      moveUp: {}, moveDown: {}, historyStore: store, board: layout)
    try await withHabitPanel(card.frame(width: width)) { host, click in
      let inset = LorvexDesign.Spacing.m
      let height = host.fittingSize.height
      let dayWidth = (layout?.historyWidth ?? (width - inset * 2)) / 7
      let right = CGPoint(x: width - inset - dayWidth / 2, y: layout == nil ? height - inset - 14 : height / 2)
      try await click(right)
      let expected = count == target && target > 1 ? [] : [target > 1 ? 1 : 0]
      #expect(adjustments == expected)
      #expect(!selected, "Today cell at width \(width), \(count)/\(target)")
      if layout != nil {
        try await click(CGPoint(x: HabitBoardMetrics.ringInset + HabitBoardMetrics.ringDiameter / 2, y: height / 2))
        #expect(adjustments == expected + expected)
        #expect(!selected)
      }
    }
  }
}

/// Click real history cells against a fresh database. No history operation
/// may invoke the ring action or present the inspector.
@MainActor
@Test(.enabled(if: ProcessInfo.processInfo.environment["LORVEX_SCRATCH_DIR"] != nil))
func habitPastPointerTargets() async throws {
  let core = try makeInMemoryCore()
  let store = AppStore(core: core)
  let today = store.logicalTodayDateString
  let prior = try #require(LorvexDateFormatters.ymdUTCAddingDays(today, days: -1))
  let earlier = try #require(LorvexDateFormatters.ymdUTCAddingDays(today, days: -2))
  for target in [1, 3] {
    let habit = try await core.createHabit(
      name: "Practice \(target)", cue: nil, icon: nil, color: nil, targetCount: target, cadence: .daily)
    let id = habit.id
    _ = try await core.adjustHabitCompletion(id: id, date: today, delta: 1)
    _ = try await core.skipHabit(id: id, date: prior)
    await store.refresh()
    let item = try #require(store.habits?.habits.first { $0.id == id })
    func exercise(_ width: CGFloat, clicks: Int) async throws {
      let layout = HabitBoardLayout(width: width, habit: item, day: today)
      let stats = try await core.getHabitStats(id: id)
      let card = HabitMomentumCard(
        habit: item, stats: stats, isSelected: false, adjust: { _ in Issue.record("Adjusted today") },
        reset: {}, toggleSkip: {}, select: { Issue.record("Opened inspector") },
        edit: {}, archive: {}, delete: {}, canMoveUp: false, canMoveDown: false,
        moveUp: {}, moveDown: {}, historyStore: store, board: layout)
      try await withHabitPanel(card.frame(width: width)) { host, click in
        let inset = LorvexDesign.Spacing.m
        let height = host.fittingSize.height
        let w = (layout?.historyWidth ?? (width - inset * 2)) / 7
        let y = layout == nil ? height - inset - 14 : height / 2
        let yesterday = CGPoint(x: width - inset - w * 1.5, y: y)
        let window = try #require(host.window)
        let rightClick = try #require(
          NSEvent.mouseEvent(
            with: .rightMouseDown, location: host.convert(yesterday, to: nil), modifierFlags: [],
            timestamp: 0, windowNumber: window.windowNumber, context: nil,
            eventNumber: 1, clickCount: 1, pressure: 1))
        let menu = try #require(host.menu(for: rightClick))
        let date = try #require(LorvexDateFormatters.utcMidnight(ofDayKey: prior))
        let label = LorvexDateFormatters.string(date, dateStyle: .medium, timeZone: .gmt)
        #expect(menu.items.contains { $0.title.contains(label) })
        for _ in 0..<clicks { try await click(yesterday) }
        if layout != nil { try await click(CGPoint(x: width - inset - w * 2.5, y: y)) }
      }
    }
    try await exercise(900, clicks: target)
    let changed = try #require(await store.habitHistoryReading(id: id, key: prior))
    #expect(changed.count == target && !changed.skipped)
    #expect(await store.habitHistoryReading(id: id, key: earlier)?.count == 1)
    try await exercise(320, clicks: 1)
    #expect(await store.habitHistoryReading(id: id, key: prior)?.count == (target == 1 ? 0 : target))
    #expect(await store.habitHistoryReading(id: id, key: today)?.count == 1)
    #expect(store.habits?.habits.first { $0.id == id }?.completionsToday == 1)
  }
}
