import XCTest

final class TaskPlanningTests: XCTestCase {
  @MainActor
  private func launchTasksHome() -> XCUIApplication {
    continueAfterFailure = false
    let app = XCUIApplication()
    app.launchArguments = [
      "-setupCompleted", "YES", "-lorvexSeedSampleData", "-lorvexOpenURL", "lorvex://tab/tasks",
      "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
    ]
    app.launch()
    XCTAssertTrue(app.buttons["mobileTasks.newList"].waitForExistence(timeout: 15), app.debugDescription)
    return app
  }

  @MainActor
  func testListOrderChangesRowsAndSurvivesRelaunch() {
    let app = launchTasksHome()
    let work = app.buttons.matching(
      NSPredicate(
        format: "identifier BEGINSWITH 'mobileTasks.list.' AND label BEGINSWITH 'Work'")
    ).firstMatch
    let menu = app.buttons["mobileTasks.list.actions"]
    func task(_ title: String) -> XCUIElement {
      app.descendants(matching: .any).matching(
        NSPredicate(
          format: "identifier BEGINSWITH 'mobile.task.row.' AND label CONTAINS %@", title)
      ).firstMatch
    }
    let dated = task("Submit the weekly timesheet")
    let undated = task("Book the offsite venue")
    func expectOrder(_ earlier: XCUIElement, _ later: XCUIElement) {
      let ordered = XCTNSPredicateExpectation(
        predicate: NSPredicate { _, _ in
          MainActor.assumeIsolated {
            earlier.exists && later.exists && earlier.frame.midY < later.frame.midY
          }
        }, object: nil)
      wait(for: [ordered], timeout: 8)
    }
    XCTAssertTrue(work.waitForExistence(timeout: 10))
    work.tap()
    expectOrder(dated, undated)
    attach(app, "List by date")
    menu.tap()
    let priority = app.buttons["Sort by Priority"]
    XCTAssertTrue(priority.waitForExistence(timeout: 5), app.debugDescription)
    attach(app, "List options")
    priority.tap()
    expectOrder(undated, dated)
    app.terminate()
    app.launch()
    XCTAssertTrue(work.waitForExistence(timeout: 12))
    work.tap()
    expectOrder(undated, dated)
    menu.tap()
    app.buttons["Sort by Date"].tap()
    expectOrder(dated, undated)
  }

  @MainActor
  func testWorkspaceLinksAndListHeaderBeforeInbox() {
    let app = launchTasksHome()
    let add = app.buttons["mobileTasks.newList"]
    let inbox = app.descendants(matching: .any).matching(identifier: "mobileTasks.list.inbox").firstMatch
    XCTAssertTrue(inbox.waitForExistence(timeout: 10))
    XCTAssertLessThanOrEqual(add.frame.maxY, inbox.frame.minY + 1)
    XCTAssertTrue(add.isHittable)
    XCTAssertGreaterThanOrEqual(add.frame.height, 44)
    let all = app.buttons["mobileTasks.collection.All"]
    let scheduled = app.buttons["mobileTasks.collection.Scheduled"]
    XCTAssertTrue(all.waitForExistence(timeout: 6), app.debugDescription)
    XCTAssertTrue(scheduled.exists)
    XCTAssertEqual(all.frame.midY, scheduled.frame.midY, accuracy: 1)
    XCTAssertEqual(all.frame.width, scheduled.frame.width, accuracy: 1)
    let loaded = app.buttons.matching(
      NSPredicate(
        format: "identifier == 'mobileTasks.collection.All' AND label MATCHES 'All, [0-9]+'")
    ).firstMatch
    XCTAssertTrue(loaded.waitForExistence(timeout: 8), all.label)
    add.tap()
    let cancel = app.buttons["mobileCreateList.cancel"]
    XCTAssertTrue(cancel.waitForExistence(timeout: 6), app.debugDescription)
    cancel.tap()
    XCTAssertTrue(add.waitForExistence(timeout: 6))
    let memory = app.buttons["mobileTasks.memory"]
    let habits = app.buttons["mobileTasks.habits"]
    for link in [habits, memory] {
      XCTAssertTrue(link.waitForExistence(timeout: 6))
      XCTAssertTrue(link.isHittable)
      XCTAssertGreaterThanOrEqual(link.frame.height, 44)
      XCTAssertLessThanOrEqual(link.frame.maxY, inbox.frame.minY)
    }
    XCTAssertFalse(habits.frame.intersects(memory.frame))
    memory.tap()
    XCTAssertTrue(app.navigationBars["Memory"].waitForExistence(timeout: 8), app.debugDescription)
  }

  @MainActor
  func testHabitsLinkOpensTheCatalog() {
    let app = launchTasksHome()
    let habits = app.buttons["mobileTasks.habits"]
    XCTAssertTrue(habits.waitForExistence(timeout: 6))
    habits.tap()
    XCTAssertTrue(app.buttons["mobileHabits.batch.toggle"].waitForExistence(timeout: 8))
  }

  @MainActor
  func testListVerticalScrollReachesHistory() {
    let app = launchTasksHome()
    let inbox = app.buttons["mobileTasks.list.inbox"]
    let history = app.buttons["mobileTasks.cancelled"]
    XCTAssertTrue(inbox.waitForExistence(timeout: 10))
    let original = inbox.frame.minY
    if !history.isHittable {
      app.swipeUp()
      XCTAssertTrue(history.waitForExistence(timeout: 6))
      XCTAssertTrue(!inbox.exists || inbox.frame.minY < original)
    }
    XCTAssertTrue(history.isHittable)
  }

  @MainActor
  func testListContextMenuOpensCaptureAndReturnsToCollections() {
    let app = launchTasksHome()
    let work = app.buttons.matching(
      NSPredicate(
        format: "identifier BEGINSWITH 'mobileTasks.list.' AND label BEGINSWITH 'Work'")
    ).firstMatch
    XCTAssertTrue(work.waitForExistence(timeout: 10), app.debugDescription)
    work.press(forDuration: 1)
    let capture = app.buttons.matching(
      NSPredicate(
        format: "identifier BEGINSWITH 'mobileTasks.capture.' OR label == 'Capture task'")
    ).firstMatch
    XCTAssertTrue(capture.waitForExistence(timeout: 6), app.debugDescription)
    capture.tap()
    let list = app.buttons["mobileCapture.list"]
    XCTAssertTrue(list.waitForExistence(timeout: 8))
    XCTAssertEqual(list.value as? String, "Work")
    app.buttons["mobileCapture.cancel"].tap()
    let all = app.buttons["mobileTasks.collection.All"]
    XCTAssertTrue(all.waitForExistence(timeout: 6))
    all.tap()
    XCTAssertTrue(app.navigationBars["All"].waitForExistence(timeout: 8))
  }

