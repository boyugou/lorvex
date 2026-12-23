import CoreSpotlight
import Foundation
import LorvexCore
import Testing

@testable import LorvexMobile

private actor SearchRecorder: TaskSearchIndexing, ContentSearchIndexing {
  private(set) var tasks: [String] = []
  private(set) var lists: [String] = []
  private(set) var habits: [String] = []

  func replaceIndexedTasks(_ tasks: [TaskSearchIndexEntry]) { self.tasks = tasks.map(\.title) }
  func replaceIndexedLists(_ lists: [LorvexList]) { self.lists = lists.map(\.name) }
  func replaceIndexedHabits(_ habits: [LorvexHabit]) { self.habits = habits.map(\.name) }
  func replaceIndexedDailyReview(_ review: DailyReviewEntry?) {}
  func replaceIndexedCalendarEvents(_ events: [CalendarSearchIndexEntry]) {}
}

@Suite("The iPhone app in the system's search")
@MainActor
struct MobileSystemSearchTests {
  private let recorder = SearchRecorder()

  private func makeStore() throws -> MobileStore {
    MobileStore(
      core: try SwiftLorvexCoreService.inMemory(), taskSearchIndexer: recorder, contentSearchIndexer: recorder)
  }

  @Test("Tasks, lists and habits become findable, and what was cancelled does not")
  func update() async throws {
    let store = try makeStore()
    _ = try await store.core.createTask(TaskCreateDraft(title: "Book the ferry"))
    let cancelled = try await store.core.createTask(TaskCreateDraft(title: "Call the plumber"))
    _ = try await store.core.cancelTask(id: cancelled.id)
    _ = try await store.core.createHabit(
      name: "Stretch", cue: "After breakfast", icon: nil, color: nil, targetCount: 1, cadence: .daily,
      milestoneTarget: nil)
    await store.updateSystemSearch()
    #expect(await recorder.tasks == ["Book the ferry"])
    #expect(await recorder.habits == ["Stretch"])
    #expect(await !recorder.lists.isEmpty)
  }

  @Test("Erasing this device's data empties the system's search too")
  func clear() async throws {
    let store = try makeStore()
    _ = try await store.core.createTask(TaskCreateDraft(title: "Book the ferry"))
    await store.updateSystemSearch()
    await store.clearSystemSearch()
    #expect(await recorder.tasks.isEmpty)
    #expect(await recorder.lists.isEmpty)
    #expect(await recorder.habits.isEmpty)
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
}
