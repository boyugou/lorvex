import XCTest

/// Run each scenario with a fresh simulator store.
final class TodayTaskPickerTests: XCTestCase {
  @MainActor
  func testPlanFromEmptyTodayCancelUndoAndReopen() throws {
    continueAfterFailure = false
    let app = LorvexApp()
    app.launchArguments = ["-setupCompleted", "YES", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
    app.launch()
    let title = "Read the field notes " + UUID().uuidString.prefix(5)
    app.buttons["Capture"].firstMatch.tap()
    let field = app.descendants(matching: .any).matching(identifier: "mobileCapture.title").firstMatch
    field.tap()
    field.typeText(title)
    XCTAssertEqual(field.value as? String, String(title))
    app.buttons["mobileCapture.confirm"].tap()
    let captureSaved = NSPredicate(format: "exists == false OR value != %@", String(title))
    XCTAssertEqual(
      XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: captureSaved, object: field)], timeout: 10), .completed)
    let choose = app.buttons["today.chooseTask"]
    XCTAssertTrue(choose.waitForExistence(timeout: 10))
    // Start from a saved Inbox item, including on a first launch when the
    // capture sheet can still be finishing its dismissal.
    app.terminate()
    app.launch()
    app.buttons["Tasks"].firstMatch.tap()
    let inbox = app.descendants(matching: .any).matching(identifier: "mobileTasks.list.inbox").firstMatch
    if inbox.waitForExistence(timeout: 3) { inbox.tap() }
    let fromInbox = app.descendants(matching: .any).matching(
      NSPredicate(
        format:
          "(identifier BEGINSWITH 'mobile.task.row.' OR identifier BEGINSWITH 'mobile.tasks.selectable.') AND label BEGINSWITH %@",
        title
      )
    ).firstMatch
    XCTAssertTrue(fromInbox.waitForExistence(timeout: 8), app.debugDescription)
    fromInbox.tap()
    app.buttons["task.detail.add"].tap()
    app.buttons["Due"].tap()
    app.buttons["task.field.day.1"].tap()
    app.buttons["task.field.done"].tap()
    XCTAssertTrue(app.buttons["task.detail.row.due"].label.localizedCaseInsensitiveContains("tomorrow"))
    app.terminate()
    app.launch()

    XCTAssertTrue(choose.waitForExistence(timeout: 10), app.debugDescription)
    attach(app, "A free day with an unplanned task")
    choose.tap()
    let row = app.buttons.matching(
      NSPredicate(format: "identifier BEGINSWITH 'today.chooseTask.row.' AND label CONTAINS %@", title)
    ).firstMatch
    XCTAssertTrue(row.waitForExistence(timeout: 8), app.debugDescription)
    XCTAssertTrue(row.label.localizedCaseInsensitiveContains("tomorrow"), row.label)
    app.buttons["Cancel"].firstMatch.tap()
    XCTAssertTrue(choose.waitForExistence(timeout: 8))
    choose.tap()
    XCTAssertTrue(row.waitForExistence(timeout: 8))
    attach(app, "Choose a task for today")
    row.tap()
    let undo = app.buttons["mobile.undo.button"]
    XCTAssertTrue(undo.waitForExistence(timeout: 8), app.debugDescription)
    undo.tap()
    XCTAssertTrue(choose.waitForExistence(timeout: 8))
    choose.tap()
    XCTAssertTrue(row.waitForExistence(timeout: 8))
    row.tap()
    XCTAssertTrue(undo.waitForExistence(timeout: 8))

    app.terminate()
    app.launch()
    let planned = app.buttons.matching(
      NSPredicate(format: "label BEGINSWITH %@", title)
    ).firstMatch
    XCTAssertTrue(planned.waitForExistence(timeout: 10), app.debugDescription)
    XCTAssertFalse(choose.exists)
    attach(app, "The same task on Today after reopening")
    planned.tap()
    let deadline = app.buttons["task.detail.row.due"]
    XCTAssertTrue(deadline.waitForExistence(timeout: 8))
    XCTAssertTrue(deadline.label.localizedCaseInsensitiveContains("tomorrow"), deadline.label)
  }

  @MainActor
  func testNewTaskForTodayAndUndatedCapture() throws {
    continueAfterFailure = false
    let app = LorvexApp()
    app.launchArguments = ["-setupCompleted", "YES", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
    app.launch()
    let field = app.descendants(matching: .any).matching(identifier: "mobileCapture.title").firstMatch
    let day = app.buttons["mobileCapture.day"]
    let newTask = app.buttons["today.newTask"]
    let capture = app.buttons["Capture"].firstMatch
    capture.tap()
    field.tap()
    field.typeText("Unscheduled reading")
    app.buttons["mobileCapture.confirm"].tap()
    XCTAssertTrue(day.waitForNonExistence(timeout: 8))
    XCTAssertTrue(newTask.waitForExistence(timeout: 8))
    XCTAssertTrue(app.buttons["today.chooseTask"].waitForExistence(timeout: 8))
    newTask.tap()
    XCTAssertTrue(day.waitForExistence(timeout: 8))
    XCTAssertEqual(day.value as? String, "Today")
    app.buttons["mobileCapture.cancel"].tap()
    XCTAssertTrue(day.waitForNonExistence(timeout: 8))
    capture.tap()
    XCTAssertTrue(day.waitForExistence(timeout: 8))
    XCTAssertEqual(day.value as? String, "No Date")
    app.buttons["mobileCapture.cancel"].tap()
    XCTAssertTrue(day.waitForNonExistence(timeout: 8))

    newTask.tap()
    let title = "Write outline " + UUID().uuidString.prefix(5)
    field.tap()
    field.typeText(title)
    attach(app, "Capture with Today selected")
    app.buttons["mobileCapture.confirm"].tap()
    let task = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", title)).firstMatch
    XCTAssertTrue(task.waitForExistence(timeout: 10), app.debugDescription)
    XCTAssertFalse(newTask.exists)
    app.terminate()
    app.launch()
    XCTAssertTrue(task.waitForExistence(timeout: 10))
  }

  @MainActor
  func testKeepPlanningAfterTheFirstTaskAndUndoTogether() {
    continueAfterFailure = false
    let app = LorvexApp()
    app.launchArguments = ["-setupCompleted", "NO", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
    app.launch()
    let first = app.textFields["today.firstTask.title"].firstMatch
    XCTAssertTrue(first.waitForExistence(timeout: 15))
    first.tap()
    first.typeText("Finish the outline")
    app.buttons["today.firstTask.add"].firstMatch.tap()
    let plan = app.buttons["today.plan.menu"].firstMatch
    XCTAssertTrue(plan.waitForExistence(timeout: 12))
    let draft = app.descendants(matching: .any).matching(identifier: "mobileCapture.title").firstMatch
    for line in ["Review slides 30 min", "Send notes 15 min"] {
      app.buttons["Capture"].firstMatch.tap()
      XCTAssertTrue(draft.waitForExistence(timeout: 8))
      draft.tap()
      draft.typeText(line)
      app.buttons["mobileCapture.confirm"].tap()
      XCTAssertTrue(draft.waitForNonExistence(timeout: 10))
    }
    attach(app, "Today with a first task")
    plan.tap()
    let existing = app.buttons["Choose Existing Task"].firstMatch
    XCTAssertTrue(existing.waitForExistence(timeout: 6))
    attach(app, "Plan menu")
    existing.tap()
    let select = app.buttons["today.chooseTask.select"]
    XCTAssertTrue(select.waitForExistence(timeout: 8))
    let rows = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'today.chooseTask.row.'"))
    XCTAssertEqual(rows.count, 2)
    attach(app, "Choose existing tasks")
    select.tap()
    rows.element(boundBy: 0).tap()
    rows.element(boundBy: 1).tap()
    let add = app.buttons["today.chooseTask.add"]
    XCTAssertTrue(add.waitForExistence(timeout: 5))
    XCTAssertTrue(
      app.staticTexts.matching(
        NSPredicate(
          format: "label CONTAINS '2 selected' AND label CONTAINS '45'")
      ).firstMatch.waitForExistence(timeout: 5))
    attach(app, "Two selected")
    add.tap()
    let undo = app.buttons["mobile.undo.button"]
    XCTAssertTrue(undo.waitForExistence(timeout: 8))
    // The offer leaves after ten seconds, which a picture can use up on a slow machine.
    undo.tap()
    XCTAssertTrue(undo.waitForNonExistence(timeout: 8))
    plan.tap()
    XCTAssertTrue(existing.wait(for: \.isEnabled, toEqual: true, timeout: 8))
    existing.tap()
    XCTAssertTrue(select.waitForExistence(timeout: 8))
    XCTAssertEqual(rows.count, 2)
    rows.firstMatch.tap()
    XCTAssertTrue(undo.waitForExistence(timeout: 8))
    // It leaves time to read it, and a swipe down clears it sooner.
    let message = undo.coordinate(withNormalizedOffset: CGVector(dx: -1, dy: 0.5))
    XCTAssertFalse(undo.waitForNonExistence(timeout: 6))
    message.press(forDuration: 0.05, thenDragTo: message.withOffset(CGVector(dx: 0, dy: 90)))
    XCTAssertTrue(undo.waitForNonExistence(timeout: 1))
    XCTAssertEqual(app.state, .runningForeground)
  }

  @MainActor
  private func attach(_ app: XCUIApplication, _ name: String) {
    let shot = XCTAttachment(screenshot: app.screenshot())
    shot.name = name
    shot.lifetime = .keepAlways
    add(shot)
  }
}