  @MainActor
  func testCaptureFromListRowStaysOnHomeAndSavesInThatList() {
    let app = launchTasksHome()
    let reading = app.descendants(matching: .any).matching(
      NSPredicate(
        format: "identifier BEGINSWITH 'mobileTasks.list.' AND label CONTAINS 'Reading'")
    ).firstMatch
    XCTAssertTrue(reading.waitForExistence(timeout: 12), app.debugDescription)
    reading.swipeRight()
    let capture = app.buttons.matching(
      NSPredicate(
        format: "identifier BEGINSWITH 'mobileTasks.capture.' OR label == 'Capture task'")
    ).firstMatch
    XCTAssertTrue(capture.waitForExistence(timeout: 6), app.debugDescription)
    attach(app, "List swipe")
    capture.tap()
    let list = app.buttons["mobileCapture.list"]
    XCTAssertTrue(list.waitForExistence(timeout: 8), app.debugDescription)
    XCTAssertEqual(list.value as? String, "Reading")
    attach(app, "List destination")
    let title = "Borrow a book " + String(UUID().uuidString.prefix(5))
    let field = app.descendants(matching: .any).matching(identifier: "mobileCapture.title").firstMatch
    field.tap()
    field.typeText(String(title))
    app.buttons["mobileCapture.confirm"].tap()
    XCTAssertTrue(app.buttons["capture.receipt.button"].waitForExistence(timeout: 10))
    XCTAssertTrue(app.buttons["mobileTasks.newList"].isHittable)
    let dismiss = app.buttons["capture.receipt.dismiss"]
    XCTAssertTrue(dismiss.isHittable)
    XCTAssertGreaterThanOrEqual(dismiss.frame.height, 44)
    XCTAssertGreaterThanOrEqual(dismiss.frame.width, 44)
    XCTAssertLessThan(dismiss.frame.maxY, app.buttons["Capture"].firstMatch.frame.minY)
    attach(app, "Saved from list")
    dismiss.tap()
    XCTAssertTrue(app.buttons["capture.receipt.button"].waitForNonExistence(timeout: 2))
    reading.tap()
    let task = app.descendants(matching: .any).matching(
      NSPredicate(
        format:
          "(identifier BEGINSWITH 'mobile.task.row.' OR identifier BEGINSWITH 'mobile.tasks.selectable.') AND label BEGINSWITH %@",
        title)
    ).firstMatch
    XCTAssertTrue(task.waitForExistence(timeout: 10), app.debugDescription)
    attach(app, "Reopened list")
  }

  @MainActor
  private func startTaskSearch(_ app: XCUIApplication) -> XCUIElement {
    let field = app.searchFields.firstMatch
    // iOS 18 keeps the field under the title instead of behind a button.
    guard !field.exists else {
      field.tap()
      return field
    }
    let search = app.navigationBars.buttons.matching(NSPredicate(format: "label CONTAINS[c] %@", "search")).firstMatch
    XCTAssertTrue(search.waitForExistence(timeout: 8))
    search.tap()
    XCTAssertTrue(field.waitForExistence(timeout: 8))
    return field
  }

  @MainActor
  func testHomeSearchOpensAnEmptyListAndShowsBothKindsOfResult() {
    let app = launchTasksHome()
    let field = startTaskSearch(app)
    field.typeText("read")
    let reading = app.buttons.matching(
      NSPredicate(
        format: "identifier BEGINSWITH 'mobileTasks.search.list.' AND label CONTAINS 'Reading'")
    ).firstMatch
    let task = app.descendants(matching: .any).matching(
      NSPredicate(
        format: "identifier BEGINSWITH 'mobile.task.row.' AND label BEGINSWITH 'Read the GRPO'")
    ).firstMatch
    XCTAssertTrue(task.waitForExistence(timeout: 8))
    attach(app, "Tasks and lists")
    XCTAssertTrue(reading.isHittable)
    XCTAssertLessThan(reading.frame.maxY, task.frame.minY)
    field.typeText("ing")
    XCTAssertTrue(task.waitForNonExistence(timeout: 5))
    XCTAssertTrue(reading.isHittable)
    reading.tap()
    XCTAssertTrue(app.navigationBars["Reading"].waitForExistence(timeout: 8))
    XCTAssertTrue(app.buttons["mobileTasks.list.actions"].exists)
    app.navigationBars["Reading"].backButton.tap()
    XCTAssertTrue(reading.waitForExistence(timeout: 5))
    attach(app, "Returned to search")
    XCTAssertEqual(field.value as? String, "reading")
    XCTAssertTrue(reading.isHittable)
  }

  @MainActor
  func testHomeSearchCanExpandAndCollapseListMatches() {
    let app = launchTasksHome()
    let field = startTaskSearch(app)
    // Personal and Reading match by name, Work by its "Day job" description.
    field.typeText("a")
    let more = app.buttons["mobileTasks.search.moreLists"]
    XCTAssertTrue(more.waitForExistence(timeout: 10))
    let lists = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'mobileTasks.search.list.'"))
    XCTAssertEqual(lists.count, 2)
    more.tap()
    XCTAssertGreaterThan(lists.count, 2)
    attach(app, "Expanded lists")
    more.tap()
    XCTAssertEqual(lists.count, 2)
  }

  @MainActor
  func testHomeSearchReadsEachTagOnceAfterChangingQuery() {
    let app = launchTasksHome()
    let field = startTaskSearch(app)
    func checkResult(_ title: String, tag: String) {
      field.typeText(tag)
      let result = app.descendants(matching: .any).matching(
        NSPredicate(
          format: "identifier BEGINSWITH 'mobile.task.row.' AND label BEGINSWITH %@", title)
      ).firstMatch
      XCTAssertTrue(result.waitForExistence(timeout: 8))
      XCTAssertTrue(result.label.contains("#" + tag))
      XCTAssertEqual(result.label.components(separatedBy: tag).count, 2)
      attach(app, "Tag match " + tag)
    }
    checkResult("Reply to the investor", tag: "urgent")
    field.buttons.firstMatch.tap()
    checkResult("Refactor the sync", tag: "engineering")
  }

