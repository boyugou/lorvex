import XCTest

final class SuggestionReviewTests: XCTestCase {
  /// Run on a clean simulator. The sample loader deliberately skips a populated database.
  @MainActor
  func testReviewAndClearSuggestionsFromTasks() throws {
    try XCTSkipUnless(ProcessInfo.processInfo.environment["LORVEX_SUGGESTION_FIXTURE"] == "1",
      "Requires the dedicated empty suggestions fixture")
    continueAfterFailure = false
    let app = XCUIApplication()
    app.launchArguments = [
      "-setupCompleted", "YES", "-lorvexSeedSampleData", "-lorvexPreviewSuggestions",
      "-lorvexOpenURL", "lorvex://tab/tasks", "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
    ]
    app.launch()
    let open = app.buttons["suggestions.open"].firstMatch
    XCTAssertTrue(open.waitForExistence(timeout: 20))
    open.tap()
    let add = app.buttons["suggestions.accept"].firstMatch
    let decline = app.buttons["suggestions.dismiss"].firstMatch
    for _ in 0..<3 {
      let weekly = app.staticTexts["Choose three highlights"].waitForExistence(timeout: 3)
      let action = weekly ? add : decline
      for _ in 0..<4 where !action.isHittable { app.swipeUp() }
      XCTAssertTrue(action.isHittable)
      action.tap()
      if weekly {
        XCTAssertTrue(app.staticTexts["Choose three highlights"].waitForNonExistence(timeout: 5))
      }
    }
    XCTAssertTrue(decline.waitForNonExistence(timeout: 5))
    XCTAssertFalse(open.exists)
    app.terminate()
    app.launch()
    XCTAssertTrue(app.navigationBars["Tasks"].waitForExistence(timeout: 12))
    XCTAssertFalse(open.exists)
  }
}
