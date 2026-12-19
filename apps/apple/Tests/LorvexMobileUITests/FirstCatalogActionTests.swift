import XCTest

/// Run on a fresh simulator store. No scenario saves sample data.
@MainActor
final class FirstCatalogActionTests: XCTestCase {
  private func open(_ path: String) -> XCUIApplication {
    continueAfterFailure = false
    let app = XCUIApplication()
    app.launchArguments = [
      "-setupCompleted", "YES", "-lorvexOpenURL", "lorvex://\(path)",
      "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
    ]
    app.launch()
    return app
  }

  func testEmptyCatalogsOpenTheirOwnSheets() {
    for (path, prefix, cancel) in [
      ("tab/habits", "mobileHabits", "mobileCreateHabit.cancel"),
      ("dest/memory", "mobileMemory", "mobileMemory.composer.cancel"),
    ] {
      let app = open(path)
      let create = app.buttons["\(prefix).first.create"].firstMatch
      XCTAssertTrue(create.waitForExistence(timeout: 15))
      XCTAssertFalse(app.buttons["\(prefix).batch.toggle"].exists)
      XCTAssertFalse(app.buttons["mobileHabits.toolbarCreate"].exists)
      XCTAssertFalse(app.buttons["mobileMemory.new"].exists)
      create.tap()
      let close = app.buttons[cancel].firstMatch
      XCTAssertTrue(close.waitForExistence(timeout: 8))
      close.tap()
      XCTAssertTrue(close.waitForNonExistence(timeout: 8))
      XCTAssertTrue(create.exists)
      app.terminate()
    }
  }

  func testTryAnExampleAndCancelWithoutDiscardDialog() {
    let app = open("tab/tasks")
    let example = app.buttons["mobileTasks.firstTask"].firstMatch
    XCTAssertTrue(example.waitForExistence(timeout: 15))
    XCTAssertTrue(
      example.label.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ").contains("Read tomorrow 20 min"),
      example.label)
    example.tap()
    let add = app.buttons["mobileCapture.confirm"].firstMatch
    XCTAssertTrue(add.waitForExistence(timeout: 8))
    XCTAssertTrue(add.isEnabled)
    app.buttons["mobileCapture.cancel"].firstMatch.tap()
    XCTAssertTrue(add.waitForNonExistence(timeout: 8))
    XCTAssertTrue(example.exists)
  }
}
