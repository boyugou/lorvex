import XCTest

final class TaskListContextTests: XCTestCase {
  @MainActor
  private func launch(_ scope: String) -> XCUIApplication {
    continueAfterFailure = false
    let app = LorvexApp()
    app.launchArguments = [
      "-setupCompleted", "YES", "-lorvexSeedSampleData", "-lorvexOpenURL", "lorvex://taskscope/\(scope)",
      "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
    ]
    app.launch()
    return app
  }

  @MainActor
  private func row(_ title: String, in app: XCUIApplication) -> XCUIElement {
    app.buttons.matching(
      NSPredicate(
        format:
          "(identifier BEGINSWITH 'mobile.task.row.' OR identifier BEGINSWITH 'mobile.tasks.selectable.') AND label BEGINSWITH %@",
        title)
    ).firstMatch
  }

  @MainActor
  func testCompletedCheckReopensOnlyItsTask() throws {
    let app = launch("completed")
    app.waitForTaskScope()
    let name = "Book the dentist appointment"
    let done = row(name, in: app)
    let other = row("Send the weekly status update", in: app)
    XCTAssertTrue(done.waitForExistence(timeout: 12))
    XCTAssertTrue(other.waitForExistence(timeout: 6))
    XCTAssertTrue(done.label.localizedCaseInsensitiveContains("today"), done.label)
    XCTAssertTrue(done.label.contains("Inbox"), done.label)
    let id = try XCTUnwrap(done.identifier.split(separator: ".").last.map(String.init))
    let check = app.buttons["mobile.task.complete." + id].firstMatch
    XCTAssertTrue(check.isEnabled)
    XCTAssertTrue(check.label.contains(name), check.label)
    XCTAssertTrue(check.label.contains("Inbox"), check.label)
    check.tap()
    XCTAssertTrue(done.waitForNonExistence(timeout: 8))
    XCTAssertTrue(other.exists)
  }

  @MainActor
  func testMixedRowsAndTheirSelectionNameTheList() {
    let app = launch("all")
    let select = app.waitForTaskScope()
    let task = row("Review the Q3 planning doc", in: app)
    XCTAssertTrue(task.waitForExistence(timeout: 12))
    XCTAssertTrue(task.label.contains("Work"), task.label)
    let home = row("Reply to the investor update email", in: app)
    XCTAssertTrue(home.label.contains("Inbox"), home.label)
    let id = task.identifier.split(separator: ".").last.map(String.init) ?? ""
    select.tap()
    let choice = app.buttons["mobile.tasks.selectable." + id].firstMatch
    XCTAssertTrue(choice.waitForExistence(timeout: 6))
    XCTAssertTrue(choice.label.contains("Work"), choice.label)
    choice.tap()
    XCTAssertTrue(choice.isSelected)
  }
}
