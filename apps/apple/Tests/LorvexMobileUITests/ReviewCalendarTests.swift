import XCTest

final class ReviewCalendarTests: XCTestCase {
  @MainActor func testJournalOpensEventsFromTheSelectedDay() throws {
    continueAfterFailure = false
    let app = XCUIApplication()
    app.launchArguments = [
      "-setupCompleted", "YES", "-lorvexSeedSampleData",
      "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
    ]
    app.launch()
    let review = app.buttons["Review"].firstMatch
    XCTAssertTrue(review.waitForExistence(timeout: 15))
    review.tap()

    let note = app.textFields["review.daily.summary"]
    XCTAssertTrue(note.waitForExistence(timeout: 10))
    let marker = "Journal check " + UUID().uuidString.prefix(6)
    note.tap()
    note.typeText(marker + ". ")
    app.buttons["review.daily.keyboardDone"].tap()
    let calendar = app.descendants(matching: .any).matching(identifier: "review.day.calendar").firstMatch
    let todayEvent = event("Team standup", in: app)
    XCTAssertTrue(calendar.waitForExistence(timeout: 10), app.debugDescription)
    XCTAssertFalse(todayEvent.exists)
    XCTAssertGreaterThanOrEqual(calendar.frame.height, 44)
    XCTAssertTrue(calendar.label.contains("Calendar"))
    calendar.tap()
    XCTAssertTrue(todayEvent.waitForExistence(timeout: 5), app.debugDescription)
    XCTAssertGreaterThanOrEqual(todayEvent.frame.height, 44)
    // XCTest can tap a row below the fold by scrolling it automatically. Bring
    // the agenda on screen first so the attachment shows what the user reads.
    for _ in 0..<6 where todayEvent.frame.midY > app.frame.midY || !todayEvent.isHittable {
      let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.45, dy: 0.74))
      let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.45, dy: 0.53))
      start.press(forDuration: 0.1, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.2)
    }
    XCTAssertTrue(todayEvent.isHittable)
    let image = XCTAttachment(screenshot: app.screenshot())
    image.name = "Journal with calendar expanded"
    image.lifetime = .keepAlways
    add(image)
    todayEvent.tap()
    let title = app.textFields["mobileEditCalendarEvent.title"]
    XCTAssertTrue(title.waitForExistence(timeout: 8))
    XCTAssertEqual(title.value as? String, "Team standup")
    app.buttons["mobileEditCalendarEvent.cancel"].tap()
    XCTAssertTrue((note.value as? String)?.contains(marker) == true)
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
    let historical = app.buttons.matching(
      NSPredicate(
        format: "identifier == %@ AND label CONTAINS %@",
        "review.day.date", "January 2")
    ).firstMatch
    XCTAssertTrue(historical.waitForExistence(timeout: 8))
    XCTAssertFalse(calendar.exists)
    app.buttons["review.day.returnToday"].tap()
    let restored = NSPredicate(format: "exists == true AND value CONTAINS %@", marker)
    XCTAssertEqual(
      XCTWaiter.wait(
        for: [XCTNSPredicateExpectation(predicate: restored, object: note)],
        timeout: 8), .completed)
  }

  @MainActor private func event(_ title: String, in app: XCUIApplication) -> XCUIElement {
    app.buttons.matching(NSPredicate(format: "label CONTAINS %@", title)).firstMatch
  }
}
