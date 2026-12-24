import XCTest

final class SheetErrorTests: XCTestCase {
  /// The alert belongs to the page under the sheet. The sheet stays open after a refused save, so
  /// the reason has to appear over it.
  @MainActor
  func testARefusedSaveSaysWhyOverItsSheet() {
    continueAfterFailure = false
    let app = LorvexApp()
    app.launchArguments = [
      "-setupCompleted", "YES", "-lorvexSeedSampleData", "-lorvexOpenURL", "lorvex://sheet/event",
      "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
    ]
    app.launch()
    let title = app.descendants(matching: .any)["mobileCreateCalendarEvent.title"].firstMatch
    XCTAssertTrue(title.waitForExistence(timeout: 20), app.debugDescription)
    title.tap()
    // An event's title holds 1,000 characters.
    title.typeText(String(repeating: "word ", count: 210))
    app.buttons["mobileCreateCalendarEvent.confirm"].tap()
    let alert = app.alerts.firstMatch
    let shown = alert.waitForExistence(timeout: 8)
    let image = XCTAttachment(screenshot: app.screenshot())
    image.name = "Refused save"
    image.lifetime = .keepAlways
    add(image)
    XCTAssertTrue(shown, app.debugDescription)
    alert.buttons.firstMatch.tap()
    XCTAssertTrue(title.exists)
  }
}
