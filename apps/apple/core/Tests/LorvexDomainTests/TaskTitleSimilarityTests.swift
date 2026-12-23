import XCTest

@testable import LorvexDomain

final class TaskTitleSimilarityTests: XCTestCase {
  private func similar(_ lhs: String, _ rhs: String) -> Bool {
    let words = (TaskTitleSimilarity.words(lhs), TaskTitleSimilarity.words(rhs))
    let forward = TaskTitleSimilarity.matches(words.0, words.1)
    XCTAssertEqual(forward, TaskTitleSimilarity.matches(words.1, words.0), "\(lhs) | \(rhs)")
    return forward
  }

  func testTheSameThingInOtherWordsMatches() {
    XCTAssertTrue(similar("Renew passport", "passport renewal???"))
    XCTAssertTrue(similar("Pay rent", "pay the rent"))
    XCTAssertTrue(similar("Call the landlord", "Call landlord"))
    XCTAssertTrue(similar("Email José", "email jose!"))
    XCTAssertTrue(similar("Groceries", "groceries"))
    XCTAssertTrue(similar("续签护照", "续签护照？"))
  }

  func testOtherTasksDoNotMatch() {
    XCTAssertFalse(similar("Call Sam", "Call Dana"))
    XCTAssertFalse(similar("Record episode 13", "Record episode 14"))
    XCTAssertFalse(similar("Record episode 1", "Record episode 1000"))
    XCTAssertFalse(similar("Email", "Email Sam about the offer"))
    XCTAssertFalse(similar("Buy milk", "Buy milk, eggs, bread and flour"))
    XCTAssertFalse(similar("Read art history", "Read article"))
    XCTAssertFalse(similar("!!!", "???"), "a title without words is like nothing")
  }

  /// Each word needs a counterpart of its own.
  func testARepeatedStemIsNotCountedTwice() {
    XCTAssertFalse(similar("Renew renewal", "Renew passport"))
  }
}
