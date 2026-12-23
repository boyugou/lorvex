import XCTest

final class FirstRunTests: XCTestCase {
  @MainActor
  func testDecliningSyncReturnsToWelcomeAndTheCalendarOffersItself() {
    continueAfterFailure = false
    let app = XCUIApplication()
    app.launchArguments = [
      "-setupCompleted", "NO", "-lorvexSeedSampleData", "-lorvexCalendarOffer",
      "-lorvexOpenURL", "lorvex://tab/calendar/week", "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
    ]
    app.launch()
    let skip = app.buttons["setup.firstTask.skip"]
    XCTAssertTrue(skip.waitForExistence(timeout: 15), app.debugDescription)
    app.buttons["Sync with iCloud"].tap()

    let notNow = app.buttons["setup.sync.notNow"]
    XCTAssertTrue(notNow.waitForExistence(timeout: 5), app.debugDescription)
    XCTAssertTrue(app.buttons["setup.sync.turnOn"].isHittable)
    XCTAssertGreaterThanOrEqual(notNow.frame.height, 44)
    notNow.tap()
    XCTAssertTrue(skip.waitForExistence(timeout: 5), app.debugDescription)
    skip.tap()

    let decline = app.buttons["calendar.offer.notNow"]
    XCTAssertTrue(decline.waitForExistence(timeout: 10), app.debugDescription)
    XCTAssertTrue(app.buttons["calendar.offer.turnOn"].isHittable)
    decline.tap()
    XCTAssertTrue(decline.waitForNonExistence(timeout: 5))
  }
}
