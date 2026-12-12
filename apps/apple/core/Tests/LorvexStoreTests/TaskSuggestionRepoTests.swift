import GRDB
import XCTest

@testable import LorvexStore

final class TaskSuggestionRepoTests: XCTestCase {
  func testRolloverAndSuppression() throws {
    let store = try TestSupport.freshStore()
    try store.writer.write { db in
      func offer(_ day: String, _ cutoff: String, _ reference: String, _ title: String) throws -> TaskSuggestionRepo.Card? {
        try TaskSuggestionRepo.offer(
          db, day: day, dayStartUTC: day + "T00:00:00.000Z", cutoff: cutoff, title: title, reason: "Check the forecast", reference: reference)
      }
      let item = try XCTUnwrap(offer("2026-12-31", "2026-12-02", "packing", "Pack boots"))
      XCTAssertEqual(try TaskSuggestionRepo.pending(db, cutoff: "2026-12-03"), [item])
      XCTAssertEqual(try TaskSuggestionRepo.resolve(db, id: item.id, day: "2027-01-01", cutoff: "2026-12-03", accept: true), item)
      try TaskSuggestionRepo.prune(db, cutoff: "2026-12-03")
      XCTAssertTrue(try TaskSuggestionRepo.pending(db, cutoff: "2026-12-31").isEmpty)
      XCTAssertNil(try offer("2027-01-01", "2026-12-03", "packing", "Pack shoes"))
      XCTAssertNil(try offer("2027-01-01", "2026-12-03", "other", "Pack boots"))
      XCTAssertNotNil(try offer("2027-01-31", "2027-01-02", "packing", "Pack boots"))
    }
  }

  func testQueueBoundsAndDistinctOccurrences() throws {
    let store = try TestSupport.freshStore()
    try store.writer.write { db in
      func offer(_ index: Int, day: String = "2027-01-02") throws -> TaskSuggestionRepo.Card? {
        try TaskSuggestionRepo.offer(
          db, day: day, dayStartUTC: day + "T00:00:00.000Z", cutoff: "2026-12-15",
          title: "Book a room", reason: "Session scheduled", reference: "event-\(index)",
          listID: "inbox", occurrence: "2027-02-\(10 + index)")
      }
      let first = try XCTUnwrap(offer(0))
      for i in 1..<12 { XCTAssertNotNil(try offer(i)) }
      XCTAssertNil(try offer(12, day: "2027-01-03"))
      XCTAssertEqual(try TaskSuggestionRepo.pending(db, cutoff: "2026-12-15").first, first)
      XCTAssertTrue(try TaskSuggestionRepo.pending(db, cutoff: "2027-01-03").isEmpty)
      _ = try TaskSuggestionRepo.resolve(
        db, id: first.id, day: "2027-01-03", cutoff: "2026-12-15", accept: false)
      XCTAssertNotNil(try offer(12, day: "2027-01-03"))
    }
  }

  func testFailureAfterConsumptionRollsBackTheCard() throws {
    let store = try TestSupport.freshStore()
    let day = "2026-12-12"
    let card = try store.writer.write { db in
      try XCTUnwrap(TaskSuggestionRepo.offer(
        db, day: day, dayStartUTC: day + "T00:00:00.000Z", cutoff: "2026-11-13", title: "Call the shop", reason: "Early closing", reference: "call"))
    }
    struct Failure: Error {}
    XCTAssertThrowsError(try store.writer.write { db -> Void in
      XCTAssertEqual(try TaskSuggestionRepo.resolve(db, id: card.id, day: day, cutoff: day, accept: true), card)
      throw Failure()
    })
    try store.writer.read { db in
      XCTAssertEqual(try TaskSuggestionRepo.pending(db, cutoff: day), [card])
    }
  }
}
