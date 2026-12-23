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

    XCUIDevice.shared.press(.home)
    let home = XCUIApplication(bundleIdentifier: "com.apple.springboard")
    XCTAssertTrue(home.wait(for: .runningForeground, timeout: 10))
    let from = home.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.4))
    from.press(forDuration: 0.05, thenDragTo: home.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.75)))
    let search = XCUIApplication(bundleIdentifier: "com.apple.Spotlight")
    let field = search.textFields.firstMatch
    XCTAssertTrue(field.waitForExistence(timeout: 10), search.debugDescription)
    field.typeText("weekly timesheet")

    let result = search.descendants(matching: .any).matching(
      NSPredicate(
        format: "label CONTAINS %@ AND NOT (elementType == %d)", title, XCUIElement.ElementType.textField.rawValue)
    ).firstMatch
    XCTAssertTrue(result.waitForExistence(timeout: 20), search.debugDescription)
    let picture = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
    picture.name = "System search"
    picture.lifetime = .keepAlways
    add(picture)
    result.tap()

    XCTAssertTrue(app.wait(for: .runningForeground, timeout: 10))
    XCTAssertTrue(app.staticTexts[title].firstMatch.waitForExistence(timeout: 10), app.debugDescription)
  }
}
