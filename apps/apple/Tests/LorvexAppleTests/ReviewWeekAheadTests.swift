import Foundation
import LorvexCore
import Testing

@testable import LorvexApple

/// The week review's look ahead reads the seven days after today and keeps
/// only the days with something on them.
@MainActor
@Test
func weekAheadListsTheNextSevenDaysThatHaveSomethingOnThem() async throws {
  let store = AppStore(core: try await makeSeededInMemoryCore())
  await store.refresh()
  for (title, offset) in [("Week ahead inside", 3), ("Week ahead last day", 7), ("Week ahead too far", 9)] {
    _ = try await store.core.createTask(
      TaskCreateDraft(title: title, plannedDate: try store.storageDate(daysFromLogicalToday: offset)))
  }

  let days = try #require(await store.loadWeekAheadAgenda())

  let today = store.logicalTodayDateString
  let keys = days.map(\.key)
  #expect(keys == keys.sorted())
  #expect(keys.allSatisfy { $0 > today })
  #expect(keys.allSatisfy { $0 <= LorvexDateFormatters.ymdUTCAddingDays(today, days: 7) ?? "" })
  #expect(days.allSatisfy { !$0.events.isEmpty || !$0.tasks.isEmpty })
  let titles = days.flatMap(\.tasks).map(\.title)
  #expect(titles.contains("Week ahead inside"))
  #expect(titles.contains("Week ahead last day"))
  #expect(!titles.contains("Week ahead too far"))
}

@Test("A busy week keeps all actionable tasks through its last day")
func weekAheadIncludesTasksBeyondTheCalendarPreview() async throws {
  let core = try SwiftLorvexCoreService.inMemory()
  let date = LorvexDateFormatters.ymdUTC
  let first = try #require(date.date(from: "2026-04-02"))
  let last = try #require(date.date(from: "2026-04-08"))
  let outside = try #require(date.date(from: "2026-04-09"))
  let drafts = (0..<205).map { TaskCreateDraft(title: "First day task \($0)", plannedDate: first) }
  let tasks = try await core.batchCreateTasks(drafts)
  _ = try await core.completeTask(id: try #require(tasks.first).id)
  let end = try await core.createTask(TaskCreateDraft(title: "Last day deadline", dueDate: last))
  _ = try await core.createTask(TaskCreateDraft(title: "Planned outside", dueDate: last, plannedDate: outside))

  let days = try await LorvexAgendaDay.loadWeek(after: "2026-04-01", from: core)
  #expect(days.map(\.key) == ["2026-04-02", "2026-04-08"])
  #expect(Set(days.first?.tasks.map(\.id) ?? []) == Set(tasks.dropFirst().map(\.id)))
  #expect(days.last?.tasks.map(\.id) == [end.id])
}
