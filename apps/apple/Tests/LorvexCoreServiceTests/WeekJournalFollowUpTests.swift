import Foundation
import Testing

@testable import LorvexCore

@Suite("Weekly journal follow-up")
struct WeekJournalFollowUpTests {
  @Test("A selected blocker from a summary-less historical entry becomes a planned task")
  func planFromJournal() async throws {
    let core = try SwiftLorvexCoreService.inMemory()
    let sourceDay = "2024-12-31"
    let journal = try await core.importDailyReview(
      date: sourceDay, summary: "", mood: nil,
      energyLevel: nil, wins: "Fixed the build", blockers: "Waiting on design\n\n约不到评审时间。",
      learnings: "Book the room first")
    let history = try await core.getReviewHistory(from: sourceDay, to: sourceDay, limit: 7)
    let entry = try #require(history.first)
    #expect(WeekJournalScope.blockers.includes(entry))
    var ratingsOnly = entry
    ratingsOnly.blockers = "   "
    ratingsOnly.wins = nil
    ratingsOnly.learnings = nil
    ratingsOnly.mood = 4
    #expect(WeekJournalScope.allCases.filter { $0.includes(ratingsOnly) } == [.all])
    #expect(entry.wins == "Fixed the build")
    #expect(entry.learnings == "Book the room first")
    let blockers = ReviewBlocker.entries(in: entry)
    #expect(blockers.map(\.text) == ["Waiting on design", "约不到评审时间。"])
    let choice = try #require(blockers.last)
    let monday = try #require(ReviewBlocker.nextMonday(after: "2026-12-31"))
    #expect(choice.draft(title: "  ", plannedDate: monday) == nil)
    let title = "Ask #design about Friday at 3"
    let draft = try #require(choice.draft(title: title, plannedDate: monday))
    let created = try await core.createTask(draft)
    let nextWeek = try await LorvexAgendaDay.loadWeek(after: "2026-12-31", from: core)
    let planned = try #require(nextWeek.first { $0.key == "2027-01-04" }?.tasks.first)
    #expect(planned.id == created.id)
    #expect(planned.title == title)
    #expect(planned.dueDate == nil)
    #expect(planned.tags.isEmpty)
    #expect(planned.notes.contains(sourceDay))
    #expect(planned.notes.hasSuffix(choice.text))
    #expect(!planned.notes.contains("Waiting on design"))
    #expect(try await core.loadDailyReview(date: sourceDay) == journal)
  }

  @Test("Reopening the journal restores every attributed task and reflects later task changes")
  func reopenFollowUps() async throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let path = directory.appendingPathComponent("test.sqlite").path
    let writer = SwiftLorvexCoreService(databasePath: path, writeInitiatorDefault: "user")
    let days = ["2024-12-30", "2024-12-31"]
    let first = try await writer.createTask(title: "Book room", notes: "Blockers · 2024-12-30\nNo room")
    let second = try await writer.createTask(title: "Call", notes: "Hindernisse · 2024-12-31\nNo room\nAdded note")
    _ = try await writer.createTask(title: "Meeting", notes: "Agenda · 2024-12-31\nNo room")
    _ = try await writer.createTask(title: "Outside week", notes: "Blockers · 2024-12-01\nNo room")
    let reader = SwiftLorvexCoreService(databasePath: path, writeInitiatorDefault: "user")
    let loaded = try await reader.loadJournalFollowUpTasks(days: days)
    #expect(Set(loaded.map(\.id)) == [first.id, second.id])
    #expect(loaded.first { $0.id == second.id }?.excerpt == "No room")
    #expect(loaded.first { $0.id == first.id }?.sourceDay == days[0])

    let later = try #require(PlannedDayBridge.storageDate(forLogicalDay: "2027-01-05"))
    _ = try await writer.updateTask(.init(id: first.id, title: "Reserve studio", plannedDate: .set(later)))
    _ = try await writer.completeTaskReturningTask(id: first.id)
    _ = try await writer.archiveTask(id: second.id)
    let refreshed = try await reader.loadJournalFollowUpTasks(days: days)
    #expect(refreshed.count == 1)
    #expect(refreshed.first?.title == "Reserve studio")
    #expect(refreshed.first?.plannedDay == "2027-01-05")
    #expect(refreshed.first?.status == .completed)
    _ = try await writer.unarchiveTask(id: second.id)
    #expect(try await reader.loadJournalFollowUpTasks(days: [days[1]]).map(\.id) == [second.id])
    _ = try await writer.updateTask(.init(id: second.id, notes: "Detached from journal"))
    #expect(try await reader.loadJournalFollowUpTasks(days: [days[1]]).isEmpty)
  }

  @Test(
    "The daily action starts tomorrow even for an older reflection, includes just one line and respects linked tasks")
  func dailyNextStep() async throws {
    let core = try SwiftLorvexCoreService.inMemory()
    let sourceDay = "2026-12-01"
    let journal = try await core.importDailyReview(
      date: sourceDay, summary: "Private thought", mood: nil,
      energyLevel: nil, wins: nil, blockers: "Need a room\nNeed a screen\nNeed a room", learnings: nil)
    let history = try await core.getReviewHistory(from: sourceDay, to: sourceDay, limit: 1)
    let blockers = ReviewBlocker.entries(in: try #require(history.first))
    var links = JournalTaskLinks()
    let request = JournalTaskLinks.Read(days: [sourceDay], revision: 1, reload: 0, enabled: true)
    #expect(links.remaining(blockers, for: request).isEmpty)
    links.loaded = request
    #expect(links.remaining(blockers, for: request).map(\.text) == ["Need a room", "Need a screen"])
    let tomorrow = try #require(ReviewBlocker.tomorrow(after: "2026-12-31"))
    let draft = try #require(blockers[1].draft(title: "Find a projector", plannedDate: tomorrow))
    let task = try await core.createTask(draft)
    links.record(task, for: blockers[1])
    let refresh = JournalTaskLinks.Read(days: [sourceDay], revision: 2, reload: links.reload, enabled: true)
    #expect(links.remaining(blockers, for: refresh).isEmpty)
    #expect(links.linked(to: blockers).map(\.id) == [task.id])
    links.tasks = try await core.loadJournalFollowUpTasks(days: [sourceDay])
    links.loaded = refresh
    #expect(links.remaining(blockers, for: refresh).map(\.text) == ["Need a room"])
    #expect(links.linked(to: blockers).first?.plannedDay == "2027-01-01")
    #expect(task.notes.hasSuffix("\(sourceDay)\nNeed a screen"))
    #expect(!task.notes.contains("Private thought"))
    #expect(!task.notes.contains("Need a room"))
    #expect(try await core.loadDailyReview(date: sourceDay) == journal)
  }

  @Test(
    "Next Monday is strictly ahead even on Monday, across DST and year boundaries",
    arguments: [
      ("2026-11-01", "2026-11-02"), ("2026-11-02", "2026-11-09"),
      ("2026-12-31", "2027-01-04"), ("2026-03-07", "2026-03-09"),
    ])
  func nextMonday(today: String, expected: String) throws {
    let day = try #require(ReviewBlocker.nextMonday(after: today))
    #expect(LorvexDateFormatters.ymdUTC.string(from: day) == expected)
  }
}
