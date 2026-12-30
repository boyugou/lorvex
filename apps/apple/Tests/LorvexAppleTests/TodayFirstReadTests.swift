import Foundation
@testable import LorvexCore
import Testing

@testable import LorvexApple
@testable import LorvexMobile

/// A first load shows the day whole: the tasks do not appear before the events,
/// habits, and finished tasks that are drawn above and between them.
@MainActor
@Suite("Today on the first load")
struct TodayFirstReadTests {
  /// The sample day with one timed event on it.
  private func makeCore() async throws -> StubCoreService {
    let core = StubCoreService(preview: try await makeSeededInMemoryCore())
    _ = try await core.preview.createCalendarEvent(
      title: "Standup", startDate: seedToday(), endDate: seedToday(), startTime: "15:00", endTime: "15:30",
      allDay: false, location: nil, notes: nil)
    return core
  }

  @Test("An incomplete calendar cannot promise the whole working day on either screen")
  func availabilityRequiresCalendar() async throws {
    let core = try await makeCore()
    let phone = MobileStore(core: core)
    let mac = AppStore(core: core)
    await phone.refresh()
    await mac.refresh()
    let day = phone.logicalTodayString
    let calendar = LorvexDateFormatters.gregorianCalendar(timeZone: phone.logicalTimeZone)
    let tick = try #require(calendar.date(bySettingHour: 10, minute: 0, second: 0, of: Date()))
    let partial = CalendarTimelineSnapshot(from: day, to: day, events: [], truncated: true, nextOffset: 1)
    phone.separateTodayTimeline = nil
    phone.calendarTimeline = partial
    mac.calendarTimeline = partial
    #expect(phone.calmToday(at: tick).workWindow == nil)
    #expect(mac.calmToday(nowMinutes: 600).workWindow == nil)
    let complete = CalendarTimelineSnapshot(from: day, to: day, events: [], truncated: false, nextOffset: nil)
    phone.separateTodayTimeline = complete
    mac.calendarTimeline = complete
    #expect(phone.calmToday(at: tick).workWindow != nil)
    #expect(mac.calmToday(nowMinutes: 600).workWindow != nil)
  }

  @Test("The iPhone shows the day's events, habits, and hours with its tasks")
  func phone() async throws {
    let core = try await makeCore()
    let store = MobileStore(core: core)
    #expect(store.holdsNoDay)
    // The week's review is read after Today. Holding it shows what the page
    // has the moment its tasks appear.
    let gate = ReviewGate()
    core.weeklySnapshotReadGate = { _ in await gate.hold() }
    let load = Task { await store.refresh() }
    await gate.waitUntilHeld()

    #expect(!store.snapshot.today.tasks.isEmpty)
    let events = store.todayScheduleEvents.map(\.id)
    let habits = store.habits
    let done = store.doneTodayTasks.map(\.id)
    let end = store.workdayEndMinutes
    #expect(!events.isEmpty)
    #expect(habits?.habits.isEmpty == false)
    #expect(store.lists != nil)
    #expect(end != nil)

    core.weeklySnapshotReadGate = nil
    await gate.release()
    _ = await load.value
    #expect(store.todayScheduleEvents.map(\.id) == events)
    #expect(store.habits == habits)
    #expect(store.doneTodayTasks.map(\.id) == done)
    #expect(store.workdayEndMinutes == end)
  }

  @Test("The first tasks after an empty day arrive with their appointment", arguments: [false, true])
  func firstTasksAfterEmptyDay(inbound: Bool) async throws {
    let core = StubCoreService(preview: try makeInMemoryCore())
    let store = MobileStore(core: core)
    await store.refresh()
    let day = try #require(store.snapshot.today.logicalDay)
    #expect(store.snapshot.today.tasks.isEmpty)
    let far = try #require(LorvexDateFormatters.ymdUTCAddingDays(day, days: 42))
    let end = try #require(LorvexDateFormatters.ymdUTCAddingDays(far, days: 6))
    await store.refreshCalendarTimeline(from: far, to: end)
    let planned = try #require(LorvexDateFormatters.ymdUTC.date(from: day))
    let task = try await core.preview.createTask(.init(title: "Check the draft", plannedDate: planned))
    _ = try await core.preview.createCalendarEvent(
      title: "Planning", startDate: day, endDate: day, startTime: "14:00", endTime: "14:30",
      allDay: false, location: nil, notes: nil)

    // Hold the wider Calendar read. The meeting above the list must already
    // be there when the first row becomes a tap target.
    let gate = ReviewGate()
    core.loadCalendarTimelineGate = { from, to in
      if from != to { await gate.hold() }
    }
    let load = Task {
      if inbound {
        await store.reloadInboundDomains([.today, .calendar])
      } else {
        await store.refresh()
      }
    }
    await gate.waitUntilHeld()
    #expect(store.snapshot.today.tasks.map(\.id) == [task.id])
    #expect(store.todayScheduleEvents.map(\.title) == ["Planning"])
    #expect(store.calendarTimeline?.from == far)
    await gate.release()
    await load.value
    #expect(store.todayScheduleEvents.map(\.title) == ["Planning"])
    #expect(store.calendarTimeline?.from == far)
  }

