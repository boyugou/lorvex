import CoreSpotlight
import XCTest

/// The app's tasks in the system's own search, reached the way a person reaches it: by leaving the
/// app and swiping down on the Home Screen.
final class SystemSearchTests: XCTestCase {
  @MainActor
  func testMissingTaskLetsTheUserFindAndChooseAnotherTask() {
    continueAfterFailure = false
    let app = LorvexApp()
    app.launchArguments = [
      "-setupCompleted", "YES", "-lorvexSeedSampleData", "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
      "-lorvexOpenURL", "lorvex://task/removed-sample",
    ]
    app.launch()
    let search = app.descendants(matching: .any)["mobileRoute.searchTasks"].firstMatch
    XCTAssertTrue(search.waitForExistence(timeout: 20))
    XCTAssertTrue(app.staticTexts["Task Not Found"].exists)
    let image = XCTAttachment(screenshot: app.screenshot())
    image.name = "Missing task"
    image.lifetime = .keepAlways
    add(image)
    let submit = app.buttons["mobileRoute.submitSearch"]
    XCTAssertFalse(submit.isEnabled)
    search.tap()
    app.typeText("dentist")
    XCTAssertTrue(submit.isEnabled)
    submit.tap()
    let result = app.buttons.matching(
      NSPredicate(format: "identifier BEGINSWITH 'mobile.task.row.' AND label CONTAINS 'dentist'")
    ).firstMatch
    XCTAssertTrue(result.waitForExistence(timeout: 8))
    XCTAssertTrue(app.navigationBars["dentist"].waitForExistence(timeout: 5), app.debugDescription)
    let clear = app.buttons["mobileTasks.search.clearSubmitted"]
    XCTAssertTrue(clear.isHittable)
    let results = XCTAttachment(screenshot: app.screenshot())
    results.name = "Matching tasks"
    results.lifetime = .keepAlways
    add(results)
    result.tap()
    XCTAssertTrue(app.showsTask("Book the dentist appointment", timeout: 8))
    app.backButton.tap()
    XCTAssertTrue(clear.waitForExistence(timeout: 8))
    clear.tap()
    XCTAssertTrue(app.buttons["mobileTasks.collection.All"].waitForExistence(timeout: 8))
  }

  @MainActor
  func testEventLinkWaitsForNewEventDraft() throws {
    continueAfterFailure = false
    let app = LorvexApp()
    app.launchArguments = [
      "-setupCompleted", "YES", "-lorvexSeedSampleData", "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
      "-lorvexOpenURL", "lorvex://sheet/event/days",
    ]
    app.launch()
    let notes = app.descendants(matching: .any)["mobileCreateCalendarEvent.notes"].firstMatch
    XCTAssertTrue(notes.waitForExistence(timeout: 30))
    notes.tap()
    notes.typeText("Bring a field notebook")
    // XCUIApplication.open relaunches the app. Deliver to the running editor.
    XCUIDevice.shared.system.open(try XCTUnwrap(URL(string: "lorvex://event/removed-sample")))
    XCTAssertTrue(notes.waitForExistence(timeout: 8))
    XCTAssertEqual(notes.value as? String, "Bring a field notebook")
    app.buttons["mobileCreateCalendarEvent.cancel"].tap()
    let confirmation = app.alerts["Discard unsaved changes?"]
    XCTAssertTrue(confirmation.waitForExistence(timeout: 5))
    confirmation.buttons["Keep Editing"].tap()
    XCTAssertTrue(confirmation.waitForNonExistence(timeout: 5))
    XCTAssertEqual(notes.value as? String, "Bring a field notebook")
    app.buttons["mobileCreateCalendarEvent.cancel"].tap()
    XCTAssertTrue(confirmation.waitForExistence(timeout: 5))
    confirmation.buttons["Discard"].tap()
    XCTAssertTrue(app.staticTexts["Event Not Found"].waitForExistence(timeout: 8), app.debugDescription)
    app.buttons["Done"].firstMatch.tap()
    XCTAssertTrue(app.staticTexts["Event Not Found"].waitForNonExistence(timeout: 8))
  }

