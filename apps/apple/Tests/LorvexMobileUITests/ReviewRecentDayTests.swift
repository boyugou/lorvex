import XCTest

final class ReviewRecentDayTests: XCTestCase {
  @MainActor func testWriteYesterdayAndReturnToToday() throws {
    continueAfterFailure = false
    let app = XCUIApplication()
    app.launchArguments = ["-setupCompleted", "YES", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
    XCUIDevice.shared.orientation = .portrait
    openReview(app)
    let note = app.textFields["review.daily.summary"]
    let header = app.buttons["review.day.date"]
    let marker = String(UUID().uuidString.prefix(5))
    let todaysNote = "Bring the sketchbook \(marker)."
    let yesterdaysNote = "The second sketch worked \(marker)."
    XCTAssertTrue(note.waitForExistence(timeout: 10))
    note.tap()
    note.typeText(todaysNote)
    header.tap()
    let yesterday = app.buttons["Yesterday"]
    XCTAssertTrue(yesterday.waitForExistence(timeout: 5), app.debugDescription)
    yesterday.tap()
    let back = app.buttons["review.day.returnToday"]
    XCTAssertTrue(back.waitForExistence(timeout: 8))
    note.tap()
    note.typeText(yesterdaysNote)
    app.buttons["review.daily.energy"].tap()
    app.buttons["Steady"].firstMatch.tap()
    capture(app, "Yesterday in the journal")
    back.tap()
    expectText(note, contains: todaysNote)
    XCTAssertFalse((note.value as? String)?.contains(yesterdaysNote) == true)

    app.buttons["Week"].firstMatch.tap()
    // SwiftUI renders the journal content as a text element under its date.
    let pastWords = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", yesterdaysNote)).firstMatch
    XCTAssertTrue(pastWords.waitForExistence(timeout: 10))
    capture(app, "Both entries in the weekly journal")
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.dateFormat = "yyyy-MM-dd"
    let prior = try XCTUnwrap(Calendar.current.date(byAdding: .day, value: -1, to: Date()))
    app.buttons["review.week.day.\(formatter.string(from: prior))"].tap()
    let edit = app.buttons["review.day.edit"]
    XCTAssertTrue(edit.waitForExistence(timeout: 8))
    edit.tap()
    expectText(note, contains: yesterdaysNote)
    XCTAssertTrue(app.buttons["review.daily.energy"].value.debugDescription.contains("Steady"))
    openReview(app)
    expectText(note, contains: todaysNote)
    header.tap()
    yesterday.tap()
    expectText(note, contains: yesterdaysNote)
  }

  @MainActor func testOpenFinishedTaskFromDayAndWeek() throws {
    continueAfterFailure = false
    let app = XCUIApplication()
    app.launchArguments = ["-setupCompleted", "YES", "-lorvexSeedSampleData", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
    openReview(app)
    for scope in ["day", "week"] {
      if scope == "week" { app.buttons["Week"].firstMatch.tap() }
      let row = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "review.\(scope).moved.")).firstMatch
      XCTAssertTrue(row.waitForExistence(timeout: 10))
      for _ in 0..<8 where !row.isHittable { app.swipeUp() }
      capture(app, "Finished tasks in the \(scope) review")
      let title = row.label
      XCTAssertFalse(title.isEmpty)
      row.tap()
      let detail = app.navigationBars["Task"]
      XCTAssertTrue(detail.waitForExistence(timeout: 10))
      XCTAssertTrue(app.staticTexts[title].firstMatch.waitForExistence(timeout: 5))
      detail.buttons["BackButton"].tap()
      XCTAssertTrue(row.waitForExistence(timeout: 5))
    }
  }

