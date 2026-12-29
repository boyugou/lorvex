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
