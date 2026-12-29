import XCTest

final class ReviewTomorrowPlanTests: XCTestCase {
  @MainActor func testPreviewCancelMoveSubsetAndUndo() throws {
    continueAfterFailure = false
    let app = openPlanner()
    let rows = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'review.plan.task.'"))
    let forecast = app.staticTexts["review.plan.forecast"]
    XCTAssertTrue(forecast.waitForExistence(timeout: 8))
    let original = rows.allElementsBoundByIndex.map(\.identifier)
    XCTAssertGreaterThanOrEqual(original.count, 2)
    let held = try XCTUnwrap(rows.allElementsBoundByIndex.first { $0.label.contains("Review the Q3") })
    let heldID = held.identifier
    let initial = forecast.label
    XCTAssertTrue(held.label.localizedCaseInsensitiveContains("due today"), held.label)
    XCTAssertFalse(held.isSelected)
    held.tap()
    XCTAssertTrue(held.isSelected)
    XCTAssertNotEqual(forecast.label, initial)
    let shot = XCTAttachment(screenshot: app.screenshot())
    shot.name = "Choosing tomorrow"
    shot.lifetime = .keepAlways
    add(shot)
    let agenda = app.descendants(matching: .any).matching(identifier: "review.plan.agenda").firstMatch
    agenda.tap()
    XCTAssertTrue(app.staticTexts["Buy groceries for the week"].firstMatch.waitForExistence(timeout: 5))
    app.buttons["review.plan.cancel"].tap()
    tapPlanTomorrow(in: app)
    XCTAssertEqual(forecast.label, initial)
    for row in rows.allElementsBoundByIndex where row.isSelected { row.tap() }
    let move = app.buttons["review.plan.move"]
    XCTAssertFalse(move.isEnabled)
    app.buttons[heldID].tap()
    move.tap()
    let undo = app.buttons["mobile.undo.button"]
    XCTAssertTrue(undo.waitForExistence(timeout: 5))
    undo.tap()
    tapPlanTomorrow(in: app)
    XCTAssertTrue(forecast.waitForExistence(timeout: 8))
    XCTAssertEqual(Set(rows.allElementsBoundByIndex.map(\.identifier)), Set(original))
    XCTAssertEqual(forecast.label, initial)
  }

  @MainActor func testLargeTextKeepsSelectionAndConfirmationReachable() throws {
    continueAfterFailure = false
    let app = openPlanner(arguments: [
      "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL",
    ])
    let forecast = app.staticTexts["review.plan.forecast"]
    XCTAssertTrue(forecast.waitForExistence(timeout: 8))
    let move = app.buttons["review.plan.move"]
    XCTAssertTrue(move.isHittable)
    let row = app.buttons.matching(
      NSPredicate(format: "identifier BEGINSWITH 'review.plan.task.' AND label CONTAINS 'Q3'")
    ).firstMatch
    let list = app.collectionViews.firstMatch
    // A row partly under the button counts as hittable, and a tap on its middle then lands on the button.
    for _ in 0..<6 where !row.isHittable || row.frame.midY > move.frame.minY { list.swipeUp(velocity: .slow) }
    XCTAssertTrue(row.isHittable)
    XCTAssertLessThan(row.frame.midY, move.frame.minY)
    XCTAssertFalse(row.isSelected)
    row.tap()
    XCTAssertTrue(row.isSelected)
    XCTAssertTrue(move.isHittable)
    let shot = XCTAttachment(screenshot: app.screenshot())
    shot.name = "Selection at largest text size"
    shot.lifetime = .keepAlways
    add(shot)
    app.buttons["review.plan.cancel"].tap()
  }

