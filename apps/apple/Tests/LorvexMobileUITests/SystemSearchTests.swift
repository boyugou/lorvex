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
    XCTAssertTrue(app.wait(for: .runningForeground, timeout: 10))
    // Each launch has a fresh workspace, but Spotlight can still offer a
    // result for yesterday's copy of the same sample task. Create a dated
    // task with a distinct name so we can tell when this write has arrived.
    let prefix = "Check project timesheet"
    let title = prefix + " ref" + UUID().uuidString.prefix(6).lowercased()
    let capture = app.buttons["Capture"].firstMatch
    XCTAssertTrue(capture.waitForExistence(timeout: 30), app.debugDescription)
    capture.tap()
    let editor = app.descendants(matching: .any)["mobileCapture.title"].firstMatch
    XCTAssertTrue(editor.waitForExistence(timeout: 10))
    app.typeText(title + " due tomorrow")
    app.buttons["mobileCapture.confirm"].tap()
    XCTAssertTrue(app.buttons["capture.receipt.button"].waitForExistence(timeout: 10))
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
      field.typeText("project timesheet")
      _ = result.waitForExistence(timeout: 12)
    }
    XCTAssertTrue(result.exists, search.debugDescription)
    XCTAssertFalse(result.label.contains("12:00"), result.label)
    // Top Hit can show a different task opened on a prior run. Count
    // copies of this task and preserve the whole result screen for review.
    XCTAssertEqual(results.count, 1, search.debugDescription)
    let picture = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
    picture.name = "System search"
    picture.lifetime = .keepAlways
    add(picture)
    result.tap()

    XCTAssertTrue(app.wait(for: .runningForeground, timeout: 10))
    XCTAssertTrue(app.showsTask(title, timeout: 10), app.debugDescription)
  }
}