  @MainActor
  func testBroadenSearchFindsACompletedTaskWithoutRetyping() {
    let app = launchTasksHome()
    app.buttons["mobileTasks.collection.All"].tap()
    XCTAssertTrue(app.buttons["mobileTasks.batch.toggle"].waitForExistence(timeout: 8))
    let field = startTaskSearch(app)
    field.typeText("dentist")
    let broaden = app.buttons["mobileTasks.search.broaden"]
    XCTAssertTrue(broaden.waitForExistence(timeout: 8), app.debugDescription)
    XCTAssertTrue(broaden.isHittable)
    attach(app, "Scoped miss")
    broaden.tap()
    let result = app.buttons.matching(
      NSPredicate(format: "identifier BEGINSWITH 'mobile.task.row.' AND label CONTAINS 'dentist'")
    ).firstMatch
    XCTAssertTrue(result.waitForExistence(timeout: 8), app.debugDescription)
    XCTAssertTrue(result.label.contains("Inbox"))
    attach(app, "Broader matches")
    XCTAssertEqual(app.searchFields.firstMatch.value as? String, "dentist")
    XCTAssertTrue(result.isHittable)
    result.tap()
    XCTAssertTrue(app.staticTexts["Book the dentist appointment"].waitForExistence(timeout: 8))
    app.navigationBars["Task"].backButton.tap()
    XCTAssertTrue(result.waitForExistence(timeout: 8))
    XCTAssertEqual(app.searchFields.firstMatch.value as? String, "dentist")
    app.searchFields.firstMatch.buttons.firstMatch.tap()
    XCTAssertTrue(app.buttons["mobileTasks.collection.All"].waitForExistence(timeout: 8))
  }

  @MainActor
  func testSearchOutsideInboxShowsOwningList() {
    let app = launchTasksHome()
    app.buttons["mobileTasks.list.inbox"].tap()
    XCTAssertTrue(app.buttons["mobileTasks.list.actions"].waitForExistence(timeout: 8))
    startTaskSearch(app).typeText("timesheet")
    let broaden = app.buttons["mobileTasks.search.broaden"]
    XCTAssertTrue(broaden.waitForExistence(timeout: 8))
    attach(app, "Inbox miss")
    broaden.tap()
    let match = app.buttons.matching(
      NSPredicate(format: "identifier BEGINSWITH 'mobile.task.row.' AND label CONTAINS 'timesheet'")
    ).firstMatch
    XCTAssertTrue(match.waitForExistence(timeout: 8))
    XCTAssertTrue(match.label.contains("Work"), match.label)
    attach(app, "Work match")
  }

  @MainActor
  func testHomeSearchIncludesDoneTasks() {
    let app = launchTasksHome()
    let field = startTaskSearch(app)
    field.typeText("dentist")
    let done = app.descendants(matching: .any).matching(
      NSPredicate(
        format: "identifier BEGINSWITH 'mobile.task.row.' AND label CONTAINS 'dentist'")
    ).firstMatch
    XCTAssertTrue(done.waitForExistence(timeout: 8))
    attach(app, "Completed result")
    done.tap()
    XCTAssertTrue(app.navigationBars["Task"].waitForExistence(timeout: 6))
    XCTAssertTrue(app.staticTexts["Book the dentist appointment"].waitForExistence(timeout: 6))
  }

  @MainActor
  func testWideTaskTitleAndBatchSelectionAtLargestTextSize() {
    continueAfterFailure = false
    let app = XCUIApplication()
    app.launchArguments = [
      "-setupCompleted", "YES", "-lorvexSeedSampleData", "-lorvexSeedStressData",
      "-lorvexOpenURL", "lorvex://taskscope/all", "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
      "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL",
    ]
    app.launch()
    // The seeded store may already contain the regular day from a previous
    // test. Follow the first task by ID through both row presentations.
    let prefix = "mobile.task.row."
    let row = app.descendants(matching: .any).matching(
      NSPredicate(
        format: "identifier BEGINSWITH %@", prefix)
    ).firstMatch
    XCTAssertTrue(row.waitForExistence(timeout: 15))
    let id = String(row.identifier.dropFirst(prefix.count))
    let circle = app.buttons["mobile.task.complete." + id]
    XCTAssertTrue(circle.isHittable)
    attach(app, "Largest task title")
    // The checkbox and the link must be separate even at the largest size.
    XCTAssertLessThanOrEqual(circle.frame.maxX, row.frame.minX)
    XCTAssertGreaterThanOrEqual(row.frame.width, app.frame.width * 0.67)
    XCTAssertGreaterThanOrEqual(circle.frame.width, 44)
    XCTAssertGreaterThanOrEqual(circle.frame.height, 44)
    XCTAssertLessThanOrEqual(circle.frame.width, 56)
    let select = app.buttons["mobileTasks.batch.toggle"]
    select.tap()
    let choice = app.descendants(matching: .any).matching(identifier: "mobile.tasks.selectable." + id).firstMatch
    XCTAssertTrue(choice.waitForExistence(timeout: 6))
    choice.tap()
    XCTAssertTrue(choice.isSelected)
    let complete = app.buttons["mobileTasks.batch.complete"]
    let deferButton = app.buttons["mobileTasks.batch.defer"]
    let reopen = app.buttons["mobileTasks.batch.reopen"]
    let move = app.buttons["mobileTasks.batch.list"]
    XCTAssertTrue(complete.waitForExistence(timeout: 5), app.debugDescription)
    for button in [complete, deferButton, reopen, move] {
      XCTAssertGreaterThanOrEqual(button.frame.height, 44)
      XCTAssertFalse(button.label.isEmpty)
    }
    XCTAssertTrue(complete.isEnabled && deferButton.isEnabled && move.isEnabled)
    XCTAssertFalse(reopen.isEnabled)
    XCTAssertEqual(deferButton.label, "Defer to Tomorrow")
    XCTAssertLessThanOrEqual(complete.frame.maxY, reopen.frame.minY)
    XCTAssertLessThanOrEqual(deferButton.frame.maxY, move.frame.minY)
    XCTAssertLessThanOrEqual(move.frame.maxY - complete.frame.minY, app.frame.height * 0.24)
    attach(app, "Selected task at largest text size")
    select.tap()
    XCTAssertTrue(row.waitForExistence(timeout: 6))
    XCTAssertEqual(row.identifier, prefix + id)
    row.tap()
    XCTAssertTrue(app.navigationBars["Task"].waitForExistence(timeout: 8))
  }

