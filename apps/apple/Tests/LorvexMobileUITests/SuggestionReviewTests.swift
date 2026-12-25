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
    try XCTSkipUnless(
      ProcessInfo.processInfo.environment["LORVEX_ALERT_FIXTURE"] == "1",
      "Requires a disposable simulator with notification banners")
    continueAfterFailure = false
    let app = LorvexApp()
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
    let banner = home.descendants(matching: .any).matching(
      NSPredicate(
        format: "label CONTAINS %@", title)
    ).firstMatch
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
      XCTAssertTrue(
        app.wait(for: .runningBackground, timeout: 8)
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
    let rows = app.descendants(matching: .any).matching(
      NSPredicate(
        format:
          "(identifier BEGINSWITH 'mobile.task.row.' OR identifier BEGINSWITH 'mobile.tasks.selectable.') AND label BEGINSWITH %@",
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
    continueAfterFailure = false
    let app = LorvexApp()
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
    continueAfterFailure = false
    let app = LorvexApp()
    app.launchArguments = [
      "-setupCompleted", "YES", "-lorvexSeedSampleData", "-lorvexPreviewSuggestions",
      "-lorvexOpenURL", "lorvex://tab/tasks", "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
    ]
    app.launch()
    XCTAssertTrue(app.navigationBars["Tasks"].waitForExistence(timeout: 20))
    let open = app.buttons["suggestions.open"].firstMatch
    XCTAssertTrue(open.waitForExistence(timeout: 20))
    open.tap()
    let add = app.buttons["suggestions.accept"].firstMatch
    let decline = app.buttons["suggestions.dismiss"].firstMatch
    for _ in 0..<3 {
      let time = app.buttons["suggestions.time"].firstMatch
      let weekly = time.waitForExistence(timeout: 3)
      if weekly {
        capture("Weekly suggestion")
        time.tap()
        let remove = app.buttons["task.field.time.remove"].firstMatch
        XCTAssertTrue(remove.waitForExistence(timeout: 4))
        capture("Edit proposed time")
        let start = app.datePickers["task.field.time.start"].firstMatch
        XCTAssertTrue(start.waitForExistence(timeout: 4))
        start.tap()
        let hour = app.pickerWheels.element(boundBy: 0)
        XCTAssertTrue(hour.waitForExistence(timeout: 4))
        hour.adjust(toPickerWheelValue: "3")
        app.navigationBars.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        XCTAssertTrue(hour.waitForNonExistence(timeout: 4))
        XCTAssertTrue(time.label.contains("3:00") && time.label.contains("3:25"), time.label)
        capture("Rescheduled suggestion")
      }
      let action = weekly ? add : decline
      for _ in 0..<4 where !action.isHittable { app.swipeUp() }
      XCTAssertTrue(action.isHittable)
      action.tap()
      if weekly {
        XCTAssertTrue(time.waitForNonExistence(timeout: 5))
      }
    }
    XCTAssertTrue(decline.waitForNonExistence(timeout: 5))
    XCTAssertFalse(open.exists)
    let receipt = app.buttons["capture.receipt.button"]
    XCTAssertTrue(receipt.waitForExistence(timeout: 8))
    capture("Saved after remaining suggestions were declined")
    receipt.tap()
    XCTAssertTrue(app.showsTask("Prepare the weekly studio brief", timeout: 8))
    XCTAssertTrue(app.buttons["task.detail.add"].waitForExistence(timeout: 8))
    let savedTime = app.descendants(matching: .any).matching(
      NSPredicate(format: "label CONTAINS '3:00' AND label CONTAINS '3:25'")
    ).firstMatch
    XCTAssertTrue(savedTime.waitForExistence(timeout: 4))
    capture("Saved recurring task")
    app.terminate()
    app.launch()
    XCTAssertTrue(app.navigationBars["Tasks"].waitForExistence(timeout: 12))
    XCTAssertFalse(open.exists)
  }

  @MainActor
  func testChangingEstimateDoesNotMoveTheProposedBlock() throws {
    continueAfterFailure = false
    let app = LorvexApp()
    app.launchArguments = [
      "-setupCompleted", "YES", "-lorvexSeedSampleData", "-lorvexPreviewSuggestions",
      "-lorvexPreviewSuggestionReview", "-lorvexOpenURL", "lorvex://tab/tasks",
      "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
    ]
    app.launch()
    let estimate = app.buttons["suggestions.estimate"].firstMatch
    XCTAssertTrue(estimate.waitForExistence(timeout: 20))
    for _ in 0..<3 where !estimate.isHittable { app.swipeUp() }
    let time = app.buttons["suggestions.time"].firstMatch
    let block = time.label
    XCTAssertTrue(block.contains("2:25"), block)
    estimate.tap()
    let field = app.textFields["task.estimate.minutes"].firstMatch
    XCTAssertTrue(field.waitForExistence(timeout: 8))
    XCTAssertEqual(field.value as? String, "25")
    let done = app.buttons["suggestions.estimate.done"].firstMatch
    capture("Estimate and reserved time")
    field.tap()
    app.typeText("1441")
    XCTAssertFalse(done.isEnabled)
    app.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 8))
    app.typeText("40")
    XCTAssertTrue(done.isEnabled)
    done.tap()
    XCTAssertTrue(field.waitForNonExistence(timeout: 6))
    XCTAssertTrue(estimate.waitForExistence(timeout: 5))
    XCTAssertTrue(estimate.value as? String == "40 minutes", estimate.debugDescription)
    XCTAssertEqual(time.label, block)
    capture("A longer estimate leaves the meeting slot intact")
    app.buttons["suggestions.accept"].firstMatch.tap()
    let saved = app.buttons["suggestions.saved"].firstMatch
    XCTAssertTrue(saved.waitForExistence(timeout: 8))
    saved.tap()
    let plan = app.buttons["task.detail.row.doOn"].firstMatch
    XCTAssertTrue(plan.waitForExistence(timeout: 8))
    XCTAssertTrue(plan.label.contains("2:25"), plan.label)
    let amount = app.buttons["task.detail.row.estimate"].firstMatch
    for _ in 0..<3 where !amount.isHittable { app.swipeUp() }
    XCTAssertTrue(amount.label.contains("40"), amount.label)
    capture("Saved estimate and original time")
  }

  @MainActor
  func testAdjustReminderBeforeAddingSuggestion() throws {
    continueAfterFailure = false
    let app = LorvexApp()
    app.launchArguments = [
      "-setupCompleted", "YES", "-lorvexSeedSampleData", "-lorvexPreviewSuggestions",
      "-lorvexPreviewSuggestionReview", "-lorvexOpenURL", "lorvex://tab/tasks",
      "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
    ]
    app.launch()
    let accept = app.buttons["suggestions.accept"].firstMatch
    XCTAssertTrue(accept.waitForExistence(timeout: 30))
    let reminder = app.buttons["suggestions.reminder"].firstMatch
    for _ in 0..<3 where !reminder.isHittable { app.swipeUp() }
    capture("Offered reminder")
    XCTAssertTrue(reminder.isHittable)
    let before = reminder.value as? String
    reminder.tap()
    let picker = app.datePickers.firstMatch
    XCTAssertTrue(picker.waitForExistence(timeout: 5))
    capture("Edit reminder")
    let day = picker.buttons.matching(NSPredicate(format: "label CONTAINS 'January 5'")).firstMatch
    XCTAssertTrue(day.waitForExistence(timeout: 4))
    day.tap()
    app.buttons["Done"].firstMatch.tap()
    XCTAssertTrue(picker.waitForNonExistence(timeout: 5))
    XCTAssertNotEqual(reminder.value as? String, before)
    XCTAssertTrue((reminder.value as? String)?.contains("Jan 5") == true)
    capture("Adjusted reminder")
    accept.tap()
    let saved = app.buttons["suggestions.saved"].firstMatch
    XCTAssertTrue(saved.waitForExistence(timeout: 8))
    saved.tap()
    XCTAssertTrue(app.showsTask("Prepare the weekly studio brief", timeout: 8))
    app.swipeUp()
    capture("Saved reminder")
    let stored = app.descendants(matching: .any).matching(
      NSPredicate(format: "label CONTAINS 'Jan 5' OR label CONTAINS 'January 5'")
    ).firstMatch
    XCTAssertTrue(stored.waitForExistence(timeout: 5))
  }

  @MainActor
  func testOpeningAnAcceptedSuggestionProtectsTheNextEdit() throws {
    continueAfterFailure = false
    let app = LorvexApp()
    app.launchArguments = [
      "-setupCompleted", "YES", "-lorvexSeedSampleData", "-lorvexPreviewSuggestions",
      "-lorvexPreviewSuggestionReview", "-lorvexOpenURL", "lorvex://tab/tasks",
      "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
    ]
    app.launch()
    let accept = app.buttons["suggestions.accept"].firstMatch
    XCTAssertTrue(accept.waitForExistence(timeout: 30))
    XCTAssertTrue(accept.isHittable)
    let y = accept.frame.midY
    accept.tap()
    let saved = app.buttons["suggestions.saved"].firstMatch
    XCTAssertTrue(saved.waitForExistence(timeout: 8))
    XCTAssertEqual(accept.frame.midY, y, accuracy: 2)
    capture("Continue with the next suggestion")
    let title = app.descendants(matching: .any).matching(identifier: "suggestions.title").firstMatch
    XCTAssertTrue(title.waitForExistence(timeout: 5))
    title.tap()
    title.typeText(" today")
    saved.tap()
    let confirmation = app.alerts["Discard unsaved changes?"]
    XCTAssertTrue(confirmation.waitForExistence(timeout: 5))
    capture("Protect edits before opening a saved task")
    confirmation.buttons["Cancel"].tap()
    XCTAssertTrue((title.value as? String)?.contains("today") == true)
    saved.tap()
    confirmation.buttons["Discard"].tap()
    XCTAssertTrue(app.showsTask("Prepare the weekly studio brief", timeout: 8))
    XCTAssertFalse(app.buttons["capture.receipt.button"].exists)
  }

  @MainActor
  func testReviewBatchAtLargestTextSize() throws {
    continueAfterFailure = false
    let app = LorvexApp()
    app.launchArguments = [
      "-setupCompleted", "YES", "-lorvexSeedSampleData", "-lorvexPreviewSuggestions",
      "-lorvexPreviewSuggestionReview", "-lorvexOpenURL", "lorvex://tab/tasks",
      "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL",
      "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
    ]
    app.launch()
    let title = app.descendants(matching: .any).matching(identifier: "suggestions.title").firstMatch
    XCTAssertTrue(title.waitForExistence(timeout: 30))
    let accept = app.buttons["suggestions.accept"].firstMatch
    let decline = app.buttons["suggestions.dismiss"].firstMatch
    let tasks = ["Prepare the weekly studio brief", "Collect the print samples"]
    for task in tasks {
      XCTAssertEqual(title.value as? String, task)
      for _ in 0..<9 where !accept.isHittable { app.swipeUp() }
      XCTAssertTrue(accept.isHittable && decline.isHittable)
      XCTAssertLessThanOrEqual(decline.frame.maxY, accept.frame.minY)
      capture("Actions at largest text size")
      accept.tap()
      XCTAssertTrue(app.buttons["suggestions.saved"].firstMatch.waitForExistence(timeout: 8))
    }
    app.buttons["Done"].firstMatch.tap()
    let receipt = app.buttons["capture.receipt.button"]
    XCTAssertTrue(receipt.waitForExistence(timeout: 8))
    receipt.tap()
    XCTAssertTrue(app.navigationBars["Saved tasks"].waitForExistence(timeout: 8))
    for task in tasks {
      let row = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", task)).firstMatch
      XCTAssertTrue(row.waitForExistence(timeout: 5))
    }
    capture("Two accepted suggestions")
  }

  @MainActor
  private func capture(_ name: String) {
    let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
    shot.name = name
    shot.lifetime = .keepAlways
    add(shot)
  }
}
