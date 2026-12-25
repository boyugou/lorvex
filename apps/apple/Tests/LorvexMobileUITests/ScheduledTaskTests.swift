import XCTest

final class ScheduledTaskTests: XCTestCase {
  @MainActor
  func testScheduledTimesOpenTheMatchingTask() {
    continueAfterFailure = false
    let app = LorvexApp()
    app.launchArguments = [
      "-setupCompleted", "YES", "-lorvexSeedSampleData", "-lorvexPreviewNow", "11:20",
      "-lorvexOpenURL", "lorvex://taskscope/scheduled", "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
    ]
    app.launch()
    func row(_ title: String) -> XCUIElement {
      app.buttons.matching(
        NSPredicate(
          format:
            "(identifier BEGINSWITH 'mobile.task.row.' OR identifier BEGINSWITH 'mobile.tasks.selectable.') AND label BEGINSWITH %@",
          title)
      ).firstMatch
    }
    let title = "Review the Q3 planning doc"
    let morning = row(title)
    let later = row("Refactor the sync layer")
    XCTAssertTrue(morning.waitForExistence(timeout: 25))
    XCTAssertTrue(later.waitForExistence(timeout: 8))
    XCTAssertLessThan(morning.frame.minY, later.frame.minY)
    for time in ["9:45", "10:30"] {
      XCTAssertEqual(morning.label.components(separatedBy: time).count, 2, morning.label)
    }
    let time = CGVector(dx: 0.92, dy: 0.5)
    let select = app.buttons["mobileTasks.batch.toggle"]
    select.tap()
    let choice = app.buttons.matching(
      NSPredicate(format: "identifier BEGINSWITH 'mobile.tasks.selectable.' AND label BEGINSWITH %@", title)
    ).firstMatch
    XCTAssertTrue(choice.waitForExistence(timeout: 6))
    choice.coordinate(withNormalizedOffset: time).tap()
    XCTAssertTrue(choice.isSelected)
    XCTAssertTrue(app.buttons["mobileTasks.batch.complete"].isEnabled)
    select.tap()
    XCTAssertTrue(morning.waitForExistence(timeout: 6))
    morning.coordinate(withNormalizedOffset: time).tap()
    XCTAssertTrue(app.showsTask(title, timeout: 10))
  }
}