  @MainActor
  func testClearSaveConfirmationOverAllTasksAtLargeType() {
    continueAfterFailure = false
    let app = XCUIApplication()
    app.launchArguments = [
      "-setupCompleted", "YES", "-lorvexSeedSampleData", "-lorvexSeedStressData",
      "-lorvexOpenURL", "lorvex://taskscope/all", "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
      "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL",
    ]
    app.launch()
    let toolbar = app.navigationBars["All"]
    XCTAssertTrue(toolbar.waitForExistence(timeout: 15))
    app.buttons["Capture"].firstMatch.tap()
    let field = app.descendants(matching: .any).matching(identifier: "mobileCapture.title").firstMatch
    XCTAssertTrue(field.waitForExistence(timeout: 10))
    field.tap()
    field.typeText("Check the illustrations in the paperback")
    app.buttons["mobileCapture.confirm"].tap()
    let open = app.buttons["capture.receipt.button"]
    XCTAssertTrue(open.waitForExistence(timeout: 10))
    let dismiss = app.buttons["capture.receipt.dismiss"]
    XCTAssertTrue(open.isHittable && dismiss.isHittable)
    XCTAssertLessThanOrEqual(open.frame.maxX, dismiss.frame.minX)
    XCTAssertLessThan(open.frame.maxY, app.buttons["Capture"].firstMatch.frame.minY)
    let first = app.descendants(matching: .any).matching(
      NSPredicate(format: "identifier BEGINSWITH 'mobile.task.row.'")
    ).firstMatch
    let y = first.frame.midY
    attach(app, "All tasks with large save confirmation")
    open.swipeDown()
    XCTAssertTrue(open.waitForNonExistence(timeout: 2))
    XCTAssertTrue(toolbar.isHittable)
    XCTAssertEqual(first.frame.midY, y, accuracy: 1)
    attach(app, "All tasks after dismissing")
  }

