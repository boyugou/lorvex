import XCTest

final class ReviewRatingTests: XCTestCase {
  @MainActor
  func testLeavingWithTheKeyboardOpenKeepsTheLastJournalEditAfterRelaunch() throws {
    continueAfterFailure = false
    let app = XCUIApplication()
    app.launchArguments = ["-setupCompleted", "YES", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
    launchReview(app)
    let note = app.textFields["review.daily.summary"]
    XCTAssertTrue(note.waitForExistence(timeout: 8))
    note.tap()
    let marker = String(UUID().uuidString.prefix(8))
    note.typeText(marker)
    // Leave without tapping Done or waiting for the editor's saved indicator.
    XCUIDevice.shared.press(.home)
    app.terminate()
    launchReview(app)
    XCTAssertTrue(note.waitForExistence(timeout: 8))
    XCTAssertTrue((note.value as? String)?.contains(marker) == true)
  }

  @MainActor
  func testSaveChangeAndClearJournalRatings() throws {
    continueAfterFailure = false
    let app = XCUIApplication()
    let base = ["-setupCompleted", "YES", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
    app.launchArguments = base
    launchReview(app)
    let mood = app.buttons["review.daily.mood"]
    let energy = app.buttons["review.daily.energy"]
    XCTAssertTrue(mood.waitForExistence(timeout: 12))
    XCTAssertGreaterThanOrEqual(mood.frame.height, 44)
    XCTAssertGreaterThanOrEqual(energy.frame.height, 44)
    XCTAssertGreaterThanOrEqual(energy.frame.minY, mood.frame.maxY)
    for level in 1...5 {
      let face = app.buttons["review.daily.mood.quick.\(level)"]
      let charge = app.buttons["review.daily.energy.quick.\(level)"]
      XCTAssertTrue(face.exists && charge.exists)
      XCTAssertEqual(face.frame.midX, charge.frame.midX, accuracy: 1)
      for shortcut in [face, charge] {
        XCTAssertGreaterThanOrEqual(shortcut.frame.width, 44)
        XCTAssertGreaterThanOrEqual(shortcut.frame.height, 44)
      }
    }

    // The note should reach storage while the keyboard is still up.
    let note = app.textFields["review.daily.summary"]
    note.tap()
    XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5))
    let beforeSave = note.frame.minY
    note.typeText("Leave room for a walk. ")
    let editedNote = try XCTUnwrap(note.value as? String)
    XCTAssertTrue(editedNote.contains("Leave room for a walk."))
    let saved = app.descendants(matching: .any).matching(identifier: "review.daily.saved").firstMatch
    XCTAssertTrue(saved.waitForExistence(timeout: 8))
    XCTAssertEqual(saved.label, "Saved")
    let standardHeight = saved.frame.height
    XCTAssertGreaterThan(standardHeight, 0)
    XCTAssertTrue(app.keyboards.firstMatch.exists)
    XCTAssertEqual(note.frame.minY, beforeSave, accuracy: 1)
    launchReview(app)
    XCTAssertTrue(note.waitForExistence(timeout: 8))
    XCTAssertEqual(note.value as? String, editedNote.trimmingCharacters(in: .whitespacesAndNewlines))

    // The shortcuts must act without opening a menu. Starting from a known
    // state also exercises changing and removing a previous choice.
    let good = app.buttons["review.daily.mood.quick.4"]
    let low = app.buttons["review.daily.energy.quick.2"]
    choose("Okay", in: mood, app: app)
    choose("Steady", in: energy, app: app)
    let origin = good.frame.origin
    good.tap()
    low.tap()
    expectRating("Good", in: mood)
    expectRating("Low", in: energy)
    XCTAssertTrue(good.isSelected && low.isSelected)
    XCTAssertEqual(good.frame.origin, origin)
    capture(app, "Feeling and energy below the journal")
    launchReview(app)
    expectRating("Good", in: mood)
    expectRating("Low", in: energy)

    low.tap()
    XCTAssertFalse(low.isSelected)
    choose("Great", in: mood, app: app)
    expectRating("Select", in: energy)
    capture(app, "One rating cleared")

    app.launchArguments = base + ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
    launchReview(app)
    expectRating("Great", in: mood)
    expectRating("Select", in: energy)
    XCTAssertTrue(saved.waitForExistence(timeout: 8))
    XCTAssertGreaterThan(saved.frame.height, standardHeight)
    XCTAssertLessThanOrEqual(saved.frame.maxY, note.frame.minY)
    XCTAssertGreaterThanOrEqual(energy.frame.minY, mood.frame.maxY)
    for _ in 0..<4 where !energy.isHittable { app.swipeUp() }
    capture(app, "Two controls at accessibility text size")
    choose("Full", in: energy, app: app)

    app.launchArguments = base
    launchReview(app)
    expectRating("Full", in: energy)
    #if compiler(>=6.4) && targetEnvironment(simulator)
      if #available(iOS 27, *) { try readRatingsWithVoiceOver(mood) }
    #endif
    choose("Clear", in: energy, app: app)
    choose("Clear", in: mood, app: app)
    launchReview(app)
    expectRating("Select", in: mood)
    expectRating("Select", in: energy)
    capture(app, "Unrated journal")
  }

