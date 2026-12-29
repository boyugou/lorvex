import XCTest

final class FirstRunTests: XCTestCase {
  @MainActor
  func testDecliningSyncReturnsToWelcomeAndTheCalendarOffersItself() {
    continueAfterFailure = false
    let app = LorvexApp()
    app.launchArguments = [
      "-setupCompleted", "NO", "-lorvexSeedSampleData", "-lorvexCalendarOffer",
      "-lorvexOpenURL", "lorvex://tab/calendar/week", "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
    ]
    app.launch()
    let skip = app.buttons["setup.firstTask.skip"]
    XCTAssertTrue(skip.waitForExistence(timeout: 15), app.debugDescription)
    XCTAssertGreaterThanOrEqual(skip.frame.height, 44)
    XCTAssertGreaterThanOrEqual(app.buttons["Sync with iCloud"].frame.height, 44)
    app.buttons["Sync with iCloud"].tap()

    let notNow = app.buttons["setup.sync.notNow"]
    XCTAssertTrue(notNow.waitForExistence(timeout: 5), app.debugDescription)
    XCTAssertTrue(app.buttons["setup.sync.turnOn"].isHittable)
    XCTAssertGreaterThanOrEqual(app.buttons["setup.sync.turnOn"].frame.height, 44)
    XCTAssertGreaterThanOrEqual(notNow.frame.height, 44)
    notNow.tap()
    XCTAssertTrue(skip.waitForExistence(timeout: 5), app.debugDescription)
    skip.tap()

    let decline = app.buttons["calendar.offer.notNow"]
    XCTAssertTrue(decline.waitForExistence(timeout: 10), app.debugDescription)
    XCTAssertTrue(app.buttons["calendar.offer.turnOn"].isHittable)
    decline.tap()
    XCTAssertTrue(decline.waitForNonExistence(timeout: 5))
  }

  @MainActor
  func testSyncChoiceLeavesRoomToReadAtLargestSize() {
    continueAfterFailure = false
    let app = LorvexApp()
    app.launchArguments = [
      "-setupCompleted", "NO", "-lorvexSetupStep", "cloudSync",
      "-AppleLanguages", "(de)", "-AppleLocale", "de_DE",
      "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL",
    ]
    app.launch()
    let devices = app.staticTexts.matching(
      NSPredicate(format: "label CONTAINS %@", "Auf jedem Gerät dasselbe")
    ).firstMatch
    XCTAssertTrue(devices.waitForExistence(timeout: 15))
    XCTAssertTrue(devices.isHittable, "The first explanation should be visible before scrolling.")
    let back = app.buttons["setup.sync.notNow"]
    if app.frame.width < 600 {
      XCTAssertLessThan(devices.frame.minY, app.frame.midY)
      XCTAssertFalse(back.isHittable, "Read the details before the choices take the screen.")
    }
    for _ in 0..<10 where !back.isHittable { app.swipeUp() }
    XCTAssertTrue(back.isHittable)
    XCTAssertTrue(app.buttons["setup.sync.turnOn"].isHittable)
    let image = XCTAttachment(screenshot: app.screenshot())
    image.name = "Sync choices after reading"
    image.lifetime = .keepAlways
    add(image)
    back.tap()
    XCTAssertTrue(app.buttons["setup.firstTask.skip"].waitForExistence(timeout: 5))
  }

