import XCTest

final class FirstRunTests: XCTestCase {
  @MainActor
  func testDecliningSyncReturnsToWelcomeAndTheCalendarOffersItself() {
    continueAfterFailure = false
    let app = LorvexApp()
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

  @MainActor
  func testFirstTaskSurvivesCheckingSyncOptions() {
    continueAfterFailure = false
    let app = LorvexApp()
    app.launchArguments = [
      "-setupCompleted", "NO", "-lorvexSeedSampleData",
      "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
    ]
    app.launch()
    let field = app.textFields["today.firstTask.title"].firstMatch
    XCTAssertTrue(field.waitForExistence(timeout: 25), app.debugDescription)
    func capture(_ name: String) {
      let image = XCTAttachment(screenshot: app.screenshot())
      image.name = name
      image.lifetime = .keepAlways
      add(image)
    }
    capture("Welcome")
    let title = "Book the reading room"
    field.tap()
    field.typeText(title)
    capture("Writing the first task")
    let sync = app.buttons["Sync with iCloud"].firstMatch
    for _ in 0..<3 where !sync.isHittable { app.swipeUp() }
    XCTAssertTrue(sync.isHittable, app.debugDescription)
    sync.tap()
    let notNow = app.buttons["setup.sync.notNow"]
    XCTAssertTrue(notNow.waitForExistence(timeout: 8))
    capture("iCloud choice")
    notNow.tap()
    XCTAssertTrue(field.waitForExistence(timeout: 8))
    capture("Back to the first task")
    XCTAssertEqual(field.value as? String, title)

    let skip = app.buttons["setup.firstTask.skip"]
    skip.tap()
    let alert = app.alerts.firstMatch
    XCTAssertTrue(alert.waitForExistence(timeout: 5))
    capture("Confirm before leaving")
    alert.buttons["Cancel"].tap()
    XCTAssertEqual(field.value as? String, title)
    app.buttons["today.firstTask.add"].firstMatch.tap()
    XCTAssertTrue(skip.waitForNonExistence(timeout: 8))
    let tasks = app.buttons.matching(
      NSPredicate(format: "identifier BEGINSWITH 'mobile.task.row.' AND label CONTAINS %@", title))
    XCTAssertTrue(tasks.firstMatch.waitForExistence(timeout: 8), app.debugDescription)
    XCTAssertEqual(tasks.count, 1)
  }

  @MainActor
  func testDiscardingTheWelcomeDraftLeavesTodayEmpty() {
    continueAfterFailure = false
    let app = LorvexApp()
    app.launchArguments = ["-setupCompleted", "NO", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
    app.launch()
    let field = app.textFields["today.firstTask.title"].firstMatch
    XCTAssertTrue(field.waitForExistence(timeout: 20))
    field.tap()
    field.typeText("Unfinished task")
    let skip = app.buttons["setup.firstTask.skip"]
    skip.tap()
    let discard = app.alerts.firstMatch.buttons["Discard"]
    XCTAssertTrue(discard.waitForExistence(timeout: 5))
    discard.tap()
    XCTAssertTrue(skip.waitForNonExistence(timeout: 8))
    XCTAssertTrue(field.waitForExistence(timeout: 8))
    XCTAssertFalse(app.buttons["today.firstTask.add"].firstMatch.isEnabled)
  }
}
