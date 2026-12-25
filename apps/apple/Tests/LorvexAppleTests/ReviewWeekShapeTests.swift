import Foundation
import SwiftUI
@testable import LorvexApple
@testable import LorvexCore
import Testing

/// The week review's finished count per day: seven logical days ending on the
/// review's last day, counted in the logical time zone.
@Suite("Review week shape")
struct ReviewWeekShapeTests {
  private let newYork = TimeZone(identifier: "America/New_York") ?? .gmt

  private func entry(_ day: String, mood: Int? = nil, energy: Int? = nil) -> DailyReviewEntry {
    DailyReviewEntry(
      date: day, summary: "", mood: mood, energyLevel: energy, wins: nil, blockers: nil,
      learnings: nil, timezone: nil, updatedAt: nil, linkedTaskIDs: [], linkedListIDs: [])
  }

  @Test("Only compare ratings recorded on distinct dates in the displayed week")
  func compareCheckIns() {
    let week = LorvexWeekShape.build(endKey: "2027-01-03", completedAt: [], timeZone: newYork)
    let journal = [
      entry("2026-12-27", energy: 1), entry("2026-12-28", mood: 1), entry("2026-12-30"),
      entry("2027-01-02", mood: 0, energy: 6), entry("2027-01-03", mood: 5, energy: 1),
      entry("2027-01-04", mood: 2, energy: 3),
    ]
    let onlyMood = WeekRatings(week: week, journal: journal + [journal[4]])
    #expect(onlyMood.mood == ["2026-12-28": 1, "2027-01-03": 5])
    #expect(onlyMood.energy.isEmpty)
    #expect(onlyMood.labels(for: "2026-12-30").isEmpty)
    let both = WeekRatings(week: week, journal: journal + [entry("2026-12-31", energy: 5)])
    #expect(both.energy == ["2026-12-31": 5, "2027-01-03": 1])
    #expect(both.labels(for: "2027-01-03") == [WeekJournalCopy.mood(5), WeekJournalCopy.energy(1)])
    #expect(both.labels(for: "2026-12-31") == [WeekJournalCopy.energy(5)])
  }

  @MainActor @Test("A week with gaps and a year boundary renders on Mac")
  func weekWithGaps() throws {
    let week = LorvexWeekShape.build(
      endKey: "2027-01-03",
      completedAt: [
        "2026-12-28T14:00:00Z", "2026-12-31T14:00:00Z", "2026-12-31T17:00:00Z",
        "2027-01-01T17:00:00Z", "2027-01-02T18:00:00Z",
      ], timeZone: newYork)
    let journal = [
      entry("2026-12-28", mood: 5, energy: 4), entry("2026-12-29", mood: 3, energy: 2),
      entry("2026-12-31", mood: 2), entry("2027-01-01", mood: 4, energy: 1),
      entry("2027-01-02", energy: 4), entry("2027-01-03", mood: 4, energy: 5),
    ]
    let strip = LorvexWeekShapeStrip(
      shape: week, words: WeeklyReviewPage.shapeWords, today: "2027-01-03", journal: journal, openDay: { _ in })
    let data = try #require(
      renderSnapshot(
        strip.padding(16).frame(width: 500, height: 220).background(Color.white).environment(\.colorScheme, .light),
        size: CGSize(width: 500, height: 220)))
    #expect(data.count > 1024)
    if let file = ProcessInfo.processInfo.environment["LORVEX_WEEK_CAPTURE"] {
      try data.write(to: URL(fileURLWithPath: file))
    }
  }

  @Test("Seven days oldest first, counting each completion on its logical day")
  func countsByDay() {
    let shape = LorvexWeekShape.build(
      endKey: "2026-10-01",
      completedAt: [
        "2026-09-25T14:00:00Z",
        "2026-09-25T15:30:00.123Z",
        "2026-10-01T12:00:00Z",
      ],
      timeZone: newYork)
    #expect(
      shape.days.map(\.key) == [
        "2026-09-25", "2026-09-26", "2026-09-27", "2026-09-28", "2026-09-29", "2026-09-30", "2026-10-01",
      ])
    #expect(shape.days.map(\.finished) == [2, 0, 0, 0, 0, 0, 1])
    #expect(shape.peak == 2)
  }

  @Test("A late-evening completion counts on the local day, not the UTC day")
  func logicalTimeZone() {
    // 01:30 UTC on Oct 1 is 21:30 on Sep 30 in New York.
    let shape = LorvexWeekShape.build(
      endKey: "2026-10-01", completedAt: ["2026-10-01T01:30:00Z"], timeZone: newYork)
    #expect(shape.days.map(\.finished) == [0, 0, 0, 0, 0, 1, 0])
  }

  @Test("Completions outside the week and unreadable stamps are ignored")
  func ignoresOutside() {
    let shape = LorvexWeekShape.build(
      endKey: "2026-10-01",
      completedAt: ["2026-09-24T16:00:00Z", "2026-10-02T16:00:00Z", "not a date"],
      timeZone: newYork)
    #expect(shape.peak == 0)
    #expect(shape.days.count == 7)
  }

  @Test("The weekly journal opens the displayed dates across New Year while counts load")
  func navigationIgnoresStaleCounts() throws {
    let review = WeeklyReviewSnapshot(
      windowTitle: "2026-12-28 - 2027-01-03", completedThisWeek: 1, createdThisWeek: 0,
      overdueOpen: 0, deferredOpen: 0, someday: 0, estimateCoverageRatio: nil,
      topCompleted: [], frequentlyDeferred: [], topSomeday: [])
    let previous = LorvexWeekShape.build(
      endKey: "2026-12-27", completedAt: ["2026-12-26T12:15:00Z"], timeZone: newYork)
    let pending = try #require(review.navigationWeek(counts: nil))
    #expect(
      pending.days.map(\.key) == [
        "2026-12-28", "2026-12-29", "2026-12-30", "2026-12-31", "2027-01-01", "2027-01-02", "2027-01-03",
      ])
    #expect(pending.peak == 0)
    #expect(review.navigationWeek(counts: previous) == pending)
    let ready = LorvexWeekShape.build(
      endKey: "2027-01-03", completedAt: ["2027-01-01T01:00:00Z"], timeZone: newYork)
    let loaded = try #require(review.navigationWeek(counts: ready))
    #expect(loaded.days.map(\.key) == pending.days.map(\.key))
    #expect(loaded.days[3].finished == 1)
  }

  @Test("Loading reads the week's completed tasks from the core")
  @MainActor
  func loadsFromCore() async throws {
    let core = try SwiftLorvexCoreService.inMemory()
    let today = try await core.loadToday()
    let todayKey = try #require(today.logicalDay)
    let task = try await core.createTask(TaskCreateDraft(title: "Ship it"))
    _ = try await core.completeTask(id: task.id)
    let zone = TimeZone(identifier: today.timezone ?? "") ?? .current
    let shape = try await LorvexWeekShape.load(endingOn: todayKey, timeZone: zone, from: core)
    #expect(shape.days.last?.key == todayKey)
    #expect(shape.days.last?.finished == 1)
    #expect(shape.peak == 1)
  }
}