  @MainActor
  func testReadSyncInLandscape() {
    continueAfterFailure = false
    XCUIDevice.shared.orientation = .landscapeLeft
    defer { XCUIDevice.shared.orientation = .portrait }
    let app = LorvexApp()
    app.launchArguments = [
      "-setupCompleted", "NO", "-lorvexSetupStep", "cloudSync",
      "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
    ]
    app.launch()
    let explanation = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "Private to you")).firstMatch
    XCTAssertTrue(explanation.waitForExistence(timeout: 15))
    let back = app.buttons["setup.sync.notNow"]
    for _ in 0..<5 where !back.isHittable { app.swipeUp() }
    XCTAssertTrue(back.isHittable)
    XCTAssertTrue(app.buttons["setup.sync.turnOn"].isHittable)
    let snapshot = XCUIScreen.main.screenshot()
    XCTAssertGreaterThan(snapshot.image.size.width, snapshot.image.size.height)
    let image = XCTAttachment(screenshot: snapshot)
    image.name = "Landscape choices"
    image.lifetime = .keepAlways
    add(image)
    back.tap()
    XCTAssertTrue(app.buttons["setup.firstTask.skip"].waitForExistence(timeout: 5))
  }

  /// The words alone are taller than the phone at this size.
  @MainActor
  func testTheCalendarOfferCanBeAnsweredAtTheLargestTextSize() {
    let app = LorvexApp()
    app.launchArguments = [
      "-setupCompleted", "YES", "-lorvexSeedSampleData", "-lorvexCalendarOffer",
      "-lorvexOpenURL", "lorvex://tab/calendar/week", "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
      "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL",
    ]
    app.launch()
    let decline = app.buttons["calendar.offer.notNow"]
    XCTAssertTrue(decline.waitForExistence(timeout: 15), app.debugDescription)
    let image = XCTAttachment(screenshot: app.screenshot())
    image.name = "Calendar offer"
    image.lifetime = .keepAlways
    add(image)
    XCTAssertTrue(app.buttons["calendar.offer.turnOn"].isHittable)
    XCTAssertTrue(decline.isHittable)
    decline.tap()
    XCTAssertTrue(decline.waitForNonExistence(timeout: 5))
  }

  @MainActor
  func testFirstTaskSurvivesCheckingSyncOptions() {
    continueAfterFailure = false
    let app = LorvexApp()
    app.launchArguments = [
      "-setupCompleted", "NO", "-lorvexSeedSampleData", "-lorvexPreviewNow", "08:10",
      "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
    ]
    app.launch()
    let field = app.textFields["today.firstTask.title"].firstMatch
    XCTAssertTrue(field.waitForExistence(timeout: 25), app.debugDescription)
    func capture(_ name: String) {
      let image = XCTAttachment(screenshot: app.screenshot())
      image.name = name
      image.lifetime = .keepAlways
      add(image)
    }
    let submit = app.buttons["today.firstTask.add"].firstMatch
    XCTAssertTrue(submit.exists)
    XCTAssertFalse(submit.isEnabled)
    XCTAssertGreaterThanOrEqual(submit.frame.height, 44)
    capture("Welcome")
    let title = "Book the reading room"
    field.tap()
    field.typeText(title)
    capture("Writing the first task")
    let sync = app.buttons["Sync with iCloud"].firstMatch
    for _ in 0..<3 where !sync.isHittable { app.swipeUp() }
    XCTAssertTrue(sync.isHittable, app.debugDescription)
    sync.tap()
    let notNow = app.buttons["setup.sync.notNow"]
    XCTAssertTrue(notNow.waitForExistence(timeout: 8))
    capture("iCloud choice")
    notNow.tap()
    XCTAssertTrue(field.waitForExistence(timeout: 8))
    capture("Back to the first task")
    XCTAssertEqual(field.value as? String, title)

    let skip = app.buttons["setup.firstTask.skip"]
    skip.tap()
    let alert = app.alerts.firstMatch
    XCTAssertTrue(alert.waitForExistence(timeout: 5))
    capture("Confirm before leaving")
    alert.buttons["Cancel"].tap()
    XCTAssertEqual(field.value as? String, title)
    app.buttons["today.firstTask.add"].firstMatch.tap()
    XCTAssertTrue(skip.waitForNonExistence(timeout: 8))
    let open = app.buttons["capture.receipt.button"]
    XCTAssertTrue(open.waitForExistence(timeout: 5), app.debugDescription)
    XCTAssertTrue(open.isHittable)
    capture("Saved on a busy morning")
    open.tap()
    // A single accessibility snapshot took over nine seconds on a hosted runner.
    XCTAssertTrue(app.showsTask(title, timeout: 20), app.debugDescription)
    app.navigationBars.buttons.element(boundBy: 0).tap()
    XCTAssertTrue(app.navigationBars["Today"].waitForExistence(timeout: 10))
    let tasks = app.buttons.matching(
      NSPredicate(format: "identifier BEGINSWITH 'mobile.task.row.' AND label CONTAINS %@", title))
    for _ in 0..<3 {
      if tasks.firstMatch.exists && tasks.firstMatch.isHittable { break }
      app.swipeUp()
    }
    XCTAssertTrue(tasks.firstMatch.isHittable, app.debugDescription)
    XCTAssertEqual(tasks.count, 1)
  }

  @MainActor
  func testDiscardingTheWelcomeDraftLeavesTodayEmpty() {
    continueAfterFailure = false
    let app = LorvexApp()
    app.launchArguments = ["-setupCompleted", "NO", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
    app.launch()
    let field = app.textFields["today.firstTask.title"].firstMatch
    XCTAssertTrue(field.waitForExistence(timeout: 20))
    field.tap()
    field.typeText("Unfinished task")
    let skip = app.buttons["setup.firstTask.skip"]
    skip.tap()
    let discard = app.alerts.firstMatch.buttons["Discard"]
    XCTAssertTrue(discard.waitForExistence(timeout: 5))
    discard.tap()
    XCTAssertTrue(skip.waitForNonExistence(timeout: 8))
    XCTAssertTrue(field.waitForNonExistence(timeout: 8))
    XCTAssertFalse(app.buttons["today.firstTask.add"].firstMatch.exists)
    let newTask = app.buttons["today.newTask"]
    XCTAssertTrue(newTask.waitForExistence(timeout: 10), app.debugDescription)
    XCTAssertFalse(app.buttons["today.chooseTask"].exists)
    let schedule = app.descendants(matching: .any)["today.schedulePane"].firstMatch
    XCTAssertFalse(schedule.exists)
    let empty = XCTAttachment(screenshot: app.screenshot())
    empty.name = "Today after skip"
    empty.lifetime = .keepAlways
    add(empty)

    newTask.tap()
    let day = app.buttons["mobileCapture.day"]
    XCTAssertTrue(day.waitForExistence(timeout: 8))
    XCTAssertEqual(day.value as? String, "Today")
    let editor = app.descendants(matching: .any).matching(identifier: "mobileCapture.title").firstMatch
    XCTAssertNotEqual(editor.value as? String, "Unfinished task")
    let title = "Book the reading room"
    editor.typeText(title + " 20 min")
    let draft = XCTAttachment(screenshot: app.screenshot())
    draft.name = "First capture after skip"
    draft.lifetime = .keepAlways
    add(draft)
    app.buttons["mobileCapture.confirm"].tap()
    let task = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", title)).firstMatch
    XCTAssertTrue(task.waitForExistence(timeout: 10), app.debugDescription)
    XCTAssertFalse(newTask.exists)
    // A portrait tablet with space for a 440 pt list, divider and 380 pt schedule.
    if min(app.frame.width, app.frame.height) >= 821 {
      XCTAssertTrue(schedule.waitForExistence(timeout: 8), app.debugDescription)
      let planned = XCTAttachment(screenshot: app.screenshot())
      planned.name = "Schedule after the first task"
      planned.lifetime = .keepAlways
      add(planned)
    }
  }

  #if targetEnvironment(simulator)
    @MainActor
    func testEraseLocalDataReturnsToWelcome() {
      continueAfterFailure = false
      let app = LorvexApp()
      app.usesSystemSearch = true
      app.launchArguments = [
        "-setupCompleted", "YES", "-lorvexSeedSampleData",
        "-AppleLanguages", "(en)", "-AppleLocale", "en_US", "-lorvexOpenURL", "lorvex://dest/settings",
      ]
      app.launch()
      XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 20))
      let erase = app.buttons["mobileSettings.resetDevice"]
      for _ in 0..<4 where !erase.exists || !erase.isHittable { app.swipeUp() }
      XCTAssertTrue(erase.isHittable)
      erase.tap()
      let cancel = app.buttons["mobileSettings.resetDevice.confirm.cancel"]
      XCTAssertTrue(cancel.waitForExistence(timeout: 5))
      let image = XCTAttachment(screenshot: app.screenshot())
      image.name = "Erase on this device"
      image.lifetime = .keepAlways
      add(image)
      cancel.tap()
      XCTAssertTrue(cancel.waitForNonExistence(timeout: 5))
      XCTAssertTrue(erase.isHittable)
      erase.tap()
      let confirm = app.buttons["mobileSettings.resetDevice.confirm.confirm"]
      XCTAssertTrue(confirm.waitForExistence(timeout: 5))
      confirm.tap()
      let welcome = app.buttons["setup.firstTask.skip"]
      // A busy search service has a bounded cleanup window. Only allow
      // the longer wait while the user can actually see the status.
      let progress = app.descendants(matching: .any)["mobileSettings.resetDevice.progress"].firstMatch
      let failure = app.staticTexts["mobileSettings.resetDevice.error"]
      if progress.exists {
        let working = XCTAttachment(screenshot: app.screenshot())
        working.name = "Clearing local data"
        working.lifetime = .keepAlways
        add(working)
        XCTAssertTrue(progress.waitForNonExistence(timeout: 60))
      }
      XCTAssertFalse(failure.exists, failure.exists ? failure.label : "")
      XCTAssertTrue(welcome.waitForExistence(timeout: 20))
      // The erase goes on without a search that does not answer, and says so.
      let notice = app.alerts.firstMatch
      if notice.waitForExistence(timeout: 2) {
        XCTAssertTrue(
          notice.staticTexts.matching(NSPredicate(format: "label CONTAINS 'system search'")).firstMatch.exists)
        notice.buttons.firstMatch.tap()
      }
      let reset = XCTAttachment(screenshot: app.screenshot())
      reset.name = "Welcome after local reset"
      reset.lifetime = .keepAlways
      add(reset)
      app.buttons["setup.firstTask.skip"].tap()
      XCTAssertTrue(app.buttons["today.newTask"].waitForExistence(timeout: 8))
      XCTAssertFalse(app.textFields["today.firstTask.title"].firstMatch.exists)
    }
  #endif
}