  @Test("The Mac shows the day's events, habits, and hours with its tasks")
  func mac() async throws {
    let core = try await makeCore()
    let store = AppStore(core: core)
    #expect(!store.todayStorage.holdsDay)
    let gate = ReviewGate()
    core.weeklySnapshotReadGate = { _ in await gate.hold() }
    let load = Task { await store.refresh() }
    await gate.waitUntilHeld()

    #expect(store.todayStorage.holdsDay)
    #expect(!store.today.tasks.isEmpty)
    let events = store.todayScheduleEvents.map(\.id)
    let habits = store.habits
    #expect(!events.isEmpty)
    #expect(habits?.habits.isEmpty == false)
    #expect(store.lists != nil)
    #expect(store.workdayEndMinutes != nil)

    core.weeklySnapshotReadGate = nil
    await gate.release()
    await load.value
    #expect(store.todayScheduleEvents.map(\.id) == events)
    #expect(store.habits == habits)
  }

  @Test("A window the calendar asked for is not replaced by today's")
  func keepsARequestedWindow() async throws {
    let core = StubCoreService(preview: try await makeSeededInMemoryCore())
    let store = AppStore(core: core)
    let month = CalendarTimelineWindow(from: "2027-03-01", to: "2027-03-31")
    store.calendarStorage.requestedWindow = month
    let gate = ReviewGate()
    core.weeklySnapshotReadGate = { _ in await gate.hold() }
    let load = Task { await store.refresh() }
    await gate.waitUntilHeld()
    #expect(store.calendarTimeline == nil)
    core.weeklySnapshotReadGate = nil
    await gate.release()
    await load.value
    #expect(store.calendarTimeline?.from == month.from)
  }

  @Test("Habits and lists from before the first day are read again with it")
  func olderHabitsAndLists() async throws {
    let core = try await makeCore()
    let phone = MobileStore(core: core)
    let mac = AppStore(core: core)
    let (habits, lists) = (try await core.loadHabits(date: seedToday()), try await core.loadLists())
    (phone.habits, phone.lists) = (habits, lists)
    (mac.habits, mac.lists) = (habits, lists)
    _ = try await core.preview.createHabit(name: "Stretch", cue: nil, targetCount: 1)
    _ = try await core.preview.createList(name: "Garden", description: nil)

    _ = await phone.refresh()
    await mac.refresh()
    #expect(phone.habits?.habits.contains { $0.name == "Stretch" } == true)
    #expect(phone.lists?.lists.contains { $0.name == "Garden" } == true)
    #expect(mac.habits?.habits.contains { $0.name == "Stretch" } == true)
    #expect(mac.lists?.lists.contains { $0.name == "Garden" } == true)
  }

  @Test("A first load that fails says so until a retry reads the day")
  func failure() async throws {
    let core = StubCoreService(preview: try await makeSeededInMemoryCore())
    core.loadTodayError = .validation(field: "today", message: "Unreadable.")
    let phone = MobileStore(core: core)
    let mac = AppStore(core: core)
    _ = await phone.refresh()
    await mac.refresh()
    #expect(phone.holdsNoDay)
    #expect(phone.todayLoadFailure != nil)
    #expect(!mac.todayStorage.holdsDay)
    #expect(mac.todayLoadFailureState()?.message == phone.todayLoadFailure)

    // The Mac's retry takes the panel away until the load answers.
    mac.todayLoadFailureState()?.action?.handler()
    #expect(mac.todayLoadFailureState() == nil)
    while mac.todayStorage.loadFailure == nil { await Task.yield() }
    #expect(mac.todayLoadFailureState() != nil)

    core.loadTodayError = nil
    _ = await phone.refresh()
    await mac.refresh()
    #expect(!phone.holdsNoDay)
    #expect(phone.todayLoadFailure == nil)
    #expect(mac.todayStorage.holdsDay)
    #expect(mac.todayLoadFailureState() == nil)
  }
}

@Test("The note's time belongs to the workspace day, with a date for a plan sent in advance")
func briefingTimestampUsesWorkspaceDay() throws {
  var today = TodaySnapshot(
    summary: "", tasks: [], briefing: "Start with the draft.",
    logicalDay: "2026-12-30", timezone: "America/Los_Angeles", localChangeSequence: 0)
  #expect(today.briefingTimeLabel == nil)
  let zone = try #require(TimeZone(identifier: "America/Los_Angeles"))
  let written = try Date("2026-12-31T03:30:00Z", strategy: .iso8601)
  today.briefingUpdatedAt = written
  #expect(today.briefingTimeLabel == LorvexDateFormatters.clockTime(written, timeZone: zone))
  today.logicalDay = "2026-12-31"
  #expect(today.briefingTimeLabel == LorvexDateFormatters.dayAndClockTime(written, timeZone: zone))
  today.timezone = "Unknown/Zone"
  #expect(today.briefingTimeLabel == nil)
}
