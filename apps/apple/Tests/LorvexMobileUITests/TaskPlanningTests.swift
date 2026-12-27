import XCTest

final class TaskPlanningTests: XCTestCase {
  @MainActor
  private func launchTasksHome() -> XCUIApplication {
    continueAfterFailure = false
    let app = LorvexApp()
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
    for title in ["All", "Scheduled", "Priority", "Someday"] {
      let button = app.buttons["mobileTasks.collection." + title]
      let loaded = app.buttons.matching(
        NSPredicate(
          format: "identifier == %@ AND label == %@ AND value MATCHES '[0-9]+ tasks?'",
          button.identifier, title)
      ).firstMatch
      XCTAssertTrue(loaded.waitForExistence(timeout: 8), button.debugDescription)
      XCTAssertGreaterThanOrEqual(button.frame.height, 44)
      XCTAssertTrue(button.isHittable)
    }
    XCTAssertFalse(all.frame.intersects(scheduled.frame))
    attach(app, "Task collections")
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
  func testCollectionsAtAccessibilitySizeKeepCountsWithTheirDestinations() {
    continueAfterFailure = false
    let app = LorvexApp()
    app.launchArguments = [
      "-setupCompleted", "YES", "-lorvexSeedSampleData", "-lorvexOpenURL", "lorvex://tab/tasks",
      "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
      "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityL",
    ]
    app.launch()
    let all = app.buttons["mobileTasks.collection.All"]
    let scheduled = app.buttons["mobileTasks.collection.Scheduled"]
    let priority = app.buttons["mobileTasks.collection.Priority"]
    XCTAssertTrue(priority.waitForExistence(timeout: 15), app.debugDescription)
    XCTAssertLessThanOrEqual(all.frame.maxY, scheduled.frame.minY)
    XCTAssertLessThanOrEqual(scheduled.frame.maxY, priority.frame.minY)
    XCTAssertEqual(priority.frame.minX, all.frame.minX, accuracy: 1)
    XCTAssertTrue(priority.isHittable)
    attach(app, "Large task collections")
    priority.tap()
    XCTAssertTrue(app.navigationBars["Priority"].waitForExistence(timeout: 8), app.debugDescription)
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
  func testCreateListWithoutLeavingCapture() {
    let app = launchTasksHome()
    app.buttons["Capture"].firstMatch.tap()
    let title = app.descendants(matching: .any).matching(identifier: "mobileCapture.title").firstMatch
    XCTAssertTrue(title.waitForExistence(timeout: 10))
    let sentence = "Sketch the cover tomorrow #Work"
    app.typeText(sentence)
    let destination = app.buttons["mobileCapture.list"]
    XCTAssertEqual(destination.value as? String, "Work")
    let name = app.descendants(matching: .any).matching(identifier: "mobileCreateList.name").firstMatch
    func create() {
      destination.tap()
      let newList = app.buttons["New List"].firstMatch
      XCTAssertTrue(newList.waitForExistence(timeout: 6), app.debugDescription)
      attach(app, "Destinations")
      newList.tap()
      XCTAssertTrue(name.waitForExistence(timeout: 8), app.debugDescription)
    }
    create()
    app.buttons["mobileCreateList.cancel"].tap()
    XCTAssertTrue(name.waitForNonExistence(timeout: 6))
    XCTAssertEqual(destination.value as? String, "Work")
    XCTAssertEqual(title.value as? String, sentence)
    create()
    app.typeText("Studio")
    XCTAssertEqual(name.value as? String, "Studio")
    attach(app, "Name list")
    app.buttons["mobileCreateList.confirm"].tap()
    XCTAssertTrue(name.waitForNonExistence(timeout: 10))
    XCTAssertTrue(destination.waitForExistence(timeout: 6))
    XCTAssertEqual(destination.value as? String, "Studio")
    XCTAssertEqual(title.value as? String, sentence)
    XCTAssertEqual(app.buttons["mobileCapture.day"].value as? String, "Tomorrow")
    attach(app, "Selected new list")
    app.buttons["mobileCapture.confirm"].tap()
    let open = app.buttons["capture.receipt.button"]
    XCTAssertTrue(open.waitForExistence(timeout: 10))
    XCTAssertTrue(app.buttons["mobileTasks.newList"].isHittable)
    open.tap()
    XCTAssertTrue(app.showsTask("Sketch the cover", timeout: 8))
    let saved = app.buttons["task.detail.row.list"]
    XCTAssertTrue(saved.waitForExistence(timeout: 6), app.debugDescription)
    XCTAssertTrue(saved.label.contains("Studio"), saved.label)
    attach(app, "Saved in Studio")
  }

  @MainActor
  func testNewListOffersCaptureAndShowsItsFirstTask() {
    let app = launchTasksHome()
    app.buttons["mobileTasks.newList"].tap()
    let name = app.descendants(matching: .any).matching(identifier: "mobileCreateList.name").firstMatch
    XCTAssertTrue(name.waitForExistence(timeout: 8))
    app.typeText("Studio")
    XCTAssertEqual(name.value as? String, "Studio")
    app.buttons["mobileCreateList.confirm"].tap()
    let add = app.buttons["mobileTasks.list.addFirst"]
    XCTAssertTrue(add.waitForExistence(timeout: 10))
    XCTAssertTrue(add.isHittable)
    XCTAssertFalse(app.buttons["mobileTasks.batch.toggle"].exists)
    XCTAssertGreaterThanOrEqual(add.frame.height, 44)
    XCTAssertEqual(add.frame.midX, app.frame.midX, accuracy: 12)
    XCTAssertTrue(app.buttons["mobileTasks.list.actions"].exists)
    attach(app, "Empty Studio")
    add.tap()
    let destination = app.buttons["mobileCapture.list"]
    XCTAssertTrue(destination.waitForExistence(timeout: 8))
    XCTAssertEqual(destination.value as? String, "Studio")
    let title = "Sketch the cover"
    app.typeText(title)
    app.buttons["mobileCapture.confirm"].tap()
    let task = app.descendants(matching: .any).matching(
      NSPredicate(
        format:
          "(identifier BEGINSWITH 'mobile.task.row.' OR identifier BEGINSWITH 'mobile.tasks.selectable.') AND label BEGINSWITH %@",
        title)
    ).firstMatch
    XCTAssertTrue(task.waitForExistence(timeout: 10))
    XCTAssertFalse(add.exists)
    XCTAssertTrue(app.buttons["mobileTasks.batch.toggle"].isEnabled)
    let more = app.buttons["mobileTasks.list.add"]
    XCTAssertTrue(more.waitForExistence(timeout: 5))
    XCTAssertGreaterThanOrEqual(more.frame.minY, task.frame.maxY)
    XCTAssertGreaterThanOrEqual(more.frame.height, 44)
    if app.frame.width >= 700 && UIDevice.current.userInterfaceIdiom == .pad {
      XCTAssertTrue(app.showsTask(title, timeout: 6))
    } else {
      XCTAssertFalse(app.taskTitle.exists)
    }
    attach(app, "Studio with task")
    more.tap()
    XCTAssertTrue(destination.waitForExistence(timeout: 8))
    XCTAssertEqual(destination.value as? String, "Studio")
    app.buttons["mobileCapture.cancel"].tap()
    XCTAssertTrue(destination.waitForNonExistence(timeout: 5))
    let select = app.buttons["mobileTasks.batch.toggle"]
    select.tap()
    XCTAssertTrue(more.waitForNonExistence(timeout: 5))
    select.tap()
    let complete = app.buttons.matching(
      NSPredicate(format: "identifier BEGINSWITH 'mobile.task.complete.' AND label CONTAINS %@", title)
    ).firstMatch
    XCTAssertTrue(complete.waitForExistence(timeout: 6))
    complete.tap()
    let history = app.buttons["mobileTasks.listHistory.completed"]
    XCTAssertTrue(history.waitForExistence(timeout: 10))
    XCTAssertFalse(add.exists)
    XCTAssertTrue(more.isHittable)
    XCTAssertTrue(app.taskTitle.waitForNonExistence(timeout: 5))
    XCTAssertEqual(more.frame.midX, app.frame.midX, accuracy: 12)
    attach(app, "History")
    history.tap()
    XCTAssertTrue(app.navigationBars["Completed"].waitForExistence(timeout: 8))
    XCTAssertTrue(task.waitForExistence(timeout: 6))
    XCTAssertFalse(more.exists)
    attach(app, "List archive")
    app.navigationBars["Completed"].backButton.tap()
    XCTAssertTrue(app.navigationBars["Studio"].waitForExistence(timeout: 8))
    XCTAssertTrue(history.waitForExistence(timeout: 6))
    XCTAssertTrue(more.isHittable)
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
  func testSearchBeyondAnOpenMatchWithoutRetyping() {
    let app = launchTasksHome()
    app.buttons["mobileTasks.collection.All"].tap()
    XCTAssertTrue(app.buttons["mobileTasks.batch.toggle"].waitForExistence(timeout: 8))
    startTaskSearch(app).typeText("book")
    func match(_ title: String) -> XCUIElement {
      app.descendants(matching: .any).matching(
        NSPredicate(format: "identifier BEGINSWITH 'mobile.task.row.' AND label CONTAINS %@", title)
      ).firstMatch
    }
    let open = match("Book the offsite venue")
    let done = match("Book the dentist appointment")
    XCTAssertTrue(open.waitForExistence(timeout: 8))
    XCTAssertFalse(done.exists)
    attach(app, "Within collection")
    let broaden = app.buttons["mobileTasks.search.broaden"]
    XCTAssertTrue(broaden.waitForExistence(timeout: 4))
    XCTAssertTrue(broaden.isHittable)
    broaden.tap()
    XCTAssertTrue(done.waitForExistence(timeout: 8))
    XCTAssertTrue(open.exists)
    XCTAssertEqual(app.searchFields.firstMatch.value as? String, "book")
    XCTAssertFalse(broaden.exists)
    attach(app, "Including history")
    done.tap()
    XCTAssertTrue(app.showsTask("Book the dentist appointment", timeout: 8))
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
    XCTAssertTrue(app.showsTask("Book the dentist appointment", timeout: 8))
    app.backButton.tap()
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
    XCTAssertTrue(app.showsTask("Book the dentist appointment", timeout: 6))
  }

  @MainActor
  private func waitForTaskScope(_ app: XCUIApplication) -> XCUIElement {
    let select = app.buttons["mobileTasks.batch.toggle"]
    XCTAssertTrue(select.waitForExistence(timeout: 35), app.debugDescription)
    XCTAssertTrue(select.wait(for: \.isEnabled, toEqual: true, timeout: 12), app.debugDescription)
    return select
  }

  @MainActor
  func testWideTaskTitleAndBatchSelectionAtLargestTextSize() {
    continueAfterFailure = false
    let app = LorvexApp()
    app.launchArguments = [
      "-setupCompleted", "YES", "-lorvexSeedSampleData", "-lorvexSeedStressData",
      "-lorvexOpenURL", "lorvex://taskscope/all", "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
      "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL",
    ]
    app.launch()
    // Today renders the same task identifiers while the sample workspace
    // loads. Only the requested Tasks scope has an enabled Select control.
    let select = waitForTaskScope(app)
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
    XCTAssertEqual(deferButton.label, "Move to Tomorrow")
    XCTAssertLessThanOrEqual(complete.frame.maxY, reopen.frame.minY)
    XCTAssertLessThanOrEqual(deferButton.frame.maxY, move.frame.minY)
    XCTAssertLessThanOrEqual(move.frame.maxY - complete.frame.minY, app.frame.height * 0.24)
    attach(app, "Selected task at largest text size")
    select.tap()
    XCTAssertTrue(row.waitForExistence(timeout: 6))
    XCTAssertEqual(row.identifier, prefix + id)
    row.tap()
    XCTAssertTrue(app.taskTitle.waitForExistence(timeout: 8))
  }

  @MainActor
  func testClearSaveConfirmationOverAllTasksAtLargeType() {
    continueAfterFailure = false
    let app = LorvexApp()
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
    let app = LorvexApp()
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
  func testSomedayTaskOffersToMoveItToOpen() {
    continueAfterFailure = false
    let app = LorvexApp()
    app.launchArguments = [
      "-setupCompleted", "YES", "-lorvexSeedSampleData", "-lorvexOpenURL", "lorvex://taskscope/someday",
      "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
    ]
    app.launch()
    _ = waitForTaskScope(app)
    let row = app.descendants(matching: .any).matching(
      NSPredicate(
        format:
          "(identifier BEGINSWITH 'mobile.task.row.' OR identifier BEGINSWITH 'mobile.tasks.selectable.') AND label BEGINSWITH %@",
        "Plan the spring offsite")
    ).firstMatch
    XCTAssertTrue(row.waitForExistence(timeout: 12))
    row.tap()

    XCTAssertTrue(app.taskTitle.waitForExistence(timeout: 8))
    let bar = app.navigationBars.firstMatch
    let action = app.buttons["task.detail.moveToOpen"]
    XCTAssertTrue(action.isHittable)
    XCTAssertEqual(action.label, "Move to Open")
    XCTAssertGreaterThan(action.frame.minY, bar.frame.maxY)
  }

  @MainActor
  func testPlanAnInboxTaskAndKeepItsDeadline() throws {
    continueAfterFailure = false
    let app = LorvexApp()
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
    if app.taskTitle.exists {
      app.backButton.tap()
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
  func testCaptureDatesAtLargestTextSize() {
    continueAfterFailure = false
    let app = LorvexApp()
    app.launchArguments = [
      "-setupCompleted", "YES", "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
      "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL",
      "-lorvexOpenURL", "lorvex://sheet/capture/Read%20the%20project%20brief%20today%20before%20the%20meeting",
    ]
    app.launch()
    let list = app.buttons["mobileCapture.list"]
    let when = app.buttons["mobileCapture.day"]
    let due = app.buttons["mobileCapture.due"]
    XCTAssertTrue(due.waitForExistence(timeout: 15))
    XCTAssertLessThanOrEqual(list.frame.maxY, when.frame.minY)
    XCTAssertLessThanOrEqual(when.frame.maxY, due.frame.minY)
    // A full flick can pass both dates in one gesture. Drag within the
    // visible form and stop before lifting, as when reading large text.
    let bar = app.navigationBars.firstMatch
    let keyboard = app.keyboards.firstMatch
    let origin = app.coordinate(withNormalizedOffset: .zero)
    for _ in 0..<4 {
      let top = bar.frame.maxY
      let bottom = keyboard.exists ? keyboard.frame.minY : app.frame.maxY
      if due.isHittable && due.frame.minY >= top && due.frame.maxY <= bottom { break }
      let distance = (bottom - top) / 3
      let start = origin.withOffset(CGVector(dx: app.frame.width / 2, dy: top + distance * 2))
      let end = start.withOffset(CGVector(dx: 0, dy: -distance))
      start.press(forDuration: 0.08, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.25)
    }
    XCTAssertTrue(due.isHittable)
    attach(app, "Large capture dates")
    due.tap()
    let tomorrow = app.buttons["mobileCapture.due.1"]
    XCTAssertTrue(tomorrow.waitForExistence(timeout: 8))
    tomorrow.tap()
    XCTAssertTrue(tomorrow.waitForNonExistence(timeout: 8))
    XCTAssertEqual(when.value as? String, "Today")
    XCTAssertEqual(due.value as? String, "Tomorrow")
  }

  @MainActor
  func testCaptureCorrectsTheDeadlineWithoutMovingThePlan() {
    continueAfterFailure = false
    let app = launchTasksHome()
    app.buttons["Capture"].firstMatch.tap()
    let title = app.descendants(matching: .any)["mobileCapture.title"].firstMatch
    XCTAssertTrue(title.waitForExistence(timeout: 10))
    let sentence = "Send proofs today due today"
    app.typeText(sentence)
    let day = app.buttons["mobileCapture.day"]
    let due = app.buttons["mobileCapture.due"]
    XCTAssertEqual(day.value as? String, "Today")
    XCTAssertEqual(due.value as? String, "Today")
    XCTAssertGreaterThanOrEqual(due.frame.height, 44)
    XCTAssertFalse(day.frame.intersects(due.frame))
    let firstY = title.frame.minY
    for choice in ["clear", "1"] {
      due.tap()
      let action = app.buttons["mobileCapture.due." + choice]
      XCTAssertTrue(action.waitForExistence(timeout: 8))
      action.tap()
      XCTAssertTrue(action.waitForNonExistence(timeout: 8))
      XCTAssertEqual(due.value as? String, choice == "clear" ? "No Date" : "Tomorrow")
      XCTAssertEqual(day.value as? String, "Today")
      XCTAssertEqual(title.value as? String, sentence)
      XCTAssertEqual(title.frame.minY, firstY, accuracy: 2)
    }
    attach(app, "Today with a corrected deadline")
    app.buttons["mobileCapture.confirm"].tap()
    let open = app.buttons["capture.receipt.button"]
    XCTAssertTrue(open.waitForExistence(timeout: 10))
    open.tap()
    let savedDue = app.buttons["task.detail.row.due"]
    XCTAssertTrue(savedDue.waitForExistence(timeout: 10))
    XCTAssertTrue(savedDue.label.localizedCaseInsensitiveContains("tomorrow"), savedDue.label)
    let savedDay = app.buttons["task.detail.row.doOn"]
    XCTAssertTrue(savedDay.label.localizedCaseInsensitiveContains("today"), savedDay.label)
  }

  @MainActor
  func testPickClearAndSaveACaptureDay() {
    continueAfterFailure = false
    let app = LorvexApp()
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
    let literal = app.switches["capture.keepOriginalTitle"]
    XCTAssertTrue(literal.waitForExistence(timeout: 5))
    XCTAssertTrue(literal.label.contains("Adds “Read”"), literal.label)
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
    let literal = app.switches["capture.keepOriginalTitle"]
    XCTAssertTrue(literal.waitForExistence(timeout: 5), app.debugDescription)
    let recognized = literal.label
    XCTAssertTrue(recognized.contains("Adds “Read”"), recognized)
    let length = app.staticTexts["20 min"]
    XCTAssertTrue(length.exists)
    XCTAssertEqual(title.value as? String, sentence)
    let preview = app.buttons["mobileCapture.preview"].firstMatch
    XCTAssertFalse(preview.exists)
    attach(app, "Recognized sentence")
    let notes = app.descendants(matching: .any).matching(identifier: "mobileCapture.notes").firstMatch
    XCTAssertTrue(literal.isHittable)
    XCTAssertTrue(notes.exists)
    for identifier in ["mobileCapture.list", "mobileCapture.day"] {
      let button = app.buttons[identifier]
      XCTAssertTrue(button.isHittable)
      XCTAssertGreaterThanOrEqual(button.frame.height, 44)
      XCTAssertLessThanOrEqual(button.frame.maxY, length.frame.minY)
    }
    XCTAssertLessThan(length.frame.maxY, literal.frame.minY)
    XCTAssertLessThan(literal.frame.maxY, notes.frame.minY)
    literal.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()
    XCTAssertTrue(length.waitForNonExistence(timeout: 5))
    XCTAssertFalse(literal.label.contains("Read"), literal.label)
    XCTAssertEqual(title.value as? String, sentence)
    literal.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()
    XCTAssertTrue(length.waitForExistence(timeout: 5))
    XCTAssertEqual(literal.label, recognized)
    app.typeText("\nCall every Wednesday")
    XCTAssertTrue(preview.waitForExistence(timeout: 5))
    XCTAssertFalse(literal.label.contains("Read"), literal.label)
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
  private func keyboardDraft() throws -> (XCUIApplication, XCUIElement) {
    try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad)
    continueAfterFailure = false
    let app = LorvexApp()
    app.launchArguments = ["-setupCompleted", "YES", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
    app.launch()
    let capture = app.buttons["Capture"].firstMatch
    XCTAssertTrue(capture.waitForExistence(timeout: 15))
    capture.tap()
    let title = app.descendants(matching: .any).matching(identifier: "mobileCapture.title").firstMatch
    XCTAssertTrue(title.waitForExistence(timeout: 10))
    // A digit exercises the hardware path without depending on Caps Lock.
    app.typeText("Read chapter ")
    title.typeKey("2", modifierFlags: [])
    XCTAssertEqual(title.value as? String, "Read chapter 2")
    XCTAssertTrue(app.buttons["mobileCapture.confirm"].isEnabled)
    return (app, title)
  }

  @MainActor
  func testCaptureKeyboardSave() throws {
    let (app, title) = try keyboardDraft()
    attach(app, "Short draft")
    title.typeKey("\n", modifierFlags: .command)
    let receipt = app.buttons["capture.receipt.button"]
    XCTAssertTrue(receipt.waitForExistence(timeout: 6))
    receipt.tap()
    XCTAssertTrue(app.showsTask("Read chapter 2", timeout: 8))
  }

  @MainActor
  func testCaptureKeyboardNotes() throws {
    let (app, _) = try keyboardDraft()
    let notes = app.descendants(matching: .any).matching(identifier: "mobileCapture.notes").firstMatch
    notes.tap()
    app.typeText("One")
    // On iPadOS 26.5 XCTest sends HID Return for LF. Its .return constant
    // sends no Return to the editor. Check the unmodified key before ⌘Return.
    notes.typeKey("\n", modifierFlags: [])
    app.typeText("Two")
    XCTAssertEqual(notes.value as? String, "One\nTwo")
    notes.typeKey("\n", modifierFlags: .command)
    let receipt = app.buttons["capture.receipt.button"]
    XCTAssertTrue(receipt.waitForExistence(timeout: 6))
    receipt.tap()
    XCTAssertTrue(app.showsTask("Read chapter 2", timeout: 8))
    let saved = app.staticTexts["task.detail.notes"].firstMatch
    XCTAssertTrue(saved.waitForExistence(timeout: 5))
    XCTAssertEqual(saved.label, "One\nTwo")
  }

  @MainActor
  func testListKeyboardSave() throws {
    try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad)
    let app = launchTasksHome()
    app.buttons["mobileTasks.newList"].tap()
    XCTAssertTrue(app.buttons["mobileCreateList.confirm"].waitForExistence(timeout: 6))
    let name = app.descendants(matching: .any).matching(identifier: "mobileCreateList.name").firstMatch
    app.typeText("Sketches")
    XCTAssertEqual(name.value as? String, "Sketches")
    XCTAssertTrue(app.buttons["mobileCreateList.confirm"].isEnabled)
    name.typeKey("\n", modifierFlags: .command)
    XCTAssertTrue(app.navigationBars["Sketches"].waitForExistence(timeout: 8))
  }

  @MainActor
  func testCaptureCancelProtectsTheDraftAndCanDiscardIt() {
    continueAfterFailure = false
    let app = LorvexApp()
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
    let app = LorvexApp()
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
  func testCaptureCanKeepFollowingLinesAsNotes() {
    continueAfterFailure = false
    let app = launchTasksHome()
    app.buttons["Capture"].firstMatch.tap()
    let title = app.descendants(matching: .any).matching(identifier: "mobileCapture.title").firstMatch
    XCTAssertTrue(title.waitForExistence(timeout: 10))
    let first = "Read tomorrow 20 min"
    let body = "Call every Wednesday"
    app.typeText(first)
    let intro = app.buttons["Continue"].firstMatch
    if intro.exists, intro.isHittable { intro.tap() }
    app.typeText("\n" + body)
    let single = app.buttons["mobileCapture.mode.note"].firstMatch
    let batch = app.buttons["mobileCapture.mode.tasks"].firstMatch
    let confirm = app.buttons["mobileCapture.confirm"].firstMatch
    XCTAssertTrue(single.waitForExistence(timeout: 5))
    XCTAssertTrue(batch.isSelected)
    XCTAssertEqual(confirm.value as? String, "Tasks (2)")
    single.tap()
    XCTAssertTrue(app.staticTexts["20 min"].waitForExistence(timeout: 5))
    XCTAssertTrue(single.isSelected)
    XCTAssertFalse(app.buttons["mobileCapture.preview"].exists)
    XCTAssertEqual(confirm.value as? String, "Tasks (1)")
    attach(app, "One task with notes")
    batch.tap()
    XCTAssertTrue(app.buttons["mobileCapture.preview"].waitForExistence(timeout: 5))
    XCTAssertEqual(title.value as? String, first + "\n" + body)
    single.tap()
    confirm.tap()
    let open = app.buttons["capture.receipt.button"]
    XCTAssertTrue(open.waitForExistence(timeout: 8))
    open.tap()
    XCTAssertTrue(app.showsTask("Read", timeout: 8))
    let notes = app.staticTexts["task.detail.notes"].firstMatch
    XCTAssertTrue(notes.waitForExistence(timeout: 5))
    XCTAssertEqual(notes.label, body)
    attach(app, "Saved task with notes")
  }

  @MainActor
  func testSaveOneTaskPerLineFromTheKeyboard() {
    continueAfterFailure = false
    let app = LorvexApp()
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
      XCTAssertTrue(app.showsTask(title, timeout: 5), title)
      XCTAssertGreaterThanOrEqual(app.taskTitle.frame.minY, app.navigationBars.firstMatch.frame.maxY)
      app.backButton.tap()
      XCTAssertTrue(app.navigationBars["Saved tasks"].waitForExistence(timeout: 5))
    }
  }

  @MainActor
  func testEditTaskNotesOnTheTappedLine() {
    continueAfterFailure = false
    let app = LorvexApp()
    app.launchArguments = ["-setupCompleted", "YES", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
    app.launch()
    _ = captureAndOpen("Plan the workshop", in: app)
    let note = app.buttons["task.detail.quick.notes"]
    XCTAssertTrue(note.waitForExistence(timeout: 5))
    note.tap()
    let editor = app.textViews["task.detail.notes.editor"].firstMatch
    let done = app.buttons["task.detail.writing.done"]
    let notes = app.staticTexts["task.detail.notes"].firstMatch
    XCTAssertTrue(editor.waitForExistence(timeout: 8))
    let original = "Review\nBudget\nNext steps\nQuestions\nFollow up"
    app.typeText(original)
    done.tap()
    XCTAssertTrue(notes.waitForExistence(timeout: 8))
    XCTAssertEqual(notes.label, original)
    XCTAssertFalse(note.exists)
    attach(app, "Before editing a line")
    // Tap the trailing space on line two, away from any ambiguous word boundary.
    notes.coordinate(withNormalizedOffset: CGVector(dx: 0.84, dy: 0.3)).tap()
    XCTAssertTrue(editor.waitForExistence(timeout: 8))
    app.typeText(" for May")
    let changed = "Review\nBudget for May\nNext steps\nQuestions\nFollow up"
    XCTAssertEqual(editor.value as? String, changed)
    attach(app, "Editing the second line")
    done.tap()
    XCTAssertTrue(notes.waitForExistence(timeout: 8))
    XCTAssertEqual(notes.label, changed)

    // A new editing session must use the new tap and leave earlier changes intact.
    notes.coordinate(withNormalizedOffset: CGVector(dx: 0.84, dy: 0.7)).tap()
    XCTAssertTrue(editor.waitForExistence(timeout: 8))
    app.typeText("?")
    done.tap()
    XCTAssertTrue(notes.waitForExistence(timeout: 8))
    XCTAssertEqual(notes.label, "Review\nBudget for May\nNext steps\nQuestions?\nFollow up")
  }

  @MainActor
  func testWriteTheTitleAndNotesOnTheTaskPage() {
    continueAfterFailure = false
    let app = LorvexApp()
    app.launchArguments = ["-setupCompleted", "YES", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
    app.launch()
    let title = captureAndOpen("Review the field notes", in: app)
    title.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)).tap()
    let done = app.buttons["task.detail.writing.done"]
    XCTAssertTrue(done.waitForExistence(timeout: 5))
    XCTAssertFalse(app.buttons["task.detail.more"].exists)
    app.typeText(" twice\n")
    XCTAssertTrue(done.waitForNonExistence(timeout: 5))
    XCTAssertEqual(title.value as? String, "Review the field notes twice")
    attach(app, "Title changed in place")

    app.buttons["task.detail.add"].tap()
    app.buttons["Notes"].firstMatch.tap()
    let editor = app.textViews["task.detail.notes.editor"].firstMatch
    XCTAssertTrue(editor.waitForExistence(timeout: 5))
    XCTAssertTrue(done.waitForExistence(timeout: 5))
    app.typeText("Bring the blue folder")
    XCTAssertEqual(editor.value as? String, "Bring the blue folder", "Notes must be complete before leaving")
    attach(app, "Writing notes on the page")
    // Leaving the page saves what was written, without pressing Done.
    app.backButton.tap()
    XCTAssertTrue(title.waitForNonExistence(timeout: 8))
    let saved = app.descendants(matching: .any).matching(
      NSPredicate(format: "label BEGINSWITH %@", "Review the field notes twice")
    ).firstMatch
    app.terminate()
    app.launchArguments += ["-lorvexOpenURL", "lorvex://list/inbox"]
    app.launch()
    openInboxRow(saved, in: app)
    XCTAssertTrue(app.showsTask("Review the field notes twice", timeout: 8))
    let notes = app.staticTexts["task.detail.notes"].firstMatch
    XCTAssertTrue(notes.waitForExistence(timeout: 5))
    XCTAssertEqual(notes.label, "Bring the blue folder")

    // Emptied notes leave the page again.
    notes.tap()
    XCTAssertTrue(editor.waitForExistence(timeout: 5))
    editor.press(forDuration: 1.2)
    app.menuItems["Select All"].firstMatch.tap()
    app.typeText(XCUIKeyboardKey.delete.rawValue)
    done.tap()
    XCTAssertTrue(editor.waitForNonExistence(timeout: 5))
    XCTAssertFalse(notes.exists)
  }

  /// Going to the Home Screen neither closes the page nor takes the keyboard from its field.
  @MainActor
  func testLeavingTheAppKeepsTheWordsBeingWritten() {
    continueAfterFailure = false
    let app = LorvexApp()
    app.launchArguments = ["-setupCompleted", "YES", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
    app.launch()
    _ = captureAndOpen("Review the travel plan", in: app)
    app.buttons["task.detail.add"].tap()
    app.buttons["Notes"].firstMatch.tap()
    XCTAssertTrue(app.textViews["task.detail.notes.editor"].firstMatch.waitForExistence(timeout: 5))
    app.typeText("Bring both passports")
    XCUIDevice.shared.press(.home)
    XCTAssertTrue(
      XCUIApplication(bundleIdentifier: "com.apple.springboard").wait(for: .runningForeground, timeout: 10))
    XCTAssertTrue(app.wait(for: .runningBackground, timeout: 10))
    Thread.sleep(forTimeInterval: 3)
    app.terminate()
    app.launchArguments += ["-lorvexOpenURL", "lorvex://findtask/Review%20the%20travel%20plan"]
    app.launch()
    XCTAssertTrue(app.showsTask("Review the travel plan", timeout: 15))
    let notes = app.staticTexts["task.detail.notes"].firstMatch
    XCTAssertTrue(notes.waitForExistence(timeout: 5))
    XCTAssertEqual(notes.label, "Bring both passports")
  }

  @MainActor
  func testAnEmptiedTitleKeepsTheTasksName() {
    continueAfterFailure = false
    let app = LorvexApp()
    app.launchArguments = ["-setupCompleted", "YES", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
    app.launch()
    let name = "Sharpen pencils"
    let title = captureAndOpen(name, in: app)
    title.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)).tap()
    let done = app.buttons["task.detail.writing.done"]
    XCTAssertTrue(done.waitForExistence(timeout: 5))
    app.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: name.count + 2))
    done.tap()
    XCTAssertTrue(app.showsTask(name, timeout: 5))
  }

  @MainActor
  func testEditingExactEstimateLeavesReservedTimeAlone() {
    continueAfterFailure = false
    let app = LorvexApp()
    app.launchArguments = [
      "-setupCompleted", "YES", "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
      "-lorvexSeedSampleData", "-lorvexOpenURL", "lorvex://findtask/Review%20the%20Q3%20planning%20doc",
    ]
    app.launch()
    let estimate = app.buttons["task.detail.row.estimate"]
    let plan = app.buttons["task.detail.row.doOn"]
    XCTAssertTrue(plan.waitForExistence(timeout: 15))
    let block = plan.label
    XCTAssertFalse(block.isEmpty)
    for _ in 0..<4 where !estimate.isHittable { app.swipeUp() }
    estimate.tap()
    let done = app.buttons["task.field.done"]
    let minutes = app.textFields["task.estimate.minutes"]
    XCTAssertTrue(minutes.waitForExistence(timeout: 8))
    XCTAssertEqual(minutes.value as? String, "45")
    attach(app, "Original estimate")
    minutes.tap()
    app.typeText("1441")
    XCTAssertFalse(done.isEnabled)
    attach(app, "Over a day")
    app.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 8))
    app.typeText("25")
    XCTAssertEqual(minutes.value as? String, "25")
    XCTAssertTrue(done.isEnabled)
    done.tap()
    XCTAssertTrue(done.waitForNonExistence(timeout: 8))
    XCTAssertTrue(estimate.label.contains("25"), estimate.label)
    XCTAssertEqual(plan.label, block)
    attach(app, "Shorter estimate, same time")
    estimate.tap()
    XCTAssertTrue(minutes.waitForExistence(timeout: 8))
    XCTAssertEqual(minutes.value as? String, "25")
    let hour = app.buttons["task.estimate.preset.60"]
    for _ in 0..<4 where !hour.isHittable { app.swipeUp() }
    XCTAssertFalse(hour.isSelected)
    hour.tap()
    XCTAssertTrue(hour.isSelected)
    XCTAssertEqual(minutes.value as? String, "60")
    done.tap()
    XCTAssertTrue(done.waitForNonExistence(timeout: 8))
    XCTAssertEqual(plan.label, block)
  }

  @MainActor
  func testClearingAPlanRemovesItsTimeButKeepsTheDeadline() {
    continueAfterFailure = false
    let app = LorvexApp()
    app.launchArguments = [
      "-setupCompleted", "YES", "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
      "-lorvexSeedSampleData", "-lorvexOpenURL", "lorvex://findtask/Submit%20the%20weekly%20timesheet",
    ]
    app.launch()
    let due = app.buttons["task.detail.row.due"]
    XCTAssertTrue(due.waitForExistence(timeout: 15))
    let deadline = due.label
    let plan = app.buttons["task.detail.row.doOn"]
    XCTAssertTrue(plan.waitForExistence(timeout: 5))
    XCTAssertEqual(plan.frame.midY, due.frame.midY, accuracy: 1)
    XCTAssertLessThanOrEqual(plan.frame.maxX, due.frame.minX)
    XCTAssertGreaterThanOrEqual(plan.frame.height.rounded(), 44)
    XCTAssertGreaterThanOrEqual(due.frame.height.rounded(), 44)
    attach(app, "Plan beside deadline")
    let choose = app.buttons["task.field.day.1"]
    let clear = app.buttons["task.field.day.clear"]
    let remove = app.buttons["task.field.time.remove"]
    let save = app.buttons["task.field.done"]
    func openPlan() {
      for _ in 0..<4 where !plan.isHittable { app.swipeUp() }
      plan.tap()
      XCTAssertTrue(choose.waitForExistence(timeout: 8))
    }
    openPlan()
    choose.tap()
    let add = app.buttons["task.field.time.add"]
    XCTAssertTrue(add.waitForExistence(timeout: 8))
    add.tap()
    XCTAssertTrue(remove.waitForExistence(timeout: 8))
    attach(app, "Time on the planned day")
    save.tap()
    XCTAssertTrue(save.waitForNonExistence(timeout: 8))
    XCTAssertTrue(plan.waitForExistence(timeout: 8))
    XCTAssertFalse(plan.frame.intersects(due.frame))
    attach(app, "Plan with time and separate deadline")
    openPlan()
    XCTAssertTrue(remove.waitForExistence(timeout: 8))
    clear.tap()
    XCTAssertTrue(remove.waitForNonExistence(timeout: 8))
    save.tap()
    XCTAssertTrue(save.waitForNonExistence(timeout: 8))
    XCTAssertEqual(due.label, deadline)
    XCTAssertTrue(plan.label.localizedCaseInsensitiveContains("set date"), plan.label)
  }

  @MainActor
  private func captureAndOpen(_ name: String, in app: XCUIApplication) -> XCUIElement {
    let capture = app.buttons["Capture"].firstMatch
    XCTAssertTrue(capture.waitForExistence(timeout: 15))
    capture.tap()
    let field = app.descendants(matching: .any).matching(identifier: "mobileCapture.title").firstMatch
    XCTAssertTrue(field.waitForExistence(timeout: 10))
    app.typeText(name)
    XCTAssertEqual(field.value as? String, name, "Capture must preserve character order before saving")
    app.buttons["mobileCapture.confirm"].tap()
    let open = app.buttons["capture.receipt.button"]
    XCTAssertTrue(open.waitForExistence(timeout: 10))
    open.tap()
    XCTAssertTrue(app.showsTask(name, timeout: 10))
    return app.taskTitle
  }

  @MainActor
  func testWorkingHoursFieldEditsMinutes() {
    continueAfterFailure = false
    let app = LorvexApp()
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

  /// A list's page ends with what else the list holds, a page above it.
  @MainActor
  func testWideListPreviewsTheFirstTaskAndKeepsMyChoiceThroughHistory() throws {
    try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad)
    let app = launchTasksHome()
    try XCTSkipUnless(app.frame.width >= 700)
    app.buttons["mobileTasks.list.inbox"].tap()
    let rows = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'mobile.tasks.selectable.'"))
    let second = rows.element(boundBy: 1)
    XCTAssertTrue(second.waitForExistence(timeout: 10))
    let first = rows.element(boundBy: 0)
    attach(app, "Inbox at entry")
    XCTAssertTrue(app.showsTask("Reply to the investor update email", timeout: 6))
    XCTAssertGreaterThan(app.taskTitle.frame.minX, first.frame.maxX)
    XCTAssertTrue(first.isSelected)
    XCTAssertFalse(second.isSelected)
    attach(app, "First preview")
    second.tap()
    XCTAssertTrue(app.showsTask("Read the GRPO paper", timeout: 6))
    attach(app, "My choice")

    let select = app.buttons["mobileTasks.batch.toggle"]
    select.tap()
    XCTAssertTrue(app.taskTitle.waitForNonExistence(timeout: 5))
    XCTAssertFalse(app.buttons["mobileTasks.batch.complete"].isEnabled)
    attach(app, "Batch mode")
    select.tap()
    XCTAssertTrue(app.showsTask("Read the GRPO paper", timeout: 6))

    let completed = app.buttons["mobileTasks.listHistory.completed"]
    openInboxRow(completed, in: app)
    XCTAssertTrue(app.navigationBars["Completed"].waitForExistence(timeout: 8))
    XCTAssertTrue(app.buttons["task.detail.reopen"].waitForExistence(timeout: 6))
    XCTAssertFalse(app.buttons["task.detail.complete"].exists)
    attach(app, "History preview")
    app.navigationBars["Completed"].backButton.tap()
    XCTAssertTrue(app.showsTask("Read the GRPO paper", timeout: 8))
    XCTAssertTrue(second.isSelected)
    XCTAssertFalse(first.isSelected)
    attach(app, "Returned to my choice")
  }

  @MainActor
  func testAListOpensItsCompletedTasksAndComesBack() {
    let app = launchTasksHome()
    let inbox = app.buttons.matching(
      NSPredicate(format: "identifier BEGINSWITH 'mobileTasks.list.' AND label BEGINSWITH 'Inbox'")
    ).firstMatch
    XCTAssertTrue(inbox.waitForExistence(timeout: 10))
    inbox.tap()
    let completed = app.buttons["mobileTasks.listHistory.completed"]
    openInboxRow(completed, in: app)
    XCTAssertTrue(app.navigationBars["Completed"].waitForExistence(timeout: 8))
    let sent = app.descendants(matching: .any).matching(
      NSPredicate(
        format:
          "(identifier BEGINSWITH 'mobile.task.row.' OR identifier BEGINSWITH 'mobile.tasks.selectable.') AND label CONTAINS 'Send the weekly status update'"
      )
    ).firstMatch
    XCTAssertTrue(sent.waitForExistence(timeout: 8))
    XCTAssertFalse(sent.label.contains("Inbox"), sent.label)
    attach(app, "Completed tasks of a list")
    app.navigationBars["Completed"].backButton.tap()
    XCTAssertTrue(app.navigationBars["Inbox"].waitForExistence(timeout: 8))
    XCTAssertTrue(completed.exists)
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