  @MainActor
  func testOptionalJournalEntrySurvivesRelaunchAndCanBeCleared() throws {
    continueAfterFailure = false
    let app = XCUIApplication()
    app.launchArguments = ["-setupCompleted", "YES", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
    launchReview(app)
    let add = app.buttons["review.daily.add.wins"]
    let field = app.textFields["review.daily.wins"]
    let note = app.textFields["review.daily.summary"]
    XCTAssertTrue(note.waitForExistence(timeout: 10))
    // Other UI tests can leave entries on the simulator. Only an empty day
    // offers to start an entry; a day with even a single rating has its own row.
    let start = app.buttons["review.week.openToday"]
    let week = app.buttons["Week"].firstMatch
    let hasOtherContent =
      (note.value as? String).map { !$0.isEmpty && $0 != note.placeholderValue } == true
      || app.textFields["review.daily.blockers"].exists || app.textFields["review.daily.learnings"].exists
      || (app.buttons["review.daily.mood"].value as? String) != "Select"
      || (app.buttons["review.daily.energy"].value as? String) != "Select"
    if field.exists {
      clearJournalText(field, in: app)
      note.tap()
    }
    let hadBlocker = app.textFields["review.daily.blockers"].exists
    XCTAssertTrue(add.waitForExistence(timeout: 5))
    XCTAssertGreaterThanOrEqual(add.frame.height, 44)
    add.tap()
    XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5))
    app.typeText("Walk")
    let saved = app.descendants(matching: .any)["review.daily.saved"].firstMatch
    XCTAssertTrue(saved.waitForExistence(timeout: 8))

