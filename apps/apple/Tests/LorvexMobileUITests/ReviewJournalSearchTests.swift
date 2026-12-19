import XCTest

final class ReviewJournalSearchTests: XCTestCase {
  @MainActor func testEditingAWeekSearchResultCanRemoveItsMatch() throws {
    continueAfterFailure = false
    let app = XCUIApplication()
    app.launchArguments = ["-setupCompleted", "YES", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
    app.launch()
    let tab = app.buttons["Review"].firstMatch
    XCTAssertTrue(tab.waitForExistence(timeout: 12))
    tab.tap()
    let note = app.textFields["review.daily.summary"]
    XCTAssertTrue(note.waitForExistence(timeout: 8))
    let phrase = "Map" + String(UUID().uuidString.prefix(6))
    note.tap()
    note.typeText(phrase)
    let textWithPhrase = try XCTUnwrap(note.value as? String)
    XCTAssertTrue(textWithPhrase.contains(phrase))
    app.buttons["Week"].firstMatch.tap()
    app.buttons["review.search.open"].tap()
    let field = app.descendants(matching: .any)["review.search.field"].firstMatch
    field.tap()
    field.typeText(phrase)
    let match = app.buttons.matching(
      NSPredicate(
        format:
          "identifier BEGINSWITH 'review.search.day.' AND label CONTAINS %@", phrase)
    ).firstMatch
    XCTAssertTrue(match.waitForExistence(timeout: 8))
    match.tap()
    app.buttons["review.search.edit"].tap()
    XCTAssertTrue(note.waitForExistence(timeout: 8))
    note.tap()
    XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5))
    note.tap(withNumberOfTaps: 3, numberOfTouches: 1)
    let original = textWithPhrase.replacingOccurrences(of: phrase, with: "")
    app.typeText(original.isEmpty ? XCUIKeyboardKey.delete.rawValue : original)
    XCTAssertFalse((note.value as? String)?.contains(phrase) == true, note.debugDescription)
    app.buttons["review.search.back"].tap()
    XCTAssertTrue(field.waitForExistence(timeout: 8))
    XCTAssertEqual(field.value as? String, phrase)
    let empty = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", phrase)).firstMatch
    XCTAssertTrue(empty.waitForExistence(timeout: 8))
    XCTAssertFalse(match.exists)
    app.buttons["review.search.close"].tap()
    XCTAssertTrue(note.waitForExistence(timeout: 8))
    XCTAssertFalse((note.value as? String)?.contains(phrase) == true)
  }

  @MainActor func testFindAndEditYesterdaysEntryFromToday() throws {
    continueAfterFailure = false
    XCUIDevice.shared.orientation = .portrait
    let app = XCUIApplication()
    app.launchArguments = ["-setupCompleted", "YES", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
    app.launch()
    let review = app.buttons["Review"].firstMatch
    XCTAssertTrue(review.waitForExistence(timeout: 12))
    review.tap()

    let header = app.buttons["review.day.date"]
    XCTAssertTrue(header.waitForExistence(timeout: 8))
    header.tap()
    let yesterday = app.buttons["Yesterday"]
    XCTAssertTrue(yesterday.waitForExistence(timeout: 5))
    yesterday.tap()
    let note = app.textFields["review.daily.summary"]
    XCTAssertTrue(note.waitForExistence(timeout: 5))
    let phrase = "Tile " + String(UUID().uuidString.prefix(6))
    note.tap()
    note.typeText(phrase)
    app.buttons["review.day.returnToday"].tap()

    let openSearch = app.buttons["review.search.open"]
    XCTAssertTrue(openSearch.waitForExistence(timeout: 8), app.debugDescription)
    openSearch.tap()
    let field = app.descendants(matching: .any)["review.search.field"].firstMatch
    XCTAssertTrue(field.waitForExistence(timeout: 5), app.debugDescription)
    field.tap()
    let missingPhrase = String(UUID().uuidString.prefix(8))
    field.typeText(missingPhrase)
    let emptyMessage = app.staticTexts.matching(
      NSPredicate(
        format: "label CONTAINS %@", missingPhrase)
    ).firstMatch
    XCTAssertTrue(emptyMessage.waitForExistence(timeout: 8))
    app.buttons["review.search.clear"].tap()
    field.typeText(phrase)
    let match = app.buttons.matching(
      NSPredicate(
        format: "identifier BEGINSWITH 'review.search.day.' AND label CONTAINS %@", phrase)
    ).firstMatch
    XCTAssertTrue(match.waitForExistence(timeout: 8))
    match.tap()
    let edit = app.buttons["review.search.edit"]
    XCTAssertTrue(edit.waitForExistence(timeout: 5))
    edit.tap()

    XCTAssertTrue(app.buttons["review.day.returnToday"].waitForExistence(timeout: 8))
    XCTAssertTrue((note.value as? String)?.contains(phrase) == true)
    note.tap()
    let amendment = "Kiln " + String(UUID().uuidString.prefix(6))
    note.typeText(amendment)
    let results = app.buttons["review.search.back"]
    XCTAssertTrue(results.isHittable)
    XCTAssertGreaterThanOrEqual(results.frame.height, 44)
    results.tap()
    XCTAssertTrue(field.waitForExistence(timeout: 8))
    XCTAssertEqual(field.value as? String, phrase)
    XCTAssertTrue(match.waitForExistence(timeout: 8))
    XCTAssertTrue(match.label.contains(amendment))
    XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 5))
    match.tap()
    edit.tap()
    let returnToday = app.buttons["review.day.returnToday"]
    returnToday.tap()
    XCTAssertTrue(returnToday.waitForNonExistence(timeout: 8))
    header.tap()
    XCTAssertTrue(yesterday.waitForExistence(timeout: 5))
    yesterday.tap()
    let saved = NSPredicate(format: "value CONTAINS %@", amendment)
    let expectation = XCTNSPredicateExpectation(predicate: saved, object: note)
    XCTAssertEqual(XCTWaiter.wait(for: [expectation], timeout: 8), .completed)
  }
}
