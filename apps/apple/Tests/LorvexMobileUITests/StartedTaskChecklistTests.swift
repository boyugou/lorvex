import XCTest

final class StartedTaskChecklistTests: XCTestCase {
  @MainActor
  func testAddCompleteAndReopenTheFirstStepOfAStartedTask() {
    continueAfterFailure = false
    let app = XCUIApplication()
    app.launchArguments = ["-setupCompleted", "YES", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
    app.launch()
    XCTAssertTrue(app.navigationBars["Today"].waitForExistence(timeout: 15))
    app.buttons["Capture"].firstMatch.tap()
    let field = app.descendants(matching: .any).matching(identifier: "mobileCapture.title").firstMatch
    XCTAssertTrue(field.waitForExistence(timeout: 8))
    field.tap()
    field.typeText("Check the transcript " + UUID().uuidString.prefix(6))
    app.buttons["mobileCapture.confirm"].tap()
    let receipt = app.buttons["capture.receipt.button"]
    XCTAssertTrue(receipt.waitForExistence(timeout: 10))
    receipt.tap()

    let start = app.buttons["task.detail.start"]
    XCTAssertTrue(start.waitForExistence(timeout: 8))
    start.tap()
    let add = app.buttons["task.detail.add"]
    XCTAssertTrue(add.waitForExistence(timeout: 5))
    add.tap()
    app.buttons["Checklist"].tap()
    let composer = app.textFields["task.detail.checklist.composer"]
    XCTAssertTrue(composer.waitForExistence(timeout: 5))
    composer.tap()
    let instruction = "Verify the quoted sentence"
    composer.typeText(instruction + "\n")

    let step = app.buttons.matching(NSPredicate(format: "label == %@", instruction)).firstMatch
    XCTAssertTrue(step.waitForExistence(timeout: 8))
    XCTAssertEqual(step.value as? String, "Not Completed")
    step.tap()
    XCTAssertTrue(step.waitForNonExistence(timeout: 8))
    let completed = app.buttons.containing(.staticText, identifier: "task.detail.checklist.completed").firstMatch
    XCTAssertTrue(completed.isHittable)
    completed.tap()
    XCTAssertTrue(step.waitForExistence(timeout: 5))
    XCTAssertEqual(step.value as? String, "Completed")
    step.tap()
    let pendingAgain = NSPredicate(format: "value == %@", "Not Completed")
    expectation(for: pendingAgain, evaluatedWith: step)
    waitForExpectations(timeout: 8)
    XCTAssertFalse(completed.exists)
  }

  @MainActor
  func testActionsAndReminderChoicesAreReachableWithoutSearchingBelowTheTabBar() {
    continueAfterFailure = false
    let app = openSample("lorvex://firsttask")
    let firstProperty = app.buttons["task.detail.row.doOn"]
    XCTAssertTrue(firstProperty.waitForExistence(timeout: 10))
    for id in ["start", "defer", "moveToSomeday"] {
      let action = app.buttons["task.detail." + id]
      XCTAssertTrue(action.isHittable)
      XCTAssertGreaterThanOrEqual(action.frame.height, 44)
      XCTAssertLessThanOrEqual(action.frame.maxY, firstProperty.frame.minY)
    }
    app.buttons["task.detail.add"].tap()
    app.buttons["Reminder"].firstMatch.tap()
    let preset = app.buttons["task.detail.reminders.preset.inOneHour"]
    let confirm = app.buttons["task.detail.reminders.confirm"]
    XCTAssertTrue(preset.waitForExistence(timeout: 8))
    XCTAssertTrue(preset.isHittable)
    XCTAssertTrue(confirm.isHittable)
    let snapshot = XCTAttachment(screenshot: app.screenshot())
    snapshot.name = "Reminder choices"
    snapshot.lifetime = .keepAlways
    add(snapshot)
    app.buttons["task.detail.reminders.cancel"].tap()
    XCTAssertTrue(preset.waitForNonExistence(timeout: 5))
  }

  @MainActor
  func testBlockedTaskShowsItsPrerequisiteBeforePlanningFields() {
    continueAfterFailure = false
    let app = openSample("lorvex://findtask/Book%20the%20offsite%20venue")
    let start = app.buttons["task.detail.start"]
    let reason = app.staticTexts["task.detail.start.heldUpReason"]
    XCTAssertTrue(reason.waitForExistence(timeout: 10))
    XCTAssertFalse(start.isEnabled)
    let prerequisite = app.buttons.matching(NSPredicate(
      format: "identifier BEGINSWITH 'mobile.task.complete.' AND label CONTAINS 'spring offsite'")).firstMatch
    XCTAssertTrue(prerequisite.waitForExistence(timeout: 8))
    XCTAssertTrue(prerequisite.isHittable)
    XCTAssertGreaterThanOrEqual(prerequisite.frame.minY, reason.frame.maxY)
    XCTAssertLessThanOrEqual(prerequisite.frame.maxY, app.buttons["task.detail.row.doOn"].frame.minY)
  }

  @MainActor
  private func openSample(_ url: String) -> XCUIApplication {
    let app = XCUIApplication()
    app.launchArguments = [
      "-setupCompleted", "YES", "-lorvexSeedSampleData", "-lorvexOpenURL", url,
      "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
    ]
    app.launch()
    return app
  }
}
