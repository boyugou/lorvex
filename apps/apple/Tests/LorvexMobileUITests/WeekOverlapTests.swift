import XCTest

/// Run on a fresh simulator store to seed the mixed event and task cluster.
final class WeekOverlapTests: XCTestCase {
  @MainActor func testChooseShortMeetingAndToggleTaskInCrowdedWeek() throws {
    continueAfterFailure = false
    let app = XCUIApplication()
    app.launchArguments = [
      "-setupCompleted", "YES", "-lorvexSeedSampleData", "-lorvexSeedStressData",
      "-calendar.week.prefersAgenda", "NO", "-lorvexOpenURL", "lorvex://tab/calendar/week",
      "-lorvexPreviewNow", "11:20", "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
    ]
    app.launch()
    let header = app.staticTexts["mobileCalendar.header"]
    XCTAssertTrue(header.waitForExistence(timeout: 40))
    let week = header.label
    let freeze = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Platform migration")).firstMatch
    try XCTSkipUnless(freeze.waitForExistence(timeout: 8), "Run WeekOverlapTests with an empty sample store")
    let group = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "mobileCalendar.overlap."))
      .firstMatch
    let loaded = group.waitForExistence(timeout: 6)
    keep(app, "Week conflicts")
    XCTAssertTrue(loaded)
    XCTAssertTrue(group.label.contains("3 events"))
    XCTAssertTrue(group.label.contains("2 tasks"))
    XCTAssertTrue(group.isHittable)
    let originalY = group.frame.midY
    group.tap()
    let short = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Quick sync")).firstMatch
    XCTAssertTrue(short.waitForExistence(timeout: 8))
    keep(app, "Schedule choices")
    XCTAssertTrue(short.label.contains("11:15"))
    XCTAssertTrue(short.isHittable)
    short.tap()
    let cancel = app.buttons["mobileEditCalendarEvent.cancel"]
    XCTAssertTrue(cancel.waitForExistence(timeout: 8))
    cancel.tap()
    XCTAssertTrue(cancel.waitForNonExistence(timeout: 8))
    XCTAssertEqual(header.label, week)
    XCTAssertEqual(group.frame.midY, originalY, accuracy: 1)
    group.tap()
    let toggle = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "mobileCalendar.week.toggle."))
      .firstMatch
    XCTAssertTrue(toggle.waitForExistence(timeout: 8))
    let before = toggle.label
    toggle.tap()
    let changed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label != %@", before), object: toggle)
    XCTAssertEqual(XCTWaiter.wait(for: [changed], timeout: 10), .completed)
    XCTAssertTrue(toggle.wait(for: \.isEnabled, toEqual: true, timeout: 8))
    toggle.tap()
    XCTAssertTrue(toggle.wait(for: \.label, toEqual: before, timeout: 10))
    app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "mobileCalendar.week.open.")).firstMatch.tap()
    XCTAssertTrue(app.buttons["task.detail.more"].waitForExistence(timeout: 10))
  }

  @MainActor private func keep(_ app: XCUIApplication, _ name: String) {
    let capture = XCTAttachment(screenshot: app.screenshot())
    capture.name = name
    capture.lifetime = .keepAlways
    add(capture)
  }
}