  @MainActor
  func testChangingSearchDoesNotLeaveHiddenTasksSelected() {
    let app = launchTasksHome()
    app.buttons["mobileTasks.collection.All"].tap()
    let select = app.buttons["mobileTasks.batch.toggle"]
    XCTAssertTrue(select.waitForExistence(timeout: 8))
    select.tap()
    let row = app.descendants(matching: .any).matching(
      NSPredicate(
        format: "identifier BEGINSWITH 'mobile.tasks.selectable.'")
    ).firstMatch
    XCTAssertTrue(row.waitForExistence(timeout: 8))
    row.tap()
    let complete = app.buttons["mobileTasks.batch.complete"]
    XCTAssertTrue(complete.isEnabled)
    let field = startTaskSearch(app)
    field.typeText("nomatchxyz")
    XCTAssertTrue(row.waitForNonExistence(timeout: 6))
    attach(app, "Unmatched search in a populated collection")
    XCTAssertFalse(app.buttons["mobileTasks.search.broaden"].exists)
    XCTAssertFalse(complete.isEnabled)
    XCTAssertFalse(app.buttons["mobileTasks.batch.defer"].isEnabled)
    XCTAssertFalse(app.buttons["mobileTasks.batch.list"].isEnabled)
    XCTAssertTrue(app.staticTexts["No Results for “nomatchxyz”"].waitForExistence(timeout: 5))
    XCTAssertFalse(app.staticTexts["Select a Task"].exists)
    XCTAssertFalse(app.staticTexts["No Open Tasks"].exists)
    field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 10))
    XCTAssertTrue(row.waitForExistence(timeout: 6))
    XCTAssertFalse(row.isSelected || complete.isEnabled)
  }

  @MainActor
  func testAllTasksHasAVisibleSearchControl() {
    continueAfterFailure = false
    let app = XCUIApplication()
    app.launchArguments = [
      "-setupCompleted", "YES", "-lorvexSeedSampleData", "-lorvexOpenURL", "lorvex://taskscope/all",
      "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
    ]
    app.launch()
    let toolbar = app.navigationBars["All"]
    XCTAssertTrue(toolbar.waitForExistence(timeout: 12), app.debugDescription)
    let field = startTaskSearch(app)
    field.typeText("sync layer")
    let result = app.descendants(matching: .any).matching(
      NSPredicate(
        format:
          "(identifier BEGINSWITH 'mobile.task.row.' OR identifier BEGINSWITH 'mobile.tasks.selectable.') AND label BEGINSWITH %@",
        "Refactor the sync layer")
    ).firstMatch
    XCTAssertTrue(result.waitForExistence(timeout: 8))
    attach(app, "A match inside All")
    let unrelated = app.staticTexts["Buy groceries for the week"]
    XCTAssertTrue(unrelated.waitForNonExistence(timeout: 8))
  }

  @MainActor
  func testSomedayTaskKeepsItsNavigationTitleAndFullStatusAction() {
    continueAfterFailure = false
    let app = XCUIApplication()
    app.launchArguments = [
      "-setupCompleted", "YES", "-lorvexSeedSampleData", "-lorvexOpenURL", "lorvex://taskscope/someday",
      "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
    ]
    app.launch()
    let row = app.descendants(matching: .any).matching(
      NSPredicate(
        format:
          "(identifier BEGINSWITH 'mobile.task.row.' OR identifier BEGINSWITH 'mobile.tasks.selectable.') AND label BEGINSWITH %@",
        "Plan the spring offsite")
    ).firstMatch
    XCTAssertTrue(row.waitForExistence(timeout: 12))
    row.tap()

    let bar = app.navigationBars["Task"]
    XCTAssertTrue(bar.waitForExistence(timeout: 8))
    XCTAssertTrue(bar.staticTexts["Task"].exists)
    let action = app.buttons["task.detail.moveToOpen"]
    XCTAssertTrue(action.isHittable)
    XCTAssertEqual(action.label, "Move to Open")
    XCTAssertGreaterThan(action.frame.minY, bar.frame.maxY)
  }

  @MainActor
  func testPlanAnInboxTaskAndKeepItsDeadline() throws {
    continueAfterFailure = false
    let app = XCUIApplication()
    app.launchArguments = ["-setupCompleted", "YES", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
    app.launch()
    let title = "Reserve a reading room " + UUID().uuidString.prefix(6)
    XCTAssertTrue(app.navigationBars["Today"].waitForExistence(timeout: 15))
    app.buttons["Capture"].firstMatch.tap()
    let field = app.descendants(matching: .any).matching(identifier: "mobileCapture.title").firstMatch
    XCTAssertTrue(field.waitForExistence(timeout: 10))
    // Typing from the app exercises the sheet’s initial title focus. A slow
    // machine drops the first letter until the keyboard is up.
    _ = app.keyboards.firstMatch.waitForExistence(timeout: 10)
    app.typeText(title)
    XCTAssertEqual(field.value as? String, String(title))
    app.buttons["mobileCapture.confirm"].tap()
    let open = app.buttons["capture.receipt.button"]
    XCTAssertTrue(open.waitForExistence(timeout: 10))
    attach(app, "Capture saved with Open action")
    open.tap()

    let when = app.buttons["task.detail.row.doOn"]
    let due = app.buttons["task.detail.row.due"]
    XCTAssertTrue(when.waitForExistence(timeout: 10))
    app.buttons["task.detail.add"].tap()
    app.buttons["Due"].tap()
    app.buttons["task.field.day.1"].tap()
    app.buttons["task.field.done"].tap()
    XCTAssertTrue(due.waitForExistence(timeout: 10))
    let deadline = due.label
    XCTAssertTrue(deadline.localizedCaseInsensitiveContains("tomorrow"), deadline)

    // Reopen the saved task from its own list, as when triaging an Inbox.
    app.terminate()
    app.launchArguments += ["-lorvexOpenURL", "lorvex://list/inbox"]
    app.launch()
    let inbox = app.navigationBars["Inbox"]
    XCTAssertTrue(inbox.waitForExistence(timeout: 15))
    let row = app.descendants(matching: .any).matching(
      NSPredicate(
        format:
          "(identifier BEGINSWITH 'mobile.task.row.' OR identifier BEGINSWITH 'mobile.tasks.selectable.') AND label BEGINSWITH %@",
        title)
    ).firstMatch
    openInboxRow(row, in: app)
    XCTAssertTrue(when.waitForExistence(timeout: 10))
    XCTAssertTrue(when.label.localizedCaseInsensitiveContains("set date"), when.label)
    XCTAssertFalse(app.buttons["task.detail.delete"].exists)
    attach(app, "Inbox task before planning")
    when.tap()
    app.buttons["task.field.day.0"].tap()
    app.buttons["task.field.done"].tap()
    XCTAssertTrue(when.waitForExistence(timeout: 10))
    XCTAssertTrue(when.label.localizedCaseInsensitiveContains("today"), when.label)
    XCTAssertEqual(due.label, deadline)
    attach(app, "Planned task with its deadline")

    app.buttons["task.detail.more"].tap()
    XCTAssertTrue(app.buttons["task.detail.cancel"].exists)
    app.buttons["task.detail.delete"].tap()
    XCTAssertTrue(app.buttons["Delete Permanently"].waitForExistence(timeout: 5))
    let dismiss = app.otherElements["PopoverDismissRegion"]
    if dismiss.exists {
      // A native popover closes with a tap outside its bounds.
      dismiss.coordinate(withNormalizedOffset: CGVector(dx: 0.09, dy: 0.68)).tap()
    } else {
      app.buttons["Cancel"].tap()
    }
    XCTAssertTrue(app.buttons["Delete Permanently"].waitForNonExistence(timeout: 5))
    if app.navigationBars["Task"].exists {
      app.navigationBars["Task"].backButton.tap()
    }
    XCTAssertTrue(inbox.waitForExistence(timeout: 10))
    XCTAssertTrue(row.isHittable)
    app.terminate()
    app.launch()
    openInboxRow(row, in: app)
    XCTAssertTrue(when.waitForExistence(timeout: 10))
    XCTAssertTrue(when.label.localizedCaseInsensitiveContains("today"), when.label)
    XCTAssertEqual(due.label, deadline)
  }

  @MainActor
  func testPickClearAndSaveACaptureDay() {
    continueAfterFailure = false
    let app = XCUIApplication()
    app.launchArguments = ["-setupCompleted", "YES", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
    app.launch()
    let capture = app.buttons["Capture"].firstMatch
    XCTAssertTrue(capture.waitForExistence(timeout: 15))
    capture.tap()
    let field = app.descendants(matching: .any).matching(identifier: "mobileCapture.title").firstMatch
    XCTAssertTrue(field.waitForExistence(timeout: 10))
    app.typeText("Find the paperback")
    let day = app.buttons["mobileCapture.day"]
    XCTAssertTrue(day.isHittable)
    for choice in ["1", "clear", "1"] {
      day.tap()
      let action = app.buttons["mobileCapture.day." + choice]
      XCTAssertTrue(action.waitForExistence(timeout: 8), app.debugDescription)
      if choice == "clear" { attach(app, "Selected day") }
      action.tap()
      XCTAssertTrue(action.waitForNonExistence(timeout: 8))
      XCTAssertEqual(day.value as? String, choice == "clear" ? "No Date" : "Tomorrow")
    }
    XCTAssertEqual(field.value as? String, "Find the paperback")
    attach(app, "Planned capture")
    app.buttons["mobileCapture.confirm"].tap()
    let open = app.buttons["capture.receipt.button"]
    XCTAssertTrue(open.waitForExistence(timeout: 10))
    let confirmation = app.staticTexts.matching(
      NSPredicate(format: "label CONTAINS 'Tomorrow' AND label CONTAINS 'Inbox'")
    ).firstMatch
    XCTAssertTrue(confirmation.waitForExistence(timeout: 4), app.debugDescription)
    attach(app, "Confirmed plan")
    open.tap()
    let when = app.buttons["task.detail.row.doOn"]
    XCTAssertTrue(when.waitForExistence(timeout: 10))
    XCTAssertTrue(when.label.localizedCaseInsensitiveContains("tomorrow"), when.label)
  }

  @MainActor
  func testRecognizingAListDoesNotMoveTheCaptureTitle() {
    let app = launchTasksHome()
    app.buttons["Capture"].firstMatch.tap()
    let field = app.descendants(matching: .any).matching(identifier: "mobileCapture.title").firstMatch
    XCTAssertTrue(field.waitForExistence(timeout: 10))
    app.typeText("Read")
    let list = app.buttons["mobileCapture.list"]
    XCTAssertTrue(list.waitForExistence(timeout: 6))
    let top = field.frame.minY
    // The sample data loader skips nonempty stores. Inbox still exists
    // when a previous test has already saved a task without sample data.
    app.typeText(" #Inbox")
    XCTAssertTrue(list.isHittable)
    XCTAssertEqual(top, field.frame.minY, accuracy: 2)
    app.typeText(" tomorrow")
    XCTAssertEqual(app.buttons["mobileCapture.day"].value as? String, "Tomorrow")
    XCTAssertEqual(top, field.frame.minY, accuracy: 2)
    XCTAssertEqual(field.value as? String, "Read #Inbox tomorrow")
    attach(app, "Typed details")
    XCTAssertTrue(app.staticTexts["Adds “Read”"].exists)
    let literal = app.switches["capture.keepOriginalTitle"]
    XCTAssertTrue(literal.waitForExistence(timeout: 5))
    literal.tap()
    XCTAssertTrue(list.waitForExistence(timeout: 6))
    XCTAssertTrue(app.buttons["mobileCapture.day"].exists)
    XCTAssertEqual(field.value as? String, "Read #Inbox tomorrow")
    XCTAssertEqual(top, field.frame.minY, accuracy: 2)
    // The whole label remains a target, including its trailing edge.
    literal.coordinate(withNormalizedOffset: CGVector(dx: 0.88, dy: 0.5)).tap()
    XCTAssertTrue(list.isHittable)
    XCTAssertEqual(app.buttons["mobileCapture.day"].value as? String, "Tomorrow")
    XCTAssertEqual(field.value as? String, "Read #Inbox tomorrow")
    let day = app.buttons["mobileCapture.day"]
    day.tap()
    let today = app.buttons["mobileCapture.day.0"]
    XCTAssertTrue(today.waitForExistence(timeout: 8))
    today.tap()
    XCTAssertTrue(today.waitForNonExistence(timeout: 8))
    XCTAssertEqual(day.value as? String, "Today")
    XCTAssertEqual(field.value as? String, "Read #Inbox tomorrow")
    attach(app, "Corrected date")
    app.buttons["mobileCapture.confirm"].tap()
    let open = app.buttons["capture.receipt.button"]
    XCTAssertTrue(open.waitForExistence(timeout: 10))
    open.tap()
    let when = app.buttons["task.detail.row.doOn"]
    XCTAssertTrue(when.waitForExistence(timeout: 10))
    XCTAssertTrue(when.label.localizedCaseInsensitiveContains("today"), when.label)
  }

  @MainActor
  func testCapturePreviewCanBeCheckedWithoutChangingTheSentence() {
    let app = launchTasksHome()
    app.buttons["Capture"].firstMatch.tap()
    let title = app.descendants(matching: .any).matching(identifier: "mobileCapture.title").firstMatch
    XCTAssertTrue(title.waitForExistence(timeout: 10))
    let sentence = "Read tomorrow 20 min"
    app.typeText(sentence)
    let intro = app.buttons["Continue"].firstMatch
    if intro.exists, intro.isHittable { intro.tap() }
    let saved = app.staticTexts["Adds “Read”"]
    XCTAssertTrue(saved.waitForExistence(timeout: 5), app.debugDescription)
    XCTAssertTrue(app.staticTexts["20 min"].exists)
    XCTAssertEqual(title.value as? String, sentence)
    let preview = app.buttons["mobileCapture.preview"].firstMatch
    XCTAssertFalse(preview.exists)
    attach(app, "Recognized sentence")
    let literal = app.switches["capture.keepOriginalTitle"]
    let notes = app.descendants(matching: .any).matching(identifier: "mobileCapture.notes").firstMatch
    XCTAssertTrue(literal.isHittable)
    XCTAssertTrue(notes.exists)
    XCTAssertLessThan(saved.frame.maxY, literal.frame.minY)
    XCTAssertLessThan(literal.frame.maxY, notes.frame.minY)
    literal.tap()
    XCTAssertTrue(saved.waitForNonExistence(timeout: 5))
    XCTAssertFalse(app.staticTexts["20 min"].exists)
    XCTAssertEqual(title.value as? String, sentence)
    literal.tap()
    XCTAssertTrue(saved.waitForExistence(timeout: 5))
    app.typeText("\nCall every Wednesday")
    XCTAssertTrue(preview.waitForExistence(timeout: 5))
    XCTAssertFalse(saved.exists)
    attach(app, "Batch summary")
    preview.tap()
    let second = app.descendants(matching: .any).matching(
      NSPredicate(format: "label CONTAINS %@ AND label CONTAINS %@", "Call", "Inbox")
    ).firstMatch
    XCTAssertTrue(second.waitForExistence(timeout: 5), app.debugDescription)
    XCTAssertTrue(second.label.contains("Wed"), second.label)
    XCTAssertEqual(title.value as? String, sentence + "\nCall every Wednesday")
    attach(app, "Batch preview")
  }

  @MainActor
  func testCaptureCancelProtectsTheDraftAndCanDiscardIt() {
    continueAfterFailure = false
    let app = XCUIApplication()
    app.launchArguments = ["-setupCompleted", "YES", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
    app.launch()
    let capture = app.buttons["Capture"].firstMatch
    XCTAssertTrue(capture.waitForExistence(timeout: 15))
    capture.tap()
    let title = app.descendants(matching: .any).matching(identifier: "mobileCapture.title").firstMatch
    let notes = app.descendants(matching: .any).matching(identifier: "mobileCapture.notes").firstMatch
    XCTAssertTrue(title.waitForExistence(timeout: 10))
    app.typeText("Read the guide")
    notes.tap()
    app.typeText("Bring a pencil")
    XCTAssertEqual(title.value as? String, "Read the guide")
    XCTAssertEqual(notes.value as? String, "Bring a pencil")
    app.buttons["mobileCapture.cancel"].tap()
    let confirmation = app.alerts["Discard unsaved changes?"]
    XCTAssertTrue(confirmation.waitForExistence(timeout: 5))
    confirmation.buttons["Keep Editing"].tap()
    XCTAssertEqual(title.value as? String, "Read the guide")
    XCTAssertEqual(notes.value as? String, "Bring a pencil")
    app.buttons["mobileCapture.cancel"].tap()
    confirmation.buttons["Discard"].tap()
    XCTAssertTrue(title.waitForNonExistence(timeout: 5))
    capture.tap()
    XCTAssertTrue(title.waitForExistence(timeout: 10))
    XCTAssertNotEqual(title.value as? String, "Read the guide")
    XCTAssertNotEqual(notes.value as? String, "Bring a pencil")
    XCTAssertFalse(app.buttons["mobileCapture.confirm"].isEnabled)
  }

  @MainActor
  func testSavedTasksWithTheSameTitleKeepTheirOwnTimes() {
    continueAfterFailure = false
    let app = XCUIApplication()
    app.launchArguments = ["-setupCompleted", "YES", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
    app.launch()
    let capture = app.buttons["Capture"].firstMatch
    XCTAssertTrue(capture.waitForExistence(timeout: 15))
    capture.tap()
    let field = app.descendants(matching: .any).matching(identifier: "mobileCapture.title").firstMatch
    XCTAssertTrue(field.waitForExistence(timeout: 10))
    app.typeText("Studio session today at 9:15am for 30 min\nStudio session tomorrow at 2:30pm for 45 min")
    app.buttons["mobileCapture.confirm"].tap()
    let open = app.buttons["capture.receipt.button"]
    XCTAssertTrue(open.waitForExistence(timeout: 10))
    open.tap()
    XCTAssertTrue(app.navigationBars["Saved tasks"].waitForExistence(timeout: 10))
    let rows = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Studio session'"))
    XCTAssertTrue(rows.element(boundBy: 1).waitForExistence(timeout: 5), app.debugDescription)
    attach(app, "Two studio sessions")
    let first = rows.element(boundBy: 0)
    let second = rows.element(boundBy: 1)
    XCTAssertTrue(first.label.contains("Today") && first.label.contains("9:15"), first.label)
    XCTAssertTrue(second.label.contains("Tomorrow") && second.label.contains("2:30"), second.label)
    XCTAssertTrue(first.label.contains("Inbox") && second.label.contains("Inbox"))
    second.tap()
    let when = app.buttons["task.detail.row.doOn"]
    XCTAssertTrue(when.waitForExistence(timeout: 8))
    XCTAssertTrue(when.label.contains("Tomorrow") && when.label.contains("2:30"), when.label)
    when.tap()
    app.buttons["task.field.day.0"].tap()
    app.buttons["task.field.done"].tap()
    XCTAssertTrue(when.waitForExistence(timeout: 8))
    XCTAssertTrue(when.label.contains("Today"), when.label)
    app.navigationBars.firstMatch.backButton.tap()
    XCTAssertTrue(app.navigationBars["Saved tasks"].waitForExistence(timeout: 5))
    XCTAssertTrue(second.label.contains("Today") && second.label.contains("2:30"), second.label)
    XCTAssertTrue(first.label.contains("9:15"), first.label)
    attach(app, "Sessions after editing")
  }

  @MainActor
  func testSaveOneTaskPerLineFromTheKeyboard() {
    continueAfterFailure = false
    let app = XCUIApplication()
    app.launchArguments = ["-setupCompleted", "YES", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
    app.launch()
    let capture = app.buttons["Capture"].firstMatch
    XCTAssertTrue(capture.waitForExistence(timeout: 15))
    capture.tap()
    let field = app.descendants(matching: .any).matching(identifier: "mobileCapture.title").firstMatch
    XCTAssertTrue(field.waitForExistence(timeout: 10))
    let first = "Pack the notebook"
    let second = "Call the library"
    _ = app.keyboards.firstMatch.waitForExistence(timeout: 10)
    app.typeText(first)
    // A fresh simulator can show the system's slide-to-type introduction
    // over the keyboard while the Return key already exists underneath.
    let keyboardContinue = app.buttons["Continue"].firstMatch
    if keyboardContinue.exists, keyboardContinue.isHittable { keyboardContinue.tap() }
    let newline = app.keyboards.buttons.matching(
      NSPredicate(format: "label ==[c] 'return' OR label ==[c] 'next'")
    ).firstMatch
    XCTAssertTrue(newline.waitForExistence(timeout: 5))
    XCTAssertTrue(newline.isHittable)
    newline.tap()
    app.typeText(second)
    XCTAssertEqual(field.value as? String, first + "\n" + second)
    app.buttons["mobileCapture.confirm"].tap()
    let open = app.buttons["capture.receipt.button"]
    XCTAssertTrue(open.waitForExistence(timeout: 10))
    open.tap()
    XCTAssertTrue(app.navigationBars["Saved tasks"].waitForExistence(timeout: 10))
    let bar = app.navigationBars["Saved tasks"]
    let firstRow = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", first)).firstMatch
    XCTAssertGreaterThanOrEqual(firstRow.frame.minY, bar.frame.maxY)
    for title in [second, first] {
      let row = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", title)).firstMatch
      XCTAssertTrue(row.waitForExistence(timeout: 5), title)
      XCTAssertTrue(row.isHittable, title)
      row.tap()
      let heading = app.staticTexts[title].firstMatch
      XCTAssertTrue(heading.waitForExistence(timeout: 5), title)
      XCTAssertGreaterThanOrEqual(heading.frame.minY, app.navigationBars["Task"].frame.maxY)
      app.navigationBars.firstMatch.backButton.tap()
      XCTAssertTrue(app.navigationBars["Saved tasks"].waitForExistence(timeout: 5))
    }
  }

  @MainActor
  func testCancelWhileWritingTaskNotesCanResumeOrDiscard() {
    continueAfterFailure = false
    let app = XCUIApplication()
    app.launchArguments = [
      "-setupCompleted", "YES", "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
      "-lorvexSeedSampleData", "-lorvexOpenURL",
      "lorvex://findtask/Reply%20to%20the%20investor%20update%20email/edit",
    ]
    app.launch()
    let notes = app.textViews["Notes"].firstMatch
    XCTAssertTrue(notes.waitForExistence(timeout: 20))
    let original = notes.value as? String
    notes.tap()
    app.typeText("Keep the project history")
    let edited = notes.value as? String
    XCTAssertTrue(edited?.contains("Keep the project history") == true)
    app.buttons["Cancel"].tap()
    let alert = app.alerts["Discard unsaved changes?"]
    XCTAssertTrue(alert.waitForExistence(timeout: 5))
    attach(app, "Cancel while writing task notes")
    alert.buttons["Keep Editing"].tap()
    XCTAssertTrue(alert.waitForNonExistence(timeout: 5))
    XCTAssertEqual(notes.value as? String, edited)
    app.buttons["Cancel"].tap()
    alert.buttons["Discard"].tap()
    XCTAssertTrue(notes.waitForNonExistence(timeout: 5))
    let edit = app.buttons["Edit"]
    XCTAssertTrue(edit.waitForExistence(timeout: 5))
    edit.tap()
    XCTAssertTrue(notes.waitForExistence(timeout: 5))
    XCTAssertEqual(notes.value as? String, original)
    app.buttons["Cancel"].tap()
    XCTAssertTrue(notes.waitForNonExistence(timeout: 5))
  }

  @MainActor
  func testPriorityChipsSaveAndCancelIndependently() {
    continueAfterFailure = false
    let app = XCUIApplication()
    app.launchArguments = ["-setupCompleted", "YES", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
    app.launch()
    app.buttons["Capture"].firstMatch.tap()
    let title = app.descendants(matching: .any).matching(identifier: "mobileCapture.title").firstMatch
    XCTAssertTrue(title.waitForExistence(timeout: 10))
    title.tap()
    title.typeText("Review the field notes")
    app.buttons["mobileCapture.confirm"].tap()
    let open = app.buttons["capture.receipt.button"]
    XCTAssertTrue(open.waitForExistence(timeout: 10))
    open.tap()
    let edit = app.buttons["Edit"]
    XCTAssertTrue(edit.waitForExistence(timeout: 10))
    edit.tap()

    let high = app.buttons["task.edit.priority.P1"]
    let low = app.buttons["task.edit.priority.P3"]
    XCTAssertTrue(high.waitForExistence(timeout: 10))
    high.tap()
    XCTAssertTrue(high.isSelected)
    attach(app, "High priority selected in Edit Task")
    app.buttons["Save"].tap()
    XCTAssertTrue(high.waitForNonExistence(timeout: 10))
    edit.tap()
    XCTAssertTrue(high.waitForExistence(timeout: 10))
    XCTAssertTrue(high.isSelected)
    low.tap()
    XCTAssertTrue(low.isSelected)
    app.buttons["Cancel"].tap()
    XCTAssertTrue(low.waitForNonExistence(timeout: 10))
    edit.tap()
    XCTAssertTrue(high.waitForExistence(timeout: 10))
    XCTAssertTrue(high.isSelected)
  }

  @MainActor
  func testDueDateFieldSavesTheSelectedDay() {
    continueAfterFailure = false
    let app = XCUIApplication()
    // The first Today task can change after another test adds a task.
    // Start with an existing deadline and a separate planned day.
    app.launchArguments = [
      "-setupCompleted", "YES", "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
      "-lorvexSeedSampleData", "-lorvexOpenURL",
      "lorvex://findtask/Reply%20to%20the%20investor%20update%20email/edit",
    ]
    app.launch()
    let field = app.buttons["task.edit.dueDate.picker"]
    XCTAssertTrue(app.buttons["Save"].waitForExistence(timeout: 15))
    for _ in 0..<4 where !field.isHittable { app.swipeUp() }
    XCTAssertTrue(field.isHittable)
    let originalDay = field.value as? String
    XCTAssertFalse(originalDay?.isEmpty ?? true)
    // The old calendar capsule still reported the right value to VoiceOver
    // while growing hundreds of points tall and hiding the actual date.
    XCTAssertLessThan(field.frame.height, 80)
    let plan = app.buttons["task.edit.plannedDate.picker"]
    let originalPlan = plan.value as? String
    XCTAssertFalse(originalPlan?.isEmpty ?? true)
    attach(app, "Compare the planned day and deadline")
    field.tap()
    let clear = app.buttons["task.field.day.clear"]
    XCTAssertTrue(clear.waitForExistence(timeout: 8))
    clear.tap()
    XCTAssertTrue(clear.waitForNonExistence(timeout: 8))
    let empty = field.value as? String
    XCTAssertNotEqual(empty, originalDay)
    XCTAssertEqual(plan.value as? String, originalPlan)
    field.tap()
    let tomorrow = app.buttons["task.field.day.1"]
    XCTAssertTrue(tomorrow.waitForExistence(timeout: 8))
    XCTAssertFalse(clear.exists)
    app.buttons["Done"].firstMatch.tap()
    XCTAssertTrue(tomorrow.waitForNonExistence(timeout: 8))
    XCTAssertEqual(field.value as? String, empty)
    field.tap()
    XCTAssertTrue(tomorrow.waitForExistence(timeout: 8))
    attach(app, "Choose a task due date")
    tomorrow.tap()
    XCTAssertTrue(tomorrow.waitForNonExistence(timeout: 5))
    let chosenDay = field.value as? String
    XCTAssertFalse(chosenDay?.isEmpty ?? true)
    XCTAssertNotEqual(chosenDay, empty)
    XCTAssertEqual(plan.value as? String, originalPlan)
    app.buttons["Save"].tap()
    XCTAssertTrue(field.waitForNonExistence(timeout: 8))
    app.buttons["Edit"].tap()
    for _ in 0..<4 where !field.isHittable { app.swipeUp() }
    XCTAssertEqual(field.value as? String, chosenDay)
    XCTAssertEqual(plan.value as? String, originalPlan)
  }

  @MainActor
  func testClearingAPlanRemovesItsTimeButKeepsTheDeadline() {
    continueAfterFailure = false
    let app = XCUIApplication()
    app.launchArguments = [
      "-setupCompleted", "YES", "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
      "-lorvexSeedSampleData", "-lorvexOpenURL",
      "lorvex://findtask/Submit%20the%20weekly%20timesheet/edit",
    ]
    app.launch()
    let plan = app.buttons["task.edit.plannedDate.picker"]
    let due = app.buttons["task.edit.dueDate.picker"]
    XCTAssertTrue(plan.waitForExistence(timeout: 15))
    let deadline = due.value as? String
    XCTAssertFalse(deadline?.isEmpty ?? true)
    let empty = plan.value as? String
    plan.tap()
    let tomorrow = app.buttons["task.field.day.1"]
    XCTAssertTrue(tomorrow.waitForExistence(timeout: 8))
    tomorrow.tap()
    let add = app.buttons["task.field.time.add"]
    XCTAssertTrue(add.waitForExistence(timeout: 8))
    add.tap()
    let remove = app.buttons["task.field.time.remove"]
    XCTAssertTrue(remove.waitForExistence(timeout: 8))
    attach(app, "Time on the planned day")
    app.buttons["Save"].tap()
    XCTAssertTrue(plan.waitForNonExistence(timeout: 8))
    app.buttons["Edit"].tap()
    XCTAssertTrue(remove.waitForExistence(timeout: 8))
    plan.tap()
    let clear = app.buttons["task.field.day.clear"]
    XCTAssertTrue(clear.waitForExistence(timeout: 8))
    clear.tap()
    XCTAssertTrue(clear.waitForNonExistence(timeout: 8))
    XCTAssertEqual(plan.value as? String, empty)
    XCTAssertEqual(due.value as? String, deadline)
    XCTAssertFalse(remove.exists)
    XCTAssertFalse(add.exists)
    app.buttons["Save"].tap()
    XCTAssertTrue(plan.waitForNonExistence(timeout: 8))
    app.buttons["Edit"].tap()
    XCTAssertTrue(plan.waitForExistence(timeout: 8))
    XCTAssertEqual(plan.value as? String, empty)
    XCTAssertEqual(due.value as? String, deadline)
    XCTAssertFalse(remove.exists)
  }

  @MainActor
  func testWorkingHoursFieldEditsMinutes() {
    continueAfterFailure = false
    let app = XCUIApplication()
    app.launchArguments = [
      "-setupCompleted", "YES", "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
      "-lorvexOpenURL", "lorvex://dest/settings",
    ]
    app.launch()
    let start = app.buttons["settings.workingHours.start"]
    XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 15))
    for _ in 0..<5 where !start.isHittable { app.swipeUp() }
    XCTAssertTrue(start.isHittable)
    XCTAssertLessThan(start.frame.height, 80)
    attach(app, "Read both working hours")
    start.tap()
    let minutes = app.pickerWheels.element(boundBy: 1)
    XCTAssertTrue(minutes.waitForExistence(timeout: 5))
    let original = minutes.value as? String
    let choice = original == "15" ? "30" : "15"
    minutes.adjust(toPickerWheelValue: choice)
    app.buttons["Done"].tap()
    XCTAssertTrue(minutes.waitForNonExistence(timeout: 5))
    XCTAssertTrue((start.value as? String)?.contains(choice) == true)
  }

  @MainActor
  private func openInboxRow(_ row: XCUIElement, in app: XCUIApplication) {
    let inbox = app.navigationBars["Inbox"]
    XCTAssertTrue(inbox.waitForExistence(timeout: 15))
    // A populated Inbox only exposes rows near the viewport to accessibility.
    for _ in 0..<16 where !row.isHittable { app.swipeUp() }
    XCTAssertTrue(row.isHittable)
    row.tap()
  }

  @MainActor
  private func attach(_ app: XCUIApplication, _ name: String) {
    let attachment = XCTAttachment(screenshot: app.screenshot())
    attachment.name = name
    attachment.lifetime = .keepAlways
    add(attachment)
  }
}
