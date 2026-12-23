import XCTest

final class HomeScreenQuickActionTests: XCTestCase {
  @MainActor
  private func launchWorkspace() -> XCUIApplication {
    continueAfterFailure = false
    let app = LorvexApp()
    app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
    app.launch()
    let skip = app.buttons["setup.firstTask.skip"]
    if skip.waitForExistence(timeout: 3) { skip.tap() }
    XCTAssertTrue(app.navigationBars["Today"].waitForExistence(timeout: 10))
    return app
  }

  @MainActor
  private func chooseHomeScreenAction(_ identifier: String) {
    let home = XCUIApplication(bundleIdentifier: "com.apple.springboard")
    let icon = home.icons["Lorvex"].firstMatch
    for _ in 0..<3 {
      if icon.exists && icon.isHittable { break }
      home.swipeLeft()
    }
    XCTAssertTrue(icon.isHittable, home.debugDescription)
    icon.press(forDuration: 1)
    let item = home.buttons[identifier]
    XCTAssertTrue(item.waitForExistence(timeout: 5), home.debugDescription)
    item.tap()
  }

  @MainActor
  func testQuickCaptureStartsTerminatedApp() {
    let app = launchWorkspace()
    app.terminate()
    chooseHomeScreenAction("com.lorvex.apple.quickCapture")
    let field = app.descendants(matching: .any).matching(identifier: "mobileCapture.title").firstMatch
    XCTAssertTrue(field.waitForExistence(timeout: 10))
  }

  @MainActor
  func testOpenTodayResumesFromReview() {
    let app = launchWorkspace()
    app.buttons["Review"].firstMatch.tap()
    XCTAssertTrue(app.navigationBars["Review"].waitForExistence(timeout: 10))
    XCUIDevice.shared.press(.home)
    chooseHomeScreenAction("com.lorvex.apple.openToday")
    XCTAssertTrue(app.navigationBars["Today"].waitForExistence(timeout: 10))
  }
}

final class TabContinuityTests: XCTestCase {
  @MainActor
  func testCalendarLinkKeepsTheOpenTasksList() {
    continueAfterFailure = false
    let app = LorvexApp()
    app.launchArguments = [
      "-setupCompleted", "YES", "-lorvexSeedSampleData", "-lorvexOpenURL", "lorvex://list/inbox",
      "-lorvexOpenURLLater", "lorvex://open/calendar?day=2027-03-08",
      "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
    ]
    app.launch()
    let inbox = app.navigationBars["Inbox"]
    // A hosted runner has taken 11 seconds to draw the first screen.
    XCTAssertTrue(app.buttons["mobileCalendar.toolbarCreate"].firstMatch.waitForExistence(timeout: 40))
    let tasks = app.buttons["Tasks"].firstMatch
    XCTAssertTrue(tasks.waitForExistence(timeout: 5))
    tasks.tap()
    let returned = inbox.waitForExistence(timeout: 5)
    let image = XCTAttachment(screenshot: app.screenshot())
    image.lifetime = .keepAlways
    image.name = "Back in Tasks"
    add(image)
    XCTAssertTrue(returned)
  }
}
