import XCTest

/// Fields that grow with their text, written in until they are many lines long: what was written
/// stays above the keyboard.
@MainActor
final class GrowingFieldTests: XCTestCase {
  func testNotesOfATask() {
    write(
      in: "task.detail.notes.editor", opening: "lorvex://firsttask/compose/notes", showing: 280, opensFocused: true)
  }

  /// This field stops growing at six lines and scrolls its own text from there.
  func testNotesOfAnEvent() {
    // Open the editor directly. A timed switch from Calendar can race the first tab presentation.
    write(
      in: "mobileEditCalendarEvent.notes",
      opening: "lorvex://sheet/eventdetail/optional-end-edit", showing: 110)
  }

  func testAMemory() {
    write(in: "mobileMemory.content", opening: "lorvex://memorycomposer", showing: 240)
  }

  /// The system tells of a field only the part that shows, so its height says how much of it does.
  private func write(in identifier: String, opening url: String, showing height: CGFloat, opensFocused: Bool = false) {
    continueAfterFailure = false
    let app = LorvexApp()
    app.launchArguments = [
      "-setupCompleted", "YES", "-lorvexSeedSampleData", "-lorvexOpenURL", url,
      "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
    ]
    app.launch()
    // Compose opens the task notes with the keyboard up. The placeholder
    // can inherit the same identifier while the field is still empty.
    let field =
      opensFocused ? app.textViews[identifier].firstMatch : app.descendants(matching: .any)[identifier].firstMatch
    XCTAssertTrue(field.waitForExistence(timeout: LorvexApp.seededDestinationTimeout), app.debugDescription)
    if !opensFocused {
      for _ in 0..<4 where !field.isHittable { app.swipeUp() }
      field.tap()
    }
    let keyboard = app.keyboards.firstMatch
    XCTAssertTrue(keyboard.waitForExistence(timeout: 8))
    app.typeText(String(repeating: "Bring the blue folder and the keys to the room. ", count: 12))
    // A single accessibility lookup on a busy simulator can outlast the
    // settling wait. Judge the geometry, and read each frame once per sample.
    let shown = NSPredicate { _, _ in
      guard let text = try? field.snapshot().frame, text.height >= height,
        let keys = try? keyboard.snapshot().frame
      else { return false }
      return text.maxY < keys.minY
    }
    _ = XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: shown, object: nil)], timeout: 5)
    let picture = XCTAttachment(screenshot: app.screenshot())
    picture.name = "Written: \(identifier)"
    picture.lifetime = .keepAlways
    add(picture)
    let text = field.frame
    let keys = keyboard.frame
    XCTAssertGreaterThanOrEqual(text.height, height)
    XCTAssertLessThan(text.maxY, keys.minY, "field \(text), keyboard \(keys)")
  }
}
