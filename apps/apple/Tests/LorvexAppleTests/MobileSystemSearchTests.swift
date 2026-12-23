import CoreSpotlight
import Foundation
import LorvexCore
import Testing

@testable import LorvexMobile

private actor SearchRecorder: TaskSearchIndexing, ContentSearchIndexing {
  private(set) var tasks: [String] = []
  private(set) var lists: [String] = []
  private(set) var habits: [String] = []
  private(set) var events: [String] = []

  func replaceIndexedTasks(_ tasks: [TaskSearchIndexEntry]) { self.tasks = tasks.map(\.title) }
  func replaceIndexedLists(_ lists: [LorvexList]) { self.lists = lists.map(\.name) }
  func replaceIndexedHabits(_ habits: [LorvexHabit]) { self.habits = habits.map(\.name) }
  func replaceIndexedDailyReview(_ review: DailyReviewEntry?) {}
  func replaceIndexedCalendarEvents(_ events: [CalendarSearchIndexEntry]) { self.events = events.map(\.title) }
}

@Suite("The iPhone app in the system's search")
@MainActor
struct MobileSystemSearchTests {
  private let recorder = SearchRecorder()

  private func makeStore() throws -> MobileStore {
    MobileStore(
      core: try SwiftLorvexCoreService.inMemory(), taskSearchIndexer: recorder, contentSearchIndexer: recorder)
  }

  private func addDentist(_ store: MobileStore) async throws -> CalendarTimelineEvent {
    try await store.core.createCalendarEvent(
      title: "Dentist", startDate: store.logicalTodayString, endDate: nil, startTime: "09:00", endTime: "09:30",
      allDay: false, location: nil, notes: nil, recurrence: nil, timezone: nil, url: nil, color: nil,
      eventType: nil, personName: nil, attendees: nil)
  }

  @Test("Tasks, lists, habits and events become findable, and what was cancelled does not")
  func update() async throws {
    let store = try makeStore()
    _ = try await store.core.createTask(TaskCreateDraft(title: "Book the ferry"))
    let cancelled = try await store.core.createTask(TaskCreateDraft(title: "Call the plumber"))
    _ = try await store.core.cancelTask(id: cancelled.id)
    _ = try await store.core.createHabit(
      name: "Stretch", cue: "After breakfast", icon: nil, color: nil, targetCount: 1, cadence: .daily,
      milestoneTarget: nil)
    _ = try await addDentist(store)
    await store.updateSystemSearch()
    #expect(await recorder.tasks == ["Book the ferry"])
    #expect(await recorder.events == ["Dentist"])
    #expect(await recorder.habits == ["Stretch"])
    #expect(await !recorder.lists.isEmpty)
  }

  @Test("Erasing this device's data empties the system's search too")
  func clear() async throws {
    let store = try makeStore()
    _ = try await store.core.createTask(TaskCreateDraft(title: "Book the ferry"))
    _ = try await addDentist(store)
    await store.updateSystemSearch()
    await store.clearSystemSearch()
    #expect(await recorder.tasks.isEmpty)
    #expect(await recorder.lists.isEmpty)
    #expect(await recorder.habits.isEmpty)
    #expect(await recorder.events.isEmpty)
  }

  @Test("A chosen result opens its task")
  func open() async throws {
    let store = try makeStore()
    let task = try await store.core.createTask(TaskCreateDraft(title: "Book the ferry"))
    let activity = NSUserActivity(activityType: CSSearchableItemActionType)
    activity.userInfo = [CSSearchableItemActivityIdentifier: "lorvex-task:\(task.id)"]
    store.continueSearchResultActivity(activity)
    #expect(store.routePath == [.task(task.id)])
  }

  @Test("Going on in the app opens the Tasks home on the same words")
  func searchInApp() async throws {
    let store = try makeStore()
    store.tasksRoutePath = [.workspace(.habits)]
    store.openTaskSearch(for: " ")
    #expect(store.selectedTab == .today)
    store.openTaskSearch(for: "ferry")
    #expect(store.selectedTab == .tasks)
    #expect(store.tasksRoutePath.isEmpty)
    #expect(store.pendingTaskSearch == "ferry")
  }

  @Test("A chosen event opens over its day in the calendar")
  func openEvent() async throws {
    let store = try makeStore()
    let event = try await addDentist(store)
    let load = store.applyRouteNavigation(.event(event.eventID))
    #expect(store.selectedTab == .calendar)
    await load?()
    #expect(store.calendarPendingDayKey == event.startDate)
    #expect(store.calendarLinkedEvent?.title == "Dentist")
  }
}