  @MainActor func testTomorrowEventEditsReturnToDayAndWeek() throws {
    continueAfterFailure = false
    let app = LorvexApp()
    app.launchArguments = [
      "-setupCompleted", "YES", "-lorvexSeedSampleData", "-lorvexScrollReviewToEnd",
      "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
    ]
    app.launch()
    let review = app.buttons["Review"].firstMatch
    XCTAssertTrue(review.waitForExistence(timeout: 15))
    review.tap()

    let dayEvent = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "review.day.tomorrow.event."))
      .firstMatch
    XCTAssertTrue(dayEvent.waitForExistence(timeout: 8))
    for _ in 0..<8 where !dayEvent.isHittable { app.swipeUp() }
    // Accessibility converts through window coordinates, introducing subpixel rounding.
    let minimumRowHeight: CGFloat = 44 - 0.000001
    XCTAssertGreaterThanOrEqual(dayEvent.frame.height, minimumRowHeight)
    let dayLabel = dayEvent.label
    let title = app.textFields["mobileEditCalendarEvent.title"]
    dayEvent.tap()
    XCTAssertTrue(title.waitForExistence(timeout: 6))
    let original = try XCTUnwrap(title.value as? String)
    XCTAssertTrue(dayLabel.contains(original) && !original.isEmpty)
    // The first tap of three only opens the keyboard when the field is not being edited yet.
    title.tap()
    XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5))
    title.tap(withNumberOfTaps: 3, numberOfTouches: 1)
    let newTitle = "Customer planning call"
    title.typeText(newTitle)
    XCTAssertEqual(title.value as? String, newTitle)
    app.buttons["mobileEditCalendarEvent.confirm"].tap()
    let changed = NSPredicate(format: "exists == true AND label CONTAINS %@", newTitle)
    XCTAssertEqual(
      XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: changed, object: dayEvent)], timeout: 8), .completed,
      dayEvent.debugDescription)
    let dayShot = XCTAttachment(screenshot: app.screenshot())
    dayShot.name = "Updated event in tomorrow’s agenda"
    dayShot.lifetime = .keepAlways
    add(dayShot)

    app.buttons["Week"].firstMatch.tap()
    let weekEvent = app.buttons.matching(
      NSPredicate(
        format: "identifier BEGINSWITH %@ AND label CONTAINS %@",
        "review.week.ahead.", newTitle)
    ).firstMatch
    XCTAssertTrue(weekEvent.waitForExistence(timeout: 8))
    for _ in 0..<12 where !weekEvent.isHittable {
      if weekEvent.frame.midY < app.frame.midY { app.swipeDown() } else { app.swipeUp() }
    }
    XCTAssertGreaterThanOrEqual(weekEvent.frame.height, minimumRowHeight)
    weekEvent.tap()
    XCTAssertTrue(title.waitForExistence(timeout: 6))
    XCTAssertEqual(title.value as? String, newTitle)
    app.buttons["mobileEditCalendarEvent.cancel"].tap()
    XCTAssertTrue(weekEvent.waitForExistence(timeout: 5))
  }

  @MainActor private func openPlanner(arguments: [String] = []) -> XCUIApplication {
    let app = LorvexApp()
    app.launchArguments = [
      "-setupCompleted", "YES", "-lorvexSeedSampleData", "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
    ]
    app.launchArguments += arguments
    app.launch()
    let tab = app.buttons["Review"].firstMatch
    XCTAssertTrue(tab.waitForExistence(timeout: 15))
    tab.tap()
    tapPlanTomorrow(in: app)
    return app
  }

  @MainActor private func tapPlanTomorrow(in app: XCUIApplication) {
    let plan = app.buttons["review.day.stillOpen.tomorrow"]
    // Asking XCTest for a hit point outside the window can fail the test
    // before we get a chance to scroll. The day can reflow after Undo.
    for _ in 0..<8 {
      if plan.exists, app.frame.contains(plan.frame), plan.isHittable {
        plan.tap()
        return
      }
      if plan.exists, plan.frame.midY > 0, plan.frame.midY < app.frame.midY {
        app.swipeDown(velocity: .slow)
      } else {
        app.swipeUp(velocity: .slow)
      }
    }
    XCTFail("Plan Tomorrow did not become reachable. " + app.debugDescription)
  }
}