  @MainActor
  func testMissingEventOpensCalendarSearch() {
    continueAfterFailure = false
    let app = LorvexApp()
    app.launchArguments = [
      "-setupCompleted", "YES", "-lorvexSeedSampleData", "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
      "-lorvexOpenURL", "lorvex://event/removed-sample",
    ]
    app.launch()
    // Wait for the search sheet's own title. During presentation the
    // underlying calendar and the sheet can both be in the accessibility tree.
    let title = app.navigationBars["Event Not Found"]
    XCTAssertTrue(title.waitForExistence(timeout: 30), app.debugDescription)
    let shot = XCTAttachment(screenshot: app.screenshot())
    shot.name = "Missing event"
    shot.lifetime = .keepAlways
    add(shot)
    let field = app.searchFields.firstMatch
    XCTAssertTrue(field.waitForExistence(timeout: 8))
    field.tap()
    field.typeText("standup")
    let result = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Team standup'")).firstMatch
    XCTAssertTrue(result.waitForExistence(timeout: 8))
    XCTAssertTrue(result.isHittable)
    let matches = XCTAttachment(screenshot: app.screenshot())
    matches.name = "Calendar matches"
    matches.lifetime = .keepAlways
    add(matches)
    result.tap()
    let close = app.buttons["mobileEditCalendarEvent.cancel"]
    XCTAssertTrue(close.waitForExistence(timeout: 8))
    close.tap()
    XCTAssertTrue(result.waitForExistence(timeout: 8))
  }

  /// Finds an item of the test's own, or skips the test. The search of a simulator that has just
  /// started can take minutes to answer anything at all, whoever wrote it: 3 and 12 minutes in two
  /// runs on a hosted machine. Nothing the app does is to be learned from that.
  @MainActor
  private func requireAnsweringSystemSearch(within limit: TimeInterval = 240) async throws {
    let word = "Quenfold" + UUID().uuidString.prefix(6).lowercased()
    let attributes = CSSearchableItemAttributeSet(contentType: .text)
    attributes.title = word
    let item = CSSearchableItem(uniqueIdentifier: word, domainIdentifier: "control", attributeSet: attributes)
    let answered = XCTestExpectation(description: "The system's search answers")
    try await CSSearchableIndex.default().indexSearchableItems([item])
    let asking = Task.detached {
      while !Task.isCancelled {
        let query = CSSearchQuery(queryString: "title == '\(word)'", queryContext: CSSearchQueryContext())
        for try await _ in query.results { return answered.fulfill() }
        try await Task.sleep(for: .seconds(2))
      }
    }
    let start = Date()
    let result = await XCTWaiter().fulfillment(of: [answered], timeout: limit)
    asking.cancel()
    print("the system's search answered: \(result == .completed), after \(Int(Date().timeIntervalSince(start))) s")
    CSSearchableIndex.default().deleteSearchableItems(withIdentifiers: [word]) { _ in }
    if result != .completed { throw XCTSkip("The system's search did not answer within \(Int(limit)) s") }
  }

  @MainActor
  func testTaskIsFoundInSystemSearchAndOpens() async throws {
    continueAfterFailure = false
    try await requireAnsweringSystemSearch()
    let app = LorvexApp()
    app.usesSystemSearch = true
    #if targetEnvironment(simulator)
      let runID = UUID().uuidString
      let published = XCTDarwinNotificationExpectation(notificationName: "com.lorvex.apple.qa.search.\(runID)")
      let visible = XCTDarwinNotificationExpectation(notificationName: "com.lorvex.apple.qa.searchable.\(runID)")
      app.launchEnvironment["LORVEX_QA_SEARCH_RUN_ID"] = runID
    #endif
    app.launchArguments = [
      "-lorvexTraceSearch",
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
    #if targetEnvironment(simulator)
      // The receipt confirms the save. Keep the app awake until the real
      // Spotlight write containing this capture finishes, before going Home.
      let publication = await XCTWaiter().fulfillment(of: [published], timeout: 120)
      XCTAssertEqual(publication, .completed, "The app did not finish indexing the captured task.")
      // The independent control took 205 seconds on a cold simulator.
      // A successful write can precede the first match in the app's own
      // index. Still require Spotlight itself to find and open this task.
      let read = await XCTWaiter().fulfillment(of: [visible], timeout: 240)
      print("Spotlight in-app readback before Home: \(read == .completed)")
    #endif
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
    guard result.exists else {
      // Keep the original failure. Reopening the app only lets its
      // simulator probe report whether this ID is in its own index.
      let screen = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
      screen.name = "Missing Spotlight result"
      screen.lifetime = .keepAlways
      add(screen)
      let failure = search.debugDescription
      if app.state == .runningBackground || app.state == .runningBackgroundSuspended {
        app.activate()
        try? await Task.sleep(for: .seconds(3))
      }
      XCTFail("Spotlight did not offer the saved task. " + failure)
      return
    }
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
