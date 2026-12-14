import XCTest

/// Drives sheets that save and close, and a confirmation dialog, with the
/// app's animations slowed eight times (`-lorvexSlowAnimations 8`), for
/// `script/ios_sim_record_dismissals.sh`. That script records the simulator's
/// screen while each test runs and tiles the frames after every
/// `DISMISSAL_MARK <name> <time>` line a test prints, the moment just before
/// the tap that closes or opens something. The recording is the result: a
/// closing sheet should show what it showed when it was confirmed, with its
/// confirm button still busy, and a create sheet opened after a save should
/// open empty. The tests assert only that each step could be driven.
final class SheetDismissalRecordingTests: XCTestCase {
  @MainActor
  private func launch(opening url: String) -> XCUIApplication {
    continueAfterFailure = false
    let app = XCUIApplication()
    app.launchArguments = [
      "-setupCompleted", "YES", "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
      "-lorvexSeedSampleData", "-lorvexPreviewNow", "11:20", "-lorvexSlowAnimations", "8",
      "-lorvexOpenURL", url,
    ]
    app.launch()
    return app
  }

  @MainActor
  private func element(_ app: XCUIApplication, _ identifier: String) -> XCUIElement {
    app.descendants(matching: .any).matching(identifier: identifier).firstMatch
  }

  /// Types `text` into the field, then taps `confirm` after a pause that
  /// leaves the filled sheet on screen, and waits while the sheet closes.
  @MainActor
  private func fill(
    _ app: XCUIApplication, field: String, with text: String, thenTap confirm: String
  ) {
    let input = element(app, field)
    XCTAssertTrue(input.waitForExistence(timeout: 30), app.debugDescription)
    input.tap()
    input.typeText(text)
    markAndTap(app, element(app, confirm))
  }

  /// Prints the mark named `name`, taps `button`, and waits while the sheet
  /// it closes or opens slides.
  @MainActor
  private func markAndTap(_ app: XCUIApplication, _ button: XCUIElement, name: String = "close") {
    XCTAssertTrue(button.waitForExistence(timeout: 30), app.debugDescription)
    Thread.sleep(forTimeInterval: 1)
    print("DISMISSAL_MARK \(name) \(Date().timeIntervalSince1970)")
    button.tap()
    Thread.sleep(forTimeInterval: 6)
  }

  @MainActor
  func testCaptureAdd() {
    let app = launch(opening: "lorvex://sheet/capture")
    fill(app, field: "mobileCapture.title", with: "Pick up the dry cleaning", thenTap: "mobileCapture.confirm")
  }

  @MainActor
  func testNewListCreateThenDeleteDialog() {
    let app = launch(opening: "lorvex://sheet/newlist")
    fill(app, field: "mobileCreateList.name", with: "Groceries", thenTap: "mobileCreateList.confirm")
    // The new list is empty, so its menu offers Delete List and its dialog.
    let actions = element(app, "mobileTasks.list.actions")
    XCTAssertTrue(actions.waitForExistence(timeout: 30), app.debugDescription)
    actions.tap()
    element(app, "mobileTasks.list.delete").tap()
    XCTAssertTrue(app.staticTexts["Delete this list?"].waitForExistence(timeout: 30), app.debugDescription)
    // A tap outside the dialog closes it without deleting.
    Thread.sleep(forTimeInterval: 1)
    print("DISMISSAL_MARK dialog \(Date().timeIntervalSince1970)")
    app.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.6)).tap()
    Thread.sleep(forTimeInterval: 5)
  }

  @MainActor
  func testNewListCreateThenOpenAgain() {
    let app = launch(opening: "lorvex://sheet/newlist")
    fill(app, field: "mobileCreateList.name", with: "Groceries", thenTap: "mobileCreateList.confirm")
    // The create opened the new list; back on Tasks, New List opens again.
    let back = app.navigationBars.buttons.element(boundBy: 0)
    XCTAssertTrue(back.waitForExistence(timeout: 30), app.debugDescription)
    back.tap()
    markAndTap(app, element(app, "mobileTasks.newList"), name: "open")
  }

  @MainActor
  func testEditListSave() {
    let app = launch(opening: "lorvex://sheet/editlist")
    fill(app, field: "mobileEditList.name", with: " renamed", thenTap: "mobileEditList.confirm")
  }

  @MainActor
  func testNewHabitCreate() {
    let app = launch(opening: "lorvex://sheet/newhabit")
    fill(app, field: "mobileCreateHabit.name", with: "Stretch", thenTap: "mobileCreateHabit.confirm")
  }

  @MainActor
  func testNewEventCreate() {
    let app = launch(opening: "lorvex://sheet/event")
    fill(
      app, field: "mobileCreateCalendarEvent.title", with: "Dentist",
      thenTap: "mobileCreateCalendarEvent.confirm")
  }

  @MainActor
  func testMemoryComposerSave() {
    let app = launch(opening: "lorvex://memorycomposer/filled")
    markAndTap(app, element(app, "mobileMemory.save"))
  }

  @MainActor
  func testEditTaskSave() {
    let app = launch(opening: "lorvex://firsttask/edit")
    markAndTap(app, app.navigationBars.buttons["Save"].firstMatch)
  }
}