  @MainActor func testExpandAndCollapseCompletedTasksFromDayAndWeek() throws {
    continueAfterFailure = false
    let app = XCUIApplication()
    app.launchArguments = ["-setupCompleted", "YES", "-lorvexSeedSampleData", "-lorvexSeedStressData",
      "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
    openReview(app)
    for scope in ["day", "week"] {
      if scope == "week" { app.buttons["Week"].firstMatch.tap() }
      let prefix = "review.\(scope).moved."
      let disclosure = app.buttons[prefix + "more"]
      let rows = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@ AND identifier != %@", prefix, prefix + "more"))
      for _ in 0..<12 where !disclosure.isHittable { app.swipeUp() }
      XCTAssertTrue(disclosure.isHittable)
      let countLabel = disclosure.label
      let preview = Set(rows.allElementsBoundByIndex.map(\.identifier))
      disclosure.tap()
      let expanded = NSPredicate(format: "label == %@", "Show less")
      XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: expanded, object: disclosure)], timeout: 8), .completed)
      for _ in 0..<8 where !disclosure.isHittable { app.swipeUp() }
      let extra = try XCTUnwrap(rows.allElementsBoundByIndex.last { !preview.contains($0.identifier) && $0.isHittable })
      let extraID = extra.identifier
      let title = extra.label
      capture(app, "Expanded finished tasks in the \(scope) review")
      extra.tap()
      XCTAssertTrue(app.staticTexts[title].firstMatch.waitForExistence(timeout: 8))
      app.navigationBars["Task"].buttons["BackButton"].tap()
      XCTAssertTrue(disclosure.waitForExistence(timeout: 8))
      for _ in 0..<8 where !disclosure.isHittable { app.swipeUp() }
      disclosure.tap()
      XCTAssertEqual(disclosure.label, countLabel)
      XCTAssertFalse(app.buttons[extraID].exists)
    }
  }

  @MainActor func testWeekAheadExpandsOneDayAndInterleavesScheduledTasks() throws {
    continueAfterFailure = false
    let app = XCUIApplication()
    app.launchArguments = ["-setupCompleted", "YES", "-lorvexSeedSampleData", "-lorvexSeedStressData",
      "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
    openReview(app)
    app.buttons["Week"].firstMatch.tap()

    let more = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@ AND identifier ENDSWITH %@",
      "review.week.ahead.", ".more")).firstMatch
    for _ in 0..<16 where !more.isHittable { app.swipeUp() }
    XCTAssertTrue(more.isHittable)
    let day = app.buttons[more.identifier]
    let countLabel = day.label
    let task = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@ AND label CONTAINS %@",
      "review.week.ahead.", "Overlap A: draft the announcement")).firstMatch
    XCTAssertFalse(task.exists)
    day.tap()
    XCTAssertTrue(task.waitForExistence(timeout: 5))
    for _ in 0..<8 where !task.isHittable { app.swipeUp() }

    let events = app.descendants(matching: .any).matching(NSPredicate(format: "identifier CONTAINS %@", ".event."))
    let briefing = events.matching(NSPredicate(format: "label CONTAINS %@", "Speaker briefing")).firstMatch
    XCTAssertTrue(briefing.exists)
    XCTAssertLessThan(task.frame.minY, briefing.frame.minY, "The 1 PM task precedes the 3 PM event")
    let otherDayEvent = events.matching(NSPredicate(format: "label CONTAINS %@", "Vendor demo")).firstMatch
    XCTAssertFalse(otherDayEvent.exists)
    capture(app, "Timed tasks and events in an expanded week-ahead day")
    task.tap()
    let detail = app.navigationBars["Task"]
    XCTAssertTrue(detail.waitForExistence(timeout: 8))
    detail.buttons["BackButton"].tap()
    for _ in 0..<12 where !day.isHittable { app.swipeUp() }
    XCTAssertEqual(day.label, "Show less")
    day.tap()
    XCTAssertEqual(day.label, countLabel)
    XCTAssertFalse(task.exists)
  }

  @MainActor func testWeekChartOpensTheSelectedDayIncludingZeroCompletions() throws {
    continueAfterFailure = false
    let app = XCUIApplication()
    app.launchArguments = ["-setupCompleted", "YES", "-lorvexSeedSampleData", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
    openReview(app)
    let week = app.buttons["Week"].firstMatch
    week.tap()
    let prefix = "review.week.shape."
    let columns = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", prefix))
    XCTAssertTrue(columns.firstMatch.waitForExistence(timeout: 10))
    let buttons = columns.allElementsBoundByIndex
    XCTAssertEqual(buttons.count, 7)
    let quiet = try XCTUnwrap(buttons.first { $0.label.hasSuffix("0") })
    let busy = try XCTUnwrap(buttons.first { !$0.label.hasSuffix("0") })
    let keys = [quiet.identifier, busy.identifier]
    for _ in 0..<8 where !quiet.isHittable { app.swipeUp() }
    XCTAssertGreaterThanOrEqual(quiet.frame.height, 44)
    XCTAssertEqual(quiet.frame.height, busy.frame.height, accuracy: 1)
    capture(app, "Open any day from the weekly completion chart")

    let dates = DateFormatter()
    dates.locale = Locale(identifier: "en_US_POSIX")
    dates.timeZone = .gmt
    for (index, id) in keys.enumerated() {
      if index > 0 { week.tap() }
      let column = app.buttons[id]
      XCTAssertTrue(column.waitForExistence(timeout: 8))
      for _ in 0..<8 where !column.isHittable { app.swipeUp() }
      column.tap()
      let dayHeader = app.buttons["review.day.date"]
      XCTAssertTrue(dayHeader.waitForExistence(timeout: 8))
      dates.dateFormat = "yyyy-MM-dd"
      let date = try XCTUnwrap(dates.date(from: String(id.dropFirst(prefix.count))))
      dates.dateFormat = "EEEE, MMMM d"
      XCTAssertEqual(dayHeader.label, dates.string(from: date))
    }
  }

  @MainActor private func openReview(_ app: XCUIApplication) {
    app.launch()
    let tab = app.buttons["Review"].firstMatch
    XCTAssertTrue(tab.waitForExistence(timeout: 12))
    tab.tap()
  }

  @MainActor private func expectText(_ field: XCUIElement, contains text: String) {
    let match = NSPredicate(format: "exists == true AND value CONTAINS %@", text)
    XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: match, object: field)], timeout: 8), .completed)
  }

  @MainActor private func capture(_ app: XCUIApplication, _ name: String) {
    let attachment = XCTAttachment(screenshot: app.screenshot())
    attachment.name = name
    attachment.lifetime = .keepAlways
    add(attachment)
  }
}
