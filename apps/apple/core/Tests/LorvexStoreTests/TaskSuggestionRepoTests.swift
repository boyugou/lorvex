import GRDB
import XCTest

@testable import LorvexStore

final class TaskSuggestionRepoTests: XCTestCase {
  #if DEBUG
    func testMaintenanceKeepsSharedReceiptsThroughRolloverAndStripsThePayloadAtExpiry() throws {
      let store = try TestSupport.freshStore()
      try store.writer.write { db in
        let binding = try TaskSuggestionRepo.startSharing(db, scope: "test")
        let start = Date()
        let expiry = start.addingTimeInterval(3600)
        let card = try XCTUnwrap(
          TaskSuggestionRepo.offer(
            db, day: "2026-12-01", dayStartUTC: "2026-12-01T00:00:00Z", cutoff: "2026-11-02",
            title: "Send the proof", reason: "Ready for print", reference: "proof",
            payload: Data("private draft".utf8), revisionToken: "receipt"
          ).card)
        try TaskSuggestionRepo.routeNewOffer(db, card: card, sharing: binding, created: start, expires: expiry)
        func current() throws -> TaskSuggestionRepo.Publication {
          try XCTUnwrap(TaskSuggestionRepo.publications(db, scope: binding.scope).first)
        }
        // Advancing the calendar cutoff alone must not discard the publication.
        try TaskSuggestionRepo.prune(db, cutoff: "2026-12-02", now: start)
        XCTAssertEqual(try current().card, card)
        try TaskSuggestionRepo.prune(db, cutoff: "2026-12-02", now: expiry)
        let marker = try current()
        XCTAssertNil(marker.card)
        XCTAssertEqual(marker.id, card.reviewID)
        XCTAssertEqual(marker.revision, card.id)
        XCTAssertNil(try TaskSuggestionRepo.withdraw(db, cutoff: "2026-12-02", reference: "proof", token: "receipt"))
        let other = try XCTUnwrap(
          TaskSuggestionRepo.offer(
            db, day: "2026-12-31", dayStartUTC: "2026-12-31T00:00:00Z", cutoff: "2026-12-02",
            title: "Return samples", reason: "All done", reference: "return"
          ).card)
        _ = try TaskSuggestionRepo.resolve(db, id: other.id, day: "2026-12-31", cutoff: "2026-12-02", accept: false)
        XCTAssertEqual(try current(), marker)
        try TaskSuggestionRepo.acknowledge(db, publication: marker, terminalDay: "2026-12-31")
        XCTAssertTrue(try TaskSuggestionRepo.publications(db, scope: binding.scope).isEmpty)
      }
    }
  #endif

