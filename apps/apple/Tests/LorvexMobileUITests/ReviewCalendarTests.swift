import XCTest

final class ReviewCalendarTests: XCTestCase {
  @MainActor func testJournalOpensEventsFromTheSelectedDay() throws {
    continueAfterFailure = false
    let app = XCUIApplication()
    app.launchArguments = ["-setupCompleted", "YES", "-lorvexSeedSampleData",
      "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
    app.launch()
    let review = app.buttons["Review"].firstMatch
    XCTAssertTrue(review.waitForExistence(timeout: 15))
    review.tap()

    let note = app.textFields["review.daily.summary"]
    XCTAssertTrue(note.waitForExistence(timeout: 10))
    let originalNote = note.value as? String
    let calendar = app.descendants(matching: .any).matching(identifier: "review.day.calendar").firstMatch
    let todayEvent = event("Team standup", in: app)
    XCTAssertTrue(calendar.waitForExistence(timeout: 10), app.debugDescription)
    XCTAssertFalse(todayEvent.exists)
    calendar.tap()
    XCTAssertTrue(todayEvent.waitForExistence(timeout: 5), app.debugDescription)
    XCTAssertGreaterThanOrEqual(todayEvent.frame.height, 44)
    let image = XCTAttachment(screenshot: app.screenshot())
    image.name = "Journal with calendar expanded"
    image.lifetime = .keepAlways
    add(image)
    todayEvent.tap()
    let title = app.textFields["mobileEditCalendarEvent.title"]
    XCTAssertTrue(title.waitForExistence(timeout: 8))
    XCTAssertEqual(title.value as? String, "Team standup")
    app.buttons["mobileEditCalendarEvent.cancel"].tap()
    XCTAssertEqual(note.value as? String, originalNote)
    let header = app.buttons["review.day.date"]
    header.tap()
    app.buttons["Yesterday"].tap()
    XCTAssertTrue(app.buttons["review.day.returnToday"].waitForExistence(timeout: 8))
    XCTAssertTrue(calendar.waitForExistence(timeout: 8))
    let previousEvent = event("Sprint planning", in: app)
    XCTAssertFalse(previousEvent.exists)
    calendar.tap()
    XCTAssertTrue(previousEvent.waitForExistence(timeout: 8), app.debugDescription)
    XCTAssertFalse(todayEvent.exists)
    XCUIDevice.shared.system.open(try XCTUnwrap(URL(string: "lorvex://review/2001-01-02")))
    let historical = app.buttons.matching(NSPredicate(format: "identifier == %@ AND label CONTAINS %@",
      "review.day.date", "January 2")).firstMatch
    XCTAssertTrue(historical.waitForExistence(timeout: 8))
    XCTAssertFalse(calendar.exists)
  }

  @MainActor private func event(_ title: String, in app: XCUIApplication) -> XCUIElement {
    app.buttons.matching(NSPredicate(format: "label CONTAINS %@", title)).firstMatch
  }
}
