import XCTest

final class SheetErrorTests: XCTestCase {
  /// An alert of the page under the sheet closed the sheet, and the words went with it.
  @MainActor
  func testARefusedSaveKeepsTheSheetAndSaysWhy() {
    checkARefusal(of: "event", field: "mobileCreateCalendarEvent.title", save: "mobileCreateCalendarEvent.confirm")
  }

  /// The app's shell attaches this sheet itself, outside the pages.
  @MainActor
  func testARefusedCaptureKeepsTheSheetAndSaysWhy() {
    checkARefusal(of: "capture", field: "mobileCapture.title", save: "mobileCapture.confirm")
  }

  @MainActor
  private func checkARefusal(of sheet: String, field: String, save: String) {
    continueAfterFailure = false
    let app = LorvexApp()
    app.launchArguments = [
      "-setupCompleted", "YES", "-lorvexSeedSampleData", "-lorvexOpenURL", "lorvex://sheet/\(sheet)",
      "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
    ]
    app.launch()
    let title = app.descendants(matching: .any)[field].firstMatch
    XCTAssertTrue(title.waitForExistence(timeout: 20), app.debugDescription)
    title.tap()
    // A title holds 1,000 characters.
    title.typeText(String(repeating: "word ", count: 210))
    app.buttons[save].tap()
    let alert = app.alerts.firstMatch
    let shown = alert.waitForExistence(timeout: 8)
    let image = XCTAttachment(screenshot: app.screenshot())
    image.name = "Refused \(sheet)"
    image.lifetime = .keepAlways
    add(image)
    XCTAssertTrue(shown, app.debugDescription)
    alert.buttons.firstMatch.tap()
    XCTAssertTrue(alert.waitForNonExistence(timeout: 5))
    XCTAssertTrue(title.exists, app.debugDescription)
  }
}
