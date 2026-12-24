import Foundation
import LorvexCore
import Testing

@testable import LorvexApple

@Test
func menuBarStatusActionsMapToStableNativeCommandActions() {
  #expect(MenuBarStatusAction.openMain.commandAction == .openWindow(.main))
  #expect(MenuBarStatusAction.quit.commandAction == .quitApplication)
}

@Test
func menuBarSecondaryEntriesExposeCompactNativeOrder() {
  #expect(MenuBarStatusAction.openMain.title == "Open Lorvex")
  #expect(MenuBarStatusAction.quit.title == "Quit Lorvex")
}

/// The scope switch lists its segments by hand, because a `ForEach` inside a
/// `ViewThatFits` candidate can trap. This pins the hand-written list to the
/// enum, so a scope added later is not silently left out of the switch.
@Test
func menuBarScopeSwitchOffersEveryScopeInOrder() {
  #expect(MenuBarScope.allCases == [.today, .week])
  #expect(MenuBarScope.allCases.map(\.title).count == Set(MenuBarScope.allCases.map(\.title)).count)
}

@MainActor
@Test
func todayAndTheMenuBarPanelReadTheWholeDayWhileAllTasksSearches() async throws {
  let suiteName = "MenuBarStatusViewTests.\(UUID().uuidString)"
  let defaults = try #require(UserDefaults(suiteName: suiteName))
  defaults.removePersistentDomain(forName: suiteName)
  let store = AppStore(core: try await makeSeededInMemoryCore(), defaults: defaults)
  await store.refresh()
  let day = store.today.tasks.filter(\.status.isActionable)
  let target = try #require(day.first)
  #expect(day.count > 1)

  store.selection = .tasks
  store.searchText = target.title

  #expect(Set(store.calmToday.items.map(\.id)) == Set(day.map(\.id)))
}

@MainActor
@Test
func menuBarOpeningPreservesTheMonthInTheMainWindow() async throws {
  let core = try await makeSeededInMemoryCore()
  let store = AppStore(core: core)
  await store.refresh()
  store.selection = .calendar
  let farMonth = Date.now.addingTimeInterval(80 * 86400)
  try await store.refreshCalendarTimeline(anchorDate: farMonth, dayCount: 42)
  let month = try #require(store.calendarTimeline)
  let token = store.calendarTimelineLoadToken

  let today = store.logicalTodayDateString
  let seventh = try #require(LorvexDateFormatters.ymdUTCAddingDays(today, days: 7))
  let eighth = try #require(LorvexDateFormatters.ymdUTCAddingDays(today, days: 8))
  let task = try await core.createTask(title: "Prepare the agenda", notes: "")
  let later = try await core.createTask(title: "Share the minutes", notes: "")
  let planned = try await planTask(core, task.id, on: seventh)
  try await planTask(core, later.id, on: eighth)
  let event = try await core.createCalendarEvent(
    title: "Planning", startDate: today, endDate: nil, startTime: "09:00",
    endTime: "09:30", allDay: false, location: nil, notes: nil, recurrence: nil,
    timezone: nil, url: nil, color: nil, eventType: nil, personName: nil, attendees: nil)

  let schedule = await MenuBarSchedule.read(.init(store), store: store)
  #expect(!schedule.needsRetry)
  #expect(schedule.today.contains { $0.eventID == event.id })
  #expect(schedule.week.contains { $0.key == seventh && $0.tasks.contains { $0.id == task.id } })
  #expect(!schedule.week.contains { $0.key == today || $0.key == eighth })

  #expect(store.calendarTimeline?.from == month.from)
  #expect(store.calendarTimeline?.to == month.to)
  #expect(store.calendarTimelineLoadToken == token)

  store.selection = .tasks
  await store.toggleTaskCompletion(planned)
  let next = MenuBarSchedule.Key(store)
  #expect(next != schedule.key)
  let refreshed = await MenuBarSchedule.read(next, store: store, previous: schedule)
  #expect(!refreshed.needsRetry)
  #expect(!refreshed.week.flatMap(\.tasks).contains { $0.id == task.id })
}

@MainActor
@Test
func menuBarFailedScheduleCanRetryWithoutClaimingAFreeWeek() async throws {
  let core = StubCoreService(preview: try await makeSeededInMemoryCore())
  let store = AppStore(core: core)
  core.loadCalendarTimelineError = .unsupportedOperation("Injected timeline failure")
  let failed = await MenuBarSchedule.read(.init(store), store: store)
  #expect(failed.needsRetry)
  #expect(store.errorMessage == nil)
  core.loadCalendarTimelineError = nil
  let retry = MenuBarSchedule.Key(store, retry: 1)
  #expect(!failed.covers(retry))
  let loaded = await MenuBarSchedule.read(retry, store: store, previous: failed)
  #expect(!loaded.needsRetry)
  #expect(core.loadCalendarTimelineCallCount == 2)
}
