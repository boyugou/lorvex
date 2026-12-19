import Foundation
import GRDB
import Synchronization
import Testing

@testable import LorvexCore

@Test func journalPhraseReachesOlderDaysAndPaginatesDistinctMatches() async throws {
  let core = try makeInMemoryCore()
  let first = "2025-01-01"
  func day(_ offset: Int) throws -> String {
    try #require(LorvexDateFormatters.ymdUTCAddingDays(first, days: offset))
  }
  for index in 0..<85 {
    _ = try await core.importDailyReview(
      date: day(index), summary: index == 0 ? "Café filter" : "Other notes",
      mood: nil, energyLevel: nil, wins: index == 1 ? "The café filter held." : nil,
      blockers: index == 2 ? "Order CAFÉ\n filter and 50%_paper." : nil,
      learnings: index == 3 ? "Use the café filter once." : nil,
      timezone: nil, updatedAt: nil, linkedTaskIDs: nil, linkedListIDs: nil)
  }
  let through = try day(84)
  let page = try await core.searchReviewJournal(" cafe  filter ", through: through, limit: 2)
  #expect(page.matches.map(\.date) == (try [day(3), day(2)]))
  #expect(page.matches.map(\.field) == [.learnings, .blockers])
  #expect(String(page.matches[1].excerpt.characters).contains("CAFÉ filter"))
  let older = try await core.searchReviewJournal("cafe filter", through: #require(page.nextThrough), limit: 2)
  #expect(older.matches.map(\.date) == (try [day(1), day(0)]))
  #expect(older.nextThrough == nil)
  let literal = try await core.searchReviewJournal("%_", through: through)
  #expect(literal.matches.map(\.date) == (try [day(2)]))
  #expect(try await core.searchReviewJournal("   ", through: through).matches.isEmpty)
}

@Test func journalExcerptLocatesAPlainKeyboardSpellingInsideTheOriginalPassage() async throws {
  let core = try makeInMemoryCore()
  let day = "2025-04-25"
  let lead = String(repeating: "先把今天的讨论记下来。", count: 20)
  _ = try await core.importDailyReview(
    date: day, summary: "Trip planning", mood: nil, energyLevel: nil,
    wins: nil, blockers: nil, learnings: lead + "路线：Łódź\n  车站。")
  let matches = try await core.searchReviewJournal("lodz  车站", through: day).matches
  let match = try #require(matches.first)
  #expect(match.field == .learnings)
  #expect(String(match.excerpt.characters).contains("路线：Łódź 车站。"))
  let emphasized = match.excerpt.runs.filter { $0.inlinePresentationIntent == .stronglyEmphasized }
  #expect(emphasized.map { String(match.excerpt[$0.range].characters) } == ["Łódź 车站"])
}

@Test func journalSearchSkipsRatingsOnlyDaysAndHistoryJoins() async throws {
  let core = try makeInMemoryCore()
  let first = "2025-03-01"
  for index in 0..<70 {
    let day = try #require(LorvexDateFormatters.ymdUTCAddingDays(first, days: index))
    _ = try await core.importDailyReview(
      date: day, summary: "", mood: 4, energyLevel: nil,
      wins: nil, blockers: index == 0 ? "等车票" : nil, learnings: nil)
  }
  let selects = Mutex<[String]>([])
  try core.read { db in
    db.trace { event in
      if case let .statement(statement) = event, statement.sql.uppercased().hasPrefix("SELECT") {
        selects.withLock { $0.append(statement.sql) }
      }
    }
  }
  defer { try? core.read { $0.trace(nil) } }
  // The review screens call the default page size through this protocol.
  let service: any LorvexReviewServicing = core
  let page = try await service.searchReviewJournal("车票", through: "2025-06-01")
  #expect(page.matches.map(\.date) == [first])
  #expect(page.nextThrough == nil)
  let statements = selects.withLock { $0 }
  #expect(statements.count == 1, "One batch of written entries fits in one read: \(statements)")
  #expect(statements.allSatisfy { !$0.contains("daily_review_task_links") && !$0.contains("daily_review_list_links") })
}
