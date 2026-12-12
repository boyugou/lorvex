import XCTest

@MainActor
final class HabitCatalogTests: XCTestCase {
  func testCheckInAndResetFromCatalog() {
    continueAfterFailure = false
    let app = XCUIApplication()
    app.launchArguments = [
      "-setupCompleted", "YES", "-lorvexSeedSampleData", "-lorvexOpenURL", "lorvex://tab/habits",
      "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
    ]
    app.launch()
    let header = app.descendants(matching: .any).matching(identifier: "mobileHabits.progress").firstMatch
    XCTAssertTrue(header.waitForExistence(timeout: 15))
    XCTAssertTrue(header.label.contains("2/4"), header.label)
    let ring = app.buttons["Complete Meditate"]
    XCTAssertTrue(ring.waitForExistence(timeout: 5))
    ring.tap()
    let reset = app.buttons["Reset Meditate"]
    XCTAssertTrue(reset.waitForExistence(timeout: 8))
    XCTAssertTrue(header.label.contains("3/4"), header.label)
    XCTAssertTrue(reset.wait(for: \.isEnabled, toEqual: true, timeout: 8))
    reset.tap()
    XCTAssertTrue(ring.waitForExistence(timeout: 8))
    XCTAssertTrue(header.label.contains("2/4"), header.label)
    let select = app.buttons["mobileHabits.batch.toggle"]
    select.tap()
    XCTAssertTrue(header.waitForNonExistence(timeout: 5))
    XCTAssertFalse(ring.exists)
    select.tap()
    XCTAssertTrue(header.waitForExistence(timeout: 5))
    XCTAssertTrue(ring.waitForExistence(timeout: 5))
  }
}
