import XCTest

@MainActor
final class HabitCatalogTests: XCTestCase {
  func testCheckInAndResetFromCatalog() {
    continueAfterFailure = false
    let app = XCUIApplication()
    app.launchArguments = [
      "-setupCompleted", "YES", "-lorvexSeedSampleData", "-lorvexOpenURL", "lorvex://tab/habits",
      "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
    ]
    app.launch()
    let header = app.descendants(matching: .any).matching(identifier: "mobileHabits.progress").firstMatch
    XCTAssertTrue(header.waitForExistence(timeout: 15))
    XCTAssertTrue(header.label.contains("2/4"), header.label)
    let ring = app.buttons["Complete Meditate"]
    XCTAssertTrue(ring.waitForExistence(timeout: 5))
    ring.tap()
    let reset = app.buttons["Reset Meditate"]
    XCTAssertTrue(reset.waitForExistence(timeout: 8))
    XCTAssertTrue(header.label.contains("3/4"), header.label)
    XCTAssertTrue(reset.wait(for: \.isEnabled, toEqual: true, timeout: 8))
    reset.tap()
    XCTAssertTrue(ring.waitForExistence(timeout: 8))
    XCTAssertTrue(header.label.contains("2/4"), header.label)
    let select = app.buttons["mobileHabits.batch.toggle"]
    select.tap()
    XCTAssertTrue(header.waitForNonExistence(timeout: 5))
    XCTAssertFalse(ring.exists)
    select.tap()
    XCTAssertTrue(header.waitForExistence(timeout: 5))
    XCTAssertTrue(ring.waitForExistence(timeout: 5))
  }
}

@MainActor
final class CatalogBatchSearchTests: XCTestCase {
  func testHabitBatchFollowsSearch() { checkBatch(tab: "habits", prefix: "mobileHabits") }
  func testMemoryBatchFollowsSearch() { checkBatch(tab: "memory", prefix: "mobileMemory") }

  private func checkBatch(tab: String, prefix: String) {
    continueAfterFailure = false
    let app = XCUIApplication()
    app.launchArguments = [
      "-setupCompleted", "YES", "-lorvexSeedSampleData", "-lorvexOpenURL", "lorvex://dest/\(tab)",
      "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
    ]
    app.launch()
    let toggle = app.buttons["\(prefix).batch.toggle"]
    XCTAssertTrue(toggle.waitForExistence(timeout: 15))
    XCTAssertTrue(toggle.wait(for: \.isEnabled, toEqual: true, timeout: 8))
    toggle.tap()
    let rows = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "\(prefix).selectable."))
    XCTAssertTrue(rows.firstMatch.waitForExistence(timeout: 8))
    rows.firstMatch.tap()
    let delete = app.buttons["Delete"].firstMatch
    XCTAssertTrue(delete.waitForExistence(timeout: 5))
    XCTAssertTrue(delete.isEnabled)
    let prompt = app.staticTexts[tab == "habits" ? "Select a Habit" : "Select a Memory"]
    XCTAssertFalse(prompt.exists)
    attach(app, "Selected \(tab)")
    rows.element(boundBy: 1).tap()
    delete.tap()
    let title = app.staticTexts[tab == "habits" ? "Delete selected habits?" : "Delete selected memory?"]
    XCTAssertTrue(title.waitForExistence(timeout: 5))
    attach(app, "Confirm \(tab)")
    let dismiss = app.otherElements["PopoverDismissRegion"]
    if dismiss.exists {
      dismiss.coordinate(withNormalizedOffset: CGVector(dx: 0.12, dy: 0.35)).tap()
    } else {
      app.buttons["Cancel"].tap()
    }
    XCTAssertTrue(title.waitForNonExistence(timeout: 5))
    let search = app.navigationBars.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'search'")).firstMatch
    let field = app.searchFields.firstMatch
    if field.exists && field.isHittable {
      field.tap()
    } else {
      XCTAssertTrue(search.waitForExistence(timeout: 5))
      search.tap()
      XCTAssertTrue(field.waitForExistence(timeout: 8))
    }
    field.typeText("xyz")
    XCTAssertTrue(rows.firstMatch.waitForNonExistence(timeout: 6))
    XCTAssertFalse(prompt.exists)
    attach(app, "Empty \(tab)")
    XCTAssertTrue(delete.waitForNonExistence(timeout: 5))
    field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 3))
    XCTAssertTrue(rows.firstMatch.waitForExistence(timeout: 6))
    XCTAssertFalse(rows.firstMatch.isSelected)
    XCTAssertFalse(delete.exists)
  }

  private func attach(_ app: XCUIApplication, _ title: String) {
    let attachment = XCTAttachment(screenshot: app.screenshot())
    attachment.name = title
    attachment.lifetime = .keepAlways
    add(attachment)
  }
}
