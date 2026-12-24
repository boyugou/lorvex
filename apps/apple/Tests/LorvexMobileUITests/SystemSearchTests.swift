import XCTest

/// The app's tasks in the system's own search, reached the way a person reaches it: by leaving the
/// app and swiping down on the Home Screen.
final class SystemSearchTests: XCTestCase {
  @MainActor
  func testTaskIsFoundInSystemSearchAndOpens() {
    continueAfterFailure = false
    let app = LorvexApp()
    app.launchArguments = [
      "-setupCompleted", "YES", "-lorvexSeedSampleData", "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
    ]
    app.launch()
    let title = "Submit the weekly timesheet"
    XCTAssertTrue(app.wait(for: .runningForeground, timeout: 10))
    XCTAssertTrue(app.buttons["Capture"].firstMatch.waitForExistence(timeout: 15), app.debugDescription)

    // The app writes everything to the search once its first page has settled, and what changed since
    // as it is left.
    Thread.sleep(forTimeInterval: 8)
    XCUIDevice.shared.press(.home)
    let home = XCUIApplication(bundleIdentifier: "com.apple.springboard")
    XCTAssertTrue(home.wait(for: .runningForeground, timeout: 10))
    let from = home.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.4))
    from.press(forDuration: 0.05, thenDragTo: home.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.75)))
    let search = XCUIApplication(bundleIdentifier: "com.apple.Spotlight")
    let field = search.textFields.firstMatch
    XCTAssertTrue(field.waitForExistence(timeout: 10), search.debugDescription)
    // The rows alone: the field completes what is typed with the same words.
    let results = search.cells.matching(NSPredicate(format: "label CONTAINS %@", title))
    let result = results.firstMatch
    // The search keeps the words of the last time, and a result that was opened as it read then.
    for name in ["Clear text", "Clear"] {
      let clear = search.buttons[name].firstMatch
      if clear.waitForExistence(timeout: 2) { clear.tap() }
    }
    XCTAssertTrue(result.waitForNonExistence(timeout: 5), search.debugDescription)
    // It answers from what the system has taken in when words are typed, which on a busy machine
    // lags behind the app.
    for _ in 0..<8 where !result.exists {
      let clear = field.buttons["Clear text"]
      if clear.exists { clear.tap() }
      field.typeText("weekly timesheet")
      _ = result.waitForExistence(timeout: 12)
    }
    XCTAssertTrue(result.exists, search.debugDescription)
    XCTAssertFalse(result.label.contains("12:00"), result.label)
    // The task of an earlier run, from a store that is gone, went with the rest of its domain.
    XCTAssertEqual(results.count, 1, search.debugDescription)
    let picture = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
    picture.name = "System search"
    picture.lifetime = .keepAlways
    add(picture)
    result.tap()

    XCTAssertTrue(app.wait(for: .runningForeground, timeout: 10))
    XCTAssertTrue(app.staticTexts[title].firstMatch.waitForExistence(timeout: 10), app.debugDescription)
  }
}