    launchReview(app)
    XCTAssertTrue(field.waitForExistence(timeout: 8))
    XCTAssertEqual(field.value as? String, "Walk")
    XCTAssertFalse(add.exists)
    XCTAssertEqual(app.textFields["review.daily.blockers"].exists, hadBlocker)
    capture(app, "A saved win visible on returning to today")
    week.tap()
    // The entry's own row opens it, including when only an optional field is filled.
    let entries = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "review.week.day."))
    XCTAssertTrue(entries.firstMatch.waitForExistence(timeout: 8))
    XCTAssertFalse(start.exists)
    let todayRow = app.buttons[entries.firstMatch.identifier]
    todayRow.tap()
    XCTAssertTrue(field.waitForExistence(timeout: 8))

    clearJournalText(field, in: app)
    app.typeText("Run")
    XCTAssertEqual(field.value as? String, "Run")
    clearJournalText(field, in: app)
    note.tap()
    XCTAssertTrue(add.waitForExistence(timeout: 5))
    XCTAssertTrue(saved.waitForExistence(timeout: 8))
    launchReview(app)
    XCTAssertTrue(add.waitForExistence(timeout: 8))
    XCTAssertFalse(field.exists)
    week.tap()
    if !hasOtherContent {
      XCTAssertTrue(start.waitForExistence(timeout: 8))
      XCTAssertFalse(todayRow.exists)
      XCTAssertGreaterThanOrEqual(start.frame.height, 44)
      capture(app, "Start today's journal from the week")
      start.tap()
      XCTAssertTrue(note.waitForExistence(timeout: 8))
      XCTAssertFalse(app.buttons["review.day.returnToday"].exists)
    } else {
      XCTAssertTrue(todayRow.waitForExistence(timeout: 8))
      XCTAssertFalse(start.exists)
    }
  }

  @MainActor func testSwitchJournalFieldsWhileWritingALongNote() throws {
    continueAfterFailure = false
    let app = XCUIApplication()
    app.launchArguments = ["-setupCompleted", "YES", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
    launchReview(app)
    let summary = app.textFields["review.daily.summary"]
    XCTAssertTrue(summary.waitForExistence(timeout: 12))
    let unused = ["wins", "blockers"].filter { !app.textFields["review.daily.\($0)"].exists }
    summary.tap()
    let intro = String(UUID().uuidString.prefix(6))
    app.typeText(intro + String(repeating: "\nOne line.", count: 10))
    let menu = app.buttons["review.daily.fieldMenu"]
    XCTAssertTrue(menu.waitForExistence(timeout: 5))
    let done = app.buttons["review.daily.keyboardDone"]
    captureWithKeyboard("Long entry with keyboard")
    XCTAssertGreaterThanOrEqual(menu.frame.height, 44)
    XCTAssertGreaterThanOrEqual(done.frame.height, 44)
    XCTAssertLessThanOrEqual(summary.frame.maxY, menu.frame.minY - 4)
    XCTAssertGreaterThanOrEqual(summary.frame.minY, app.segmentedControls["review.mode.picker"].frame.maxY)
    menu.tap()
    let learnings = app.buttons["review.daily.jump.learnings"]
    XCTAssertTrue(learnings.waitForExistence(timeout: 4), app.debugDescription)
    captureWithKeyboard("Prompt menu")
    learnings.tap()
    let field = app.textFields["review.daily.learnings"]
    XCTAssertTrue(field.waitForExistence(timeout: 5))
    let answer = String(UUID().uuidString.prefix(6))
    app.typeText(answer)
    expectJournalText(field, contains: answer)
    XCTAssertTrue(app.keyboards.firstMatch.exists)
    XCTAssertTrue(field.isHittable)
    captureWithKeyboard("Writing below a long entry")
    menu.tap()
    app.buttons["review.daily.jump.summary"].tap()
    let secondNote = String(UUID().uuidString.prefix(6))
    app.typeText(secondNote)
    expectJournalText(summary, contains: secondNote)
    menu.tap()
    app.buttons["review.daily.jump.learnings"].tap()
    let secondAnswer = String(UUID().uuidString.prefix(6))
    app.typeText(secondAnswer)
    expectJournalText(field, contains: secondAnswer)
    app.buttons["review.daily.keyboardDone"].tap()
    XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 5))
    launchReview(app)
    expectJournalText(summary, contains: intro)
    expectJournalText(summary, contains: secondNote)
    expectJournalText(field, contains: answer)
    expectJournalText(field, contains: secondAnswer)
    for name in unused { XCTAssertFalse(app.textFields["review.daily.\(name)"].exists) }

    // Reopen an existing paragraph near the top. Its editor may already
    // be at the line limit and will not grow when text is inserted.
    summary.coordinate(withNormalizedOffset: CGVector(dx: 0.03, dy: 0.04)).tap()
    XCTAssertTrue(menu.waitForExistence(timeout: 5))
    let revision = String(UUID().uuidString.prefix(6))
    app.typeText(revision)
    expectJournalText(summary, contains: revision)
    captureWithKeyboard("Editing the first line after relaunch")
    XCTAssertLessThanOrEqual(summary.frame.maxY, menu.frame.minY - 4)
    XCTAssertGreaterThanOrEqual(summary.frame.minY, app.segmentedControls["review.mode.picker"].frame.maxY)
    // Drag down beside the text on a phone with a software keyboard.
    // A hardware keyboard can leave an entire keyplane offscreen in the accessibility tree.
    let keyboard = app.keyboards.firstMatch
    if UIDevice.current.userInterfaceIdiom == .phone && keyboard.frame.intersects(app.frame) {
      let origin = app.coordinate(withNormalizedOffset: .zero)
      let start = origin.withOffset(CGVector(dx: 14, dy: menu.frame.minY - 60))
      let end = origin.withOffset(CGVector(dx: 14, dy: app.frame.height - 4))
      start.press(forDuration: 0.1, thenDragTo: end, withVelocity: .fast, thenHoldForDuration: 0)
    } else {
      done.tap()
    }
    XCTAssertTrue(menu.waitForNonExistence(timeout: 5))
    XCTAssertTrue(keyboard.waitForNonExistence(timeout: 5))
  }

  @MainActor private func captureWithKeyboard(_ name: String) {
    // The menu and keyboard can be hosted outside the app window.
    let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
    attachment.name = name
    attachment.lifetime = .keepAlways
    add(attachment)
  }

  @MainActor private func expectJournalText(_ field: XCUIElement, contains text: String) {
    let predicate = NSPredicate(format: "exists == true AND value CONTAINS %@", text)
    XCTAssertEqual(
      XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: predicate, object: field)], timeout: 6), .completed)
  }

  @MainActor func testFinishMultilineJournalWithoutLeavingReview() throws {
    continueAfterFailure = false
    let app = XCUIApplication()
    app.launchArguments = ["-setupCompleted", "YES", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
    launchReview(app)
    let note = app.textFields["review.daily.summary"]
    XCTAssertTrue(note.waitForExistence(timeout: 8))
    note.tap()
    note.typeText("First thought.\nNext step.")
    let done = app.buttons["review.daily.keyboardDone"]
    XCTAssertTrue(done.waitForExistence(timeout: 5))
    capture(app, "Finish writing a multiline reflection")
    done.tap()
    XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 5))
    XCTAssertTrue(app.descendants(matching: .any)["review.daily.saved"].firstMatch.waitForExistence(timeout: 5))
    launchReview(app)
    XCTAssertTrue(note.waitForExistence(timeout: 8))
    XCTAssertTrue((note.value as? String)?.contains("First thought.\nNext step.") == true)
  }

  @MainActor
  private func clearJournalText(_ field: XCUIElement, in app: XCUIApplication) {
    field.tap()
    XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5))
    // Triple-tap the text itself to select the paragraph on the software keyboard.
    field.tap(withNumberOfTaps: 3, numberOfTouches: 1)
    app.typeText(XCUIKeyboardKey.delete.rawValue)
    XCTAssertTrue(
      (field.value as? String ?? "").isEmpty || field.value as? String == field.placeholderValue,
      field.debugDescription)
  }

  #if compiler(>=6.4) && targetEnvironment(simulator)
    @available(iOS 27, *)
    @MainActor
    private func readRatingsWithVoiceOver(_ mood: XCUIElement) throws {
      let service = XCUIDevice.shared.voiceOverService
      let wasEnabled = service.isEnabled
      defer { if !wasEnabled { try? service.disable() } }
      try service.enable()
      mood.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
      let reading = try service.currentSpeech().utterance
      XCTAssertTrue(reading.contains("How did it feel?") && reading.contains("Great") && reading.contains("5"), reading)
      let next = try service.moveForward().utterance
      XCTAssertTrue(next.contains("Energy") && next.contains("Full") && next.contains("5"), next)
    }
  #endif

  @MainActor
  private func launchReview(_ app: XCUIApplication) {
    app.launch()
    let tab = app.buttons["Review"].firstMatch
    XCTAssertTrue(tab.waitForExistence(timeout: 12), app.debugDescription)
    tab.tap()
  }

  @MainActor
  private func choose(_ word: String, in menu: XCUIElement, app: XCUIApplication) {
    menu.tap()
    app.buttons[word].firstMatch.tap()
  }

  @MainActor
  private func expectRating(_ word: String, in menu: XCUIElement) {
    let match = NSPredicate(format: "exists == true AND value CONTAINS %@", word)
    XCTAssertEqual(
      XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: match, object: menu)], timeout: 8),
      .completed, menu.debugDescription)
  }

  @MainActor
  private func capture(_ app: XCUIApplication, _ name: String) {
    let snapshot = XCTAttachment(screenshot: app.screenshot())
    snapshot.name = name
    snapshot.lifetime = .keepAlways
    add(snapshot)
  }
}
