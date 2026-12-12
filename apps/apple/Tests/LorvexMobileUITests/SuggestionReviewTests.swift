import XCTest

final class SuggestionReviewTests: XCTestCase {
  @MainActor
  func testOfflineApprovalShowsRetryAndRecovers() throws {
    try XCTSkipUnless(ProcessInfo.processInfo.environment["LORVEX_SHARED_FIXTURE"] == "1",
      "Requires the dedicated empty shared suggestions fixture")
    continueAfterFailure = false
    let app = XCUIApplication()
    app.launchArguments = [
      "-setupCompleted", "YES", "-lorvexSeedSampleData", "-lorvexPreviewSharedSuggestions", "-lorvexPreviewOffline",
      "-lorvexOpenURL", "lorvex://tab/tasks", "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
    ]
    app.launch()
    // Today can expose the same entry before the launch URL opens Tasks.
    XCTAssertTrue(app.navigationBars["Tasks"].waitForExistence(timeout: 30))
    let open = app.buttons["suggestions.open"].firstMatch
    XCTAssertTrue(open.waitForExistence(timeout: 20))
    open.tap()
    XCTAssertTrue(app.staticTexts["Choose three highlights"].waitForExistence(timeout: 5))
    let add = app.buttons["suggestions.accept"].firstMatch
    for _ in 0..<4 where !add.isHittable { app.swipeUp() }
    XCTAssertTrue(add.isHittable)
    add.tap()
    let retry = app.buttons["suggestions.retry"].firstMatch
    XCTAssertTrue(retry.waitForExistence(timeout: 8))
    XCTAssertFalse(add.exists)
    XCTAssertFalse(app.buttons["suggestions.dismiss"].firstMatch.exists)
    XCTAssertTrue(app.buttons["suggestions.cancel"].firstMatch.exists)
    retry.tap()
    XCTAssertTrue(retry.waitForNonExistence(timeout: 8))
    XCTAssertTrue(app.navigationBars["Tasks"].waitForExistence(timeout: 8))
    XCTAssertFalse(open.exists)
  }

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
