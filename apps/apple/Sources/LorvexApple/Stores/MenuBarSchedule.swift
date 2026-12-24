import Foundation
import LorvexCore

/// One read for both segments. Calendar's window can be months away or just a
/// single day, and its capped task grid can include already completed tasks.
struct MenuBarSchedule {
  struct Key: Equatable {
    let day: String
    let timeZone: String
    let grouping: CalendarDuplicateGrouping
    let tasks: UInt64
    let calendar: Int
    let retry: Int

    @MainActor
    init(_ store: AppStore, retry: Int = 0) {
      day = store.logicalTodayDateString
      timeZone = store.logicalTimezoneName
      grouping = store.calendarDuplicateGrouping
      tasks = store.taskDataGeneration
      calendar = store.calendarTimelineLoadToken
      self.retry = retry
    }
  }

  let key: Key
  let today: [CalendarTimelineEvent]
  let week: [LorvexAgendaDay]
  let needsRetry: Bool

  func covers(_ request: Key) -> Bool {
    key.day == request.day && key.timeZone == request.timeZone && key.retry == request.retry
  }

  @MainActor
  static func read(_ key: Key, store: AppStore, previous: Self? = nil) async -> Self {
    let day = key.day
    guard let first = LorvexDateFormatters.ymdUTCAddingDays(day, days: 1),
      let last = LorvexDateFormatters.ymdUTCAddingDays(day, days: 7)
    else { return Self(key: key, today: [], week: [], needsRetry: true) }

    // Re-read local changes without importing eight days from EventKit for
    // every checkbox. Reopen, retry and a new product day all refresh the mirror.
    let imported: Bool
    if let previous, previous.covers(key), !previous.needsRetry {
      imported = true
    } else {
      imported = await store.ingestCalendarWindow(CalendarTimelineWindow(from: day, to: last))
    }
    do {
      try Task.checkCancellation()
      async let timeline = store.core.loadCalendarTimeline(from: day, to: last)
      async let tasks = store.core.loadAgendaTasks(from: first, to: last)
      let snapshot = try await timeline
      let events = CalendarTimelinePresentation(snapshot, grouping: key.grouping).displayed
      let days = LorvexAgendaDay.build(
        todayKey: day, events: events.events.filter { $0.occurrenceState != .cancelled }, tasks: try await tasks)
      return Self(
        key: key, today: events.eventsOccurring(on: day), week: days,
        needsRetry: !imported || snapshot.truncated)
    } catch {
      return Self(key: key, today: [], week: [], needsRetry: true)
    }
  }
}
