import Foundation
import LorvexCore
import Testing

@testable import LorvexApple

/// A click on a row opens its inspector or closes it; the second click of a
/// double-click must not undo the first.
@MainActor
@Suite
struct InspectorClickGateTests {
  /// The time the gate reads, moved by each test between clicks.
  private final class Clock {
    var time: TimeInterval = 1_000
  }

  private let clock = Clock()

  private func makeStore(events: [CalendarTimelineEvent] = []) async throws -> AppStore {
    let store = AppStore(core: try await makeSeededInMemoryCore())
    let clock = clock
    store.inspectorClickGate = InspectorClickGate(now: { clock.time }, interval: { 0.5 })
    store.calendarTimeline = CalendarTimelineSnapshot(
      from: "2026-06-15", to: "2026-06-21", events: events, truncated: false, nextOffset: nil)
    return store
  }

  private func clickTask(_ id: LorvexTask.ID, in store: AppStore, after seconds: TimeInterval) {
    clock.time += seconds
    store.toggleTaskInspector(id) { store.selectedTaskID = id }
  }

  @Test
  func aDoubleClickOnAClosedTaskLeavesItOpen() async throws {
    let store = try await makeStore()
    clickTask("a", in: store, after: 0)
    clickTask("a", in: store, after: 0.2)
    #expect(store.selectedTaskID == "a")
  }

  @Test
  func aDoubleClickOnTheOpenTaskLeavesItClosed() async throws {
    let store = try await makeStore()
    clickTask("a", in: store, after: 0)
    clickTask("a", in: store, after: 2)
    clickTask("a", in: store, after: 0.2)
    #expect(store.selectedTaskID == nil)
  }

  @Test
  func clicksFartherApartThanTheIntervalOpenAndClose() async throws {
    let store = try await makeStore()
    clickTask("a", in: store, after: 0)
    clickTask("a", in: store, after: 0.6)
    #expect(store.selectedTaskID == nil)
    clickTask("a", in: store, after: 0.6)
    #expect(store.selectedTaskID == "a")
  }

  @Test
  func theLaterClicksOfARunOfQuickClicksDoNothing() async throws {
    let store = try await makeStore()
    clickTask("a", in: store, after: 0)
    // Each click comes within the interval of the one before it, and the
    // last two come later than the interval after the first.
    for _ in 0..<3 { clickTask("a", in: store, after: 0.3) }
    #expect(store.selectedTaskID == "a")
  }

  @Test
  func aQuickClickOnAnotherTaskMovesTheSelection() async throws {
    let store = try await makeStore()
    clickTask("a", in: store, after: 0)
    clickTask("b", in: store, after: 0.1)
    #expect(store.selectedTaskID == "b")
    clickTask("a", in: store, after: 0.1)
    #expect(store.selectedTaskID == "a")
  }

  @Test
  func aClickRightAfterEscapeOpensTheTaskAgain() async throws {
    let store = try await makeStore()
    clickTask("a", in: store, after: 0)
    clock.time += 0.1
    #expect(store.dismissOpenInspector())
    clickTask("a", in: store, after: 0.1)
    #expect(store.selectedTaskID == "a")
  }

  @Test
  func returnPressedTwiceQuicklyOpensAndCloses() async throws {
    let store = try await makeStore()
    InspectorClickGate.pressingKey { store.toggleHabitInspector("h") }
    #expect(store.selectedHabitID == "h")
    clock.time += 0.1
    InspectorClickGate.pressingKey { store.toggleHabitInspector("h") }
    #expect(store.selectedHabitID == nil)
    // A key press is not counted, so a click right after it is a click of
    // its own.
    clock.time += 0.1
    store.toggleHabitInspector("h")
    #expect(store.selectedHabitID == "h")
  }

  @Test
  func aDoubleClickOnAHabitLeavesItOpen() async throws {
    let store = try await makeStore()
    store.selection = .habits
    store.toggleHabitInspector("h")
    clock.time += 0.2
    store.toggleHabitInspector("h")
    #expect(store.selectedHabitID == "h")
    clock.time += 1
    store.toggleHabitInspector("h")
    #expect(store.selectedHabitID == nil)
  }

  @Test(arguments: [SidebarSelection.today, .calendar])
  func aDoubleClickOnAnEventLeavesItOpen(_ workspace: SidebarSelection) async throws {
    let event = CalendarTimelineEvent(
      id: "e", title: "Event", source: "Work", editable: true,
      startDate: "2026-06-16", startTime: "09:00", endDate: "2026-06-16", endTime: "10:00",
      allDay: false, location: nil, color: nil, eventType: "event", timezone: nil,
      isRecurring: false)
    let store = try await makeStore(events: [event])
    store.selection = workspace
    let toggle = {
      workspace == .today
        ? store.toggleTodayEventSelection(event) : store.toggleCalendarEventSelection(event)
    }
    toggle()
    clock.time += 0.2
    toggle()
    #expect(store.selectedCalendarEventID == "e")
    clock.time += 1
    toggle()
    #expect(store.selectedCalendarEventID == nil)
  }
}
