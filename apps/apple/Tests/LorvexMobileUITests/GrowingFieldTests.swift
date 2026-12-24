import XCTest

/// Fields that grow with their text, written in until they are many lines long: what was written
/// stays above the keyboard.
@MainActor
final class GrowingFieldTests: XCTestCase {
  func testNotesOfATask() {
    write(
      in: "task.detail.notes.editor", opening: ["lorvex://firsttask/compose/notes"], showing: 280, opensFocused: true)
  }

  /// This field stops growing at six lines and scrolls its own text from there.
  func testNotesOfAnEvent() {
    write(
      in: "mobileEditCalendarEvent.notes",
      opening: ["lorvex://tab/calendar", "lorvex://sheet/eventdetail/optional-end-edit"], showing: 110)
  }

  func testAMemory() {
    write(in: "mobileMemory.content", opening: ["lorvex://memorycomposer"], showing: 240)
  }

  /// The system tells of a field only the part that shows, so its height says how much of it does.
  private func write(in identifier: String, opening urls: [String], showing height: CGFloat, opensFocused: Bool = false)
  {
    continueAfterFailure = false
    let app = LorvexApp()
    app.launchArguments = [
      "-setupCompleted", "YES", "-lorvexSeedSampleData", "-lorvexOpenURL", urls[0],
      "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
    ]
    if urls.count > 1 { app.launchArguments += ["-lorvexOpenURLLater", urls[1]] }
    app.launch()
    // Compose opens the task notes with the keyboard up. The placeholder
    // can inherit the same identifier while the field is still empty.
    let field =
      opensFocused ? app.textViews[identifier].firstMatch : app.descendants(matching: .any)[identifier].firstMatch
    XCTAssertTrue(field.waitForExistence(timeout: 20), app.debugDescription)
    if !opensFocused {
      for _ in 0..<4 where !field.isHittable { app.swipeUp() }
      field.tap()
    }
    let keyboard = app.keyboards.firstMatch
    XCTAssertTrue(keyboard.waitForExistence(timeout: 8))
    app.typeText(String(repeating: "Bring the blue folder and the keys to the room. ", count: 12))
    let shown = NSPredicate { _, _ in field.frame.height >= height && field.frame.maxY < keyboard.frame.minY }
    let result = XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: shown, object: nil)], timeout: 5)
    let picture = XCTAttachment(screenshot: app.screenshot())
    picture.name = "Written: \(identifier)"
    picture.lifetime = .keepAlways
    add(picture)
    XCTAssertEqual(result, .completed, "field \(field.frame), keyboard \(keyboard.frame)")
  }
}
