import XCTest

final class SuggestionReviewTests: XCTestCase {
  /// Only on the isolated English-language simulator. This test grants
  /// notification permission to its own sample app and uses SpringBoard.
  @MainActor
  func testAddFromSystemSuggestionBanner() throws {
    try exerciseSystemBanner(.add)
  }

  @MainActor
  func testDeclineFromSystemSuggestionBanner() throws {
    try exerciseSystemBanner(.decline)
  }

  @MainActor
  func testReviewFromSystemSuggestionBanner() throws {
    try exerciseSystemBanner(.review)
  }

  @MainActor
  func testColdReviewFromSystemSuggestionBanner() throws {
    try exerciseSystemBanner(.review, cold: true)
  }

  @MainActor
  func testColdAddFromSystemSuggestionBanner() throws {
    try exerciseSystemBanner(.add, cold: true)
  }

  @MainActor
  func testColdDeclineFromSystemSuggestionBanner() throws {
    try exerciseSystemBanner(.decline, cold: true)
  }

  /// The fixture supplies a synthetic hint to the app delegate. The
  /// displayed local notification and system action use SpringBoard.
  @MainActor
  func testSilentWakeDiscoversSuggestionBeforeAdd() throws {
    try exerciseSystemBanner(.add, wake: .simulate)
  }

  @MainActor
  func testMissedWakeDiscoversSuggestionOnActivationWithoutBanner() throws {
    try exerciseSystemBanner(.review, wake: .drop)
  }

  private enum Wake { case local, simulate, drop }

  private enum BannerAction { case add, decline, review }

  @MainActor
  private func exerciseSystemBanner(_ action: BannerAction, cold: Bool = false, wake: Wake = .local) throws {
    #if !targetEnvironment(simulator)
      throw XCTSkip("Simulator only")
    #endif
    try XCTSkipUnless(ProcessInfo.processInfo.environment["LORVEX_ALERT_FIXTURE"] == "1",
      "Requires a disposable simulator with notification banners")
    continueAfterFailure = false
    let app = XCUIApplication()
    let home = XCUIApplication(bundleIdentifier: "com.apple.springboard")
    app.launchArguments = [
      "-setupCompleted", "YES", "-lorvexSeedSampleData", "-lorvexPreviewProposalAlert",
      "-lorvexOpenURL", "lorvex://tab/tasks", "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
    ]
    if wake == .simulate { app.launchArguments.append("-lorvexSimulateProposalWake") }
    if wake == .drop { app.launchArguments.append("-lorvexDropProposalWake") }
    app.launch()
    let allow = home.alerts.buttons["Allow"].firstMatch
    if allow.waitForExistence(timeout: 12) { allow.tap() }
    XCTAssertTrue(app.navigationBars["Tasks"].waitForExistence(timeout: 25))
    XCTAssertFalse(app.buttons["suggestions.open"].firstMatch.exists)
    XCUIDevice.shared.press(.home)
    let title = "Collect the print samples"
    let banner = home.descendants(matching: .any).matching(NSPredicate(
      format: "label CONTAINS %@", title)).firstMatch
    if wake == .drop {
      XCTAssertFalse(banner.waitForExistence(timeout: 3))
      app.activate()
      let open = app.buttons["suggestions.open"].firstMatch
      XCTAssertTrue(open.waitForExistence(timeout: 12))
      open.tap()
      XCTAssertTrue(app.staticTexts[title].waitForExistence(timeout: 5))
      XCTAssertTrue(app.buttons["suggestions.accept"].firstMatch.exists)
      return
    }
    XCTAssertTrue(banner.waitForExistence(timeout: 12))
    if cold {
      app.terminate()
      XCTAssertTrue(app.wait(for: .notRunning, timeout: 5))
    }
    if action == .review {
      banner.tap()
      XCTAssertTrue(app.staticTexts[title].waitForExistence(timeout: 12))
      XCTAssertTrue(app.buttons["suggestions.accept"].firstMatch.waitForExistence(timeout: 8))
      XCTAssertTrue(app.buttons["suggestions.dismiss"].firstMatch.exists)
      XCTAssertFalse(app.alerts.firstMatch.exists, app.alerts.debugDescription)
      let editor = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
      editor.name = "Review from a notification"
      editor.lifetime = .keepAlways
      self.add(editor)
      return
    }
    banner.press(forDuration: 0.8)
    let add = home.buttons["Add to Inbox"].firstMatch
    let decline = home.buttons["Decline"].firstMatch
    XCTAssertTrue(add.waitForExistence(timeout: 5))
    XCTAssertTrue(decline.waitForExistence(timeout: 5))
    let capture = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
    capture.name = "Expanded assistant suggestion"
    capture.lifetime = .keepAlways
    self.add(capture)
    (action == .add ? add : decline).tap()
    if cold {
      XCTAssertTrue(app.wait(for: .runningBackground, timeout: 8)
        || app.state == .runningBackgroundSuspended || app.state == .runningForeground)
    } else {
      XCTAssertNotEqual(app.state, .notRunning)
    }
    app.activate()
    // A background action should not navigate. With no previous scene,
    // the next foreground launch opens Today, as it normally would.
    if cold {
      let tasks = app.tabBars.buttons["Tasks"].firstMatch
      XCTAssertTrue(tasks.waitForExistence(timeout: 12))
      tasks.tap()
    }
    let inbox = app.descendants(matching: .any).matching(identifier: "mobileTasks.list.inbox").firstMatch
    XCTAssertTrue(inbox.waitForExistence(timeout: 12))
    XCTAssertFalse(app.alerts.firstMatch.exists, app.alerts.debugDescription)
    XCTAssertTrue(app.buttons["suggestions.open"].firstMatch.waitForNonExistence(timeout: 8))
    inbox.tap()
    XCTAssertFalse(app.alerts.firstMatch.exists, app.alerts.debugDescription)
    // The completion circle also names the task for VoiceOver.
    let rows = app.descendants(matching: .any).matching(NSPredicate(
      format: "(identifier BEGINSWITH 'mobile.task.row.' OR identifier BEGINSWITH 'mobile.tasks.selectable.') AND label BEGINSWITH %@",
      title))
    if action == .add {
      XCTAssertTrue(rows.firstMatch.waitForExistence(timeout: 10))
      XCTAssertEqual(rows.count, 1)
    } else {
      XCTAssertTrue(app.navigationBars["Inbox"].waitForExistence(timeout: 8))
      XCTAssertEqual(rows.count, 0)
    }
  }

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