  func testRolloverAndSuppression() throws {
    let store = try TestSupport.freshStore()
    try store.writer.write { db in
      func offer(_ day: String, _ cutoff: String, _ reference: String, _ title: String) throws -> TaskSuggestionRepo
        .Card?
      {
        try TaskSuggestionRepo.offer(
          db, day: day, dayStartUTC: day + "T00:00:00.000Z", cutoff: cutoff, title: title, reason: "Check the forecast",
          reference: reference
        ).card
      }
      let item = try XCTUnwrap(offer("2026-12-31", "2026-12-02", "packing", "Pack boots"))
      XCTAssertEqual(try TaskSuggestionRepo.pending(db, cutoff: "2026-12-03"), [item])
      XCTAssertEqual(
        try TaskSuggestionRepo.resolve(db, id: item.id, day: "2027-01-01", cutoff: "2026-12-03", accept: true), item)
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
          listID: "inbox", occurrence: "2027-02-\(10 + index)"
        ).card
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

  func testRevisionKeepsSlotAndOriginalExpiryAndDoesNotStoreTheReceipt() throws {
    let store = try TestSupport.freshStore()
    try store.writer.write { db in
      func offer(_ title: String, _ ref: String, _ token: String, replacing: String? = nil) throws
        -> TaskSuggestionRepo.Offer
      {
        try TaskSuggestionRepo.offer(
          db, day: replacing == nil ? "2026-12-10" : "2027-01-08",
          dayStartUTC: "2026-12-10T08:00:00Z", cutoff: "2026-12-10",
          title: title, reason: "Venue change", reference: ref, revisionToken: token, replacing: replacing)
      }
      let first = try XCTUnwrap(offer("Book a room", "booking", "original-key").card)
      for index in 1...11 {
        XCTAssertNotNil(try offer("Step \(index)", "step-\(index)", "token-\(index)").card)
      }
      XCTAssertEqual(try offer("A", "step-1", "next", replacing: "original-key"), .skipped)
      let revised = try XCTUnwrap(offer("Book a hall", "booking", "revision-key", replacing: "original-key").card)
      XCTAssertNotEqual(first.id, revised.id)
      XCTAssertEqual(first.reviewID, first.id)
      XCTAssertEqual(revised.reviewID, first.reviewID)
      XCTAssertNil(
        try TaskSuggestionRepo.resolve(
          db, id: revised.reviewID, day: "2027-01-08", cutoff: "2026-12-10", accept: true))
      XCTAssertEqual(revised.revisedOn, "2027-01-08")
      XCTAssertEqual(revised.offeredOn, first.offeredOn)
      let cards = try TaskSuggestionRepo.pending(db, cutoff: "2026-12-10")
      XCTAssertEqual(cards.first, revised)
      XCTAssertEqual(cards.count, 12)
      XCTAssertNil(
        try TaskSuggestionRepo.withdraw(db, cutoff: "2026-12-10", reference: "booking", token: "original-key"))
      XCTAssertTrue(try TaskSuggestionRepo.pending(db, cutoff: "2026-12-11").isEmpty)
      let raw = try String.fetchAll(db, sql: "SELECT value FROM device_state").joined()
      XCTAssertFalse(raw.contains("original-key") || raw.contains("revision-key"))
      XCTAssertFalse(raw.contains("Book a room"))
      XCTAssertEqual(try offer("Step 1", "booking", "conflict", replacing: "revision-key"), .retired(revised.id))
      XCTAssertEqual(try TaskSuggestionRepo.pending(db, cutoff: "2026-12-10").count, 11)
      XCTAssertEqual(try offer("Try again", "booking", "new"), .skipped)
    }
  }

  func testDeadlineBelongsToOneTaskAndCannotBecomeACreationOrSurviveAnInterveningPlan() throws {
    let store = try TestSupport.freshStore()
    try store.writer.write { db in
      let id = "01960000-0000-7000-8000-000000000001"
      let day = "2027-01-01"
      try db.execute(
        sql: """
          INSERT INTO tasks (id, title, version, created_at, updated_at, due_date)
          VALUES (?, 'Slides', '1800000000002_0000_4444444444444444',
                  '2026-06-22T00:00:00.000Z', '2026-06-22T00:00:00.000Z', '2027-01-07')
          """, arguments: [id])
      let row = try XCTUnwrap(TaskRepo.Read.getTasksByIds(db, ids: [id])[id])
      let removal = try XCTUnwrap(TaskSuggestionRepo.Deadline(task: row, after: nil))
      func offer(_ ref: String, replacing: String? = nil, edit: TaskSuggestionRepo.Deadline? = nil)
        throws -> TaskSuggestionRepo.Offer
      {
        try TaskSuggestionRepo.offer(
          db, day: day, dayStartUTC: day + "T00:00:00Z", cutoff: day,
          title: row.core.title, reason: "No fixed date", reference: ref, listID: row.core.listId,
          revisionToken: replacing == nil ? "first" : "next", replacing: replacing, deadline: edit)
      }
      let card = try XCTUnwrap(offer("change", edit: removal).card)
      XCTAssertEqual(card.deadline, removal)
      XCTAssertEqual(try offer("change", replacing: "first"), .skipped)
      XCTAssertEqual(try offer("copy", edit: removal), .skipped)
      XCTAssertEqual(try TaskSuggestionRepo.pending(db, cutoff: day), [card])
      let next = "1800000000003_0000_4444444444444444"
      try db.execute(
        sql: "UPDATE tasks SET schedule_version = ?, version = ? WHERE id = ?", arguments: [next, next, id])
      XCTAssertEqual(try TaskSuggestionRepo.pending(db, cutoff: day), [])
      XCTAssertNil(try TaskSuggestionRepo.resolve(db, id: card.id, day: day, cutoff: day, accept: true))
    }
  }

  func testFailureAfterConsumptionRollsBackTheCard() throws {
    let store = try TestSupport.freshStore()
    let day = "2026-12-12"
    let card = try store.writer.write { db in
      try XCTUnwrap(
        TaskSuggestionRepo.offer(
          db, day: day, dayStartUTC: day + "T00:00:00.000Z", cutoff: "2026-11-13", title: "Call the shop",
          reason: "Early closing", reference: "call"
        ).card)
    }
    struct Failure: Error {}
    XCTAssertThrowsError(
      try store.writer.write { db -> Void in
        XCTAssertEqual(try TaskSuggestionRepo.resolve(db, id: card.id, day: day, cutoff: day, accept: true), card)
        throw Failure()
      })
    try store.writer.read { db in
      XCTAssertEqual(try TaskSuggestionRepo.pending(db, cutoff: day), [card])
    }
  }
}
