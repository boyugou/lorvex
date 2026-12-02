import XCTest

final class TodayScheduleButtonTests: XCTestCase {
  @MainActor func testOpenScheduleFromSummary() {
    checkSchedule()
  }

  @MainActor func testOpenScheduleAtAccessibilitySize() {
    checkSchedule(arguments: ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"])
  }

  @MainActor private func checkSchedule(arguments: [String] = []) {
    continueAfterFailure = false
    let app = XCUIApplication()
    app.launchArguments = ["-setupCompleted", "YES", "-lorvexSeedSampleData",
      "-lorvexOpenURL", "lorvex://tab/today", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"] + arguments
    app.launch()
    let schedule = app.buttons["today.schedule.open"]
    XCTAssertTrue(schedule.waitForExistence(timeout: 12))
    XCTAssertEqual(schedule.label, "Schedule")
    XCTAssertTrue(schedule.isHittable)
    XCTAssertFalse(app.descendants(matching: .any)["today.strip"].exists)
    let shot = XCTAttachment(screenshot: app.screenshot())
    shot.name = arguments.isEmpty ? "Today" : "Today at accessibility size"
    shot.lifetime = .keepAlways
    add(shot)
    schedule.tap()
    XCTAssertTrue(app.navigationBars["Schedule"].waitForExistence(timeout: 6))
  }
}
