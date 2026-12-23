import Foundation

/// Writes the tasks people can find in the system's search: Spotlight on the Mac, Search on iPhone and iPad.
public protocol TaskSearchIndexing: Sendable {
  func replaceIndexedTasks(_ tasks: [TaskSearchIndexEntry]) async throws
}

/// Writes everything else people can find there.
public protocol ContentSearchIndexing: Sendable {
  func replaceIndexedLists(_ lists: [LorvexList]) async throws
  func replaceIndexedHabits(_ habits: [LorvexHabit]) async throws
  func replaceIndexedDailyReview(_ review: DailyReviewEntry?) async throws
  func replaceIndexedCalendarEvents(_ events: [CalendarSearchIndexEntry]) async throws
}

public struct NoopTaskSearchIndexer: TaskSearchIndexing {
  public init() {}
  public func replaceIndexedTasks(_ tasks: [TaskSearchIndexEntry]) async throws {}
}

public struct NoopContentSearchIndexer: ContentSearchIndexing {
  public init() {}
  public func replaceIndexedLists(_ lists: [LorvexList]) async throws {}
  public func replaceIndexedHabits(_ habits: [LorvexHabit]) async throws {}
  public func replaceIndexedDailyReview(_ review: DailyReviewEntry?) async throws {}
  public func replaceIndexedCalendarEvents(_ events: [CalendarSearchIndexEntry]) async throws {}
}
