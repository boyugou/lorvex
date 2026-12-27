import UIKit
import XCTest

final class ReviewRecentDayTests: XCTestCase {
  // Converting the two screen coordinates back to a height can give
  // 43.99999999999994 for a 44-point row after scrolling.
  private let minimumTapHeight: CGFloat = 44 - 0.000001

  @MainActor func testDailyBlockerReopensInBothPeriodsWithoutAnotherPlanButton() {
    continueAfterFailure = false
    let app = LorvexApp()
    app.launchArguments = ["-setupCompleted", "YES", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
    openReview(app)
    let marker = String(UUID().uuidString.prefix(5))
    let blocker = app.textFields["review.daily.blockers"]
    if !blocker.exists {
      let add = app.buttons["review.daily.add.blockers"]
      XCTAssertTrue(add.waitForExistence(timeout: 10))
      add.tap()
    }
    blocker.tap()
    blocker.typeText("Missing diagram for ticket " + marker + ". ")
    let plan = app.buttons.matching(
      NSPredicate(
        format: "identifier BEGINSWITH %@ AND value CONTAINS %@",
        "review.followup.plan.", marker)
    ).firstMatch
    XCTAssertFalse(plan.exists)
    app.buttons["review.daily.keyboardDone"].tap()
    // A simulator may already have unresolved lines from another journal exercise.
    if plan.waitForExistence(timeout: 4) {
      XCTAssertGreaterThanOrEqual(plan.frame.height, minimumTapHeight)
      capture("Daily action")
      plan.tap()
    } else {
      let choose = app.buttons["review.followup.choose"]
      XCTAssertTrue(choose.waitForExistence(timeout: 6), app.debugDescription)
      choose.tap()
      app.buttons.matching(NSPredicate(format: "label CONTAINS %@", marker)).firstMatch.tap()
    }
    let title = "Request diagram for " + marker
    let field = app.textFields["review.followup.title"]
    XCTAssertTrue(field.waitForExistence(timeout: 8))
    field.tap()
    field.typeText(title)
    capture("Plan tomorrow")
    let save = app.buttons["review.followup.save"]
    XCTAssertTrue(save.isHittable)
    save.tap()
    let task = app.buttons.matching(
      NSPredicate(
        format: "identifier == %@ AND label CONTAINS %@",
        "review.followup.receipt", title)
    ).firstMatch
    XCTAssertTrue(task.waitForExistence(timeout: 10))
    XCTAssertFalse(plan.exists)
    capture("Saved followup")
    app.buttons["Week"].firstMatch.tap()
    XCTAssertTrue(app.staticTexts["review.week.headline"].waitForExistence(timeout: 8))
    XCTAssertTrue(task.waitForExistence(timeout: 10))
    XCTAssertFalse(plan.exists)
    app.terminate()
    openReview(app)
    XCTAssertTrue(blocker.waitForExistence(timeout: 8))
    XCTAssertTrue(task.waitForExistence(timeout: 10))
    XCTAssertFalse(plan.exists)
    task.tap()
    XCTAssertTrue(app.showsTask(title, timeout: 8))
  }

  @MainActor func testChooseOneDailyBlockerWithLargeText() {
    continueAfterFailure = false
    let app = LorvexApp()
    app.launchArguments = [
      "-setupCompleted", "YES", "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
      "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityL",
    ]
    openReview(app)
    let field = app.textFields["review.daily.blockers"]
    if !field.exists {
      let add = app.buttons["review.daily.add.blockers"]
      XCTAssertTrue(add.waitForExistence(timeout: 10))
      add.tap()
    }
    let marker = String(UUID().uuidString.prefix(5))
    let first = "No key for " + marker
    let second = "Missing pass " + marker
    field.tap()
    field.typeText("\n" + first + "\n" + second + "\n")
    app.buttons["review.daily.keyboardDone"].tap()
    let choose = app.buttons["review.followup.choose"]
    XCTAssertTrue(choose.waitForExistence(timeout: 10), app.debugDescription)
    if !choose.isHittable { app.swipeUp() }
    choose.tap()
    let choice = app.buttons[second].firstMatch
    XCTAssertTrue(choice.waitForExistence(timeout: 6), app.debugDescription)
    choice.tap()
    let title = app.textFields["review.followup.title"]
    XCTAssertTrue(title.waitForExistence(timeout: 8))
    XCTAssertTrue(app.staticTexts[second].firstMatch.exists)
    let save = app.buttons["review.followup.save"]
    XCTAssertFalse(save.isEnabled)
    title.tap()
    title.typeText("Call reception")
    capture("Large type")
    XCTAssertTrue(save.isHittable)
    XCTAssertGreaterThanOrEqual(save.frame.height, minimumTapHeight)
    let date = app.descendants(matching: .any).matching(identifier: "review.followup.date").firstMatch
    XCTAssertTrue(date.exists, app.debugDescription)
    let cancel = app.buttons["Cancel"].firstMatch
    XCTAssertLessThanOrEqual(date.frame.maxY, min(cancel.frame.minY, save.frame.minY))
    cancel.tap()
    XCTAssertTrue(title.waitForNonExistence(timeout: 8))
    XCTAssertTrue(choose.waitForExistence(timeout: 8))
  }

  @MainActor func testWeeklyBlockerReopensItsTaskAfterRelaunch() throws {
    continueAfterFailure = false
    let app = LorvexApp()
    app.launchArguments = ["-setupCompleted", "YES", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
    openReview(app)
    let marker = String(UUID().uuidString.prefix(5))
    let blocker = app.textFields["review.daily.blockers"]
    if !blocker.exists {
      let add = app.buttons["review.daily.add.blockers"]
      XCTAssertTrue(add.waitForExistence(timeout: 10))
      add.tap()
    }
    blocker.tap()
    blocker.typeText("Need the drawings " + marker)
    let week = app.buttons["Week"].firstMatch
    week.tap()
    let plan = app.buttons.matching(
      NSPredicate(
        format: "identifier BEGINSWITH %@ AND value CONTAINS %@",
        "review.followup.plan.", marker)
    ).firstMatch
    XCTAssertTrue(plan.waitForExistence(timeout: 10))
    plan.tap()
    let title = "Request drawings " + marker
    let field = app.textFields["review.followup.title"]
    XCTAssertTrue(field.waitForExistence(timeout: 8))
    field.tap()
    field.typeText(title)
    app.buttons["review.followup.save"].tap()
    let task = app.buttons.matching(
      NSPredicate(
        format: "identifier == %@ AND label CONTAINS %@",
        "review.followup.receipt", title)
    ).firstMatch
    XCTAssertTrue(task.waitForExistence(timeout: 10))
    app.terminate()
    openReview(app)
    week.tap()
    XCTAssertTrue(task.waitForExistence(timeout: 10))
    XCTAssertFalse(plan.exists)
    task.tap()
    XCTAssertTrue(app.showsTask(title, timeout: 8))
  }

  @MainActor func testCheckInYesterdayLeavesTodayAlone() {
    continueAfterFailure = false
    let app = LorvexApp()
    app.launchArguments = [
      "-setupCompleted", "YES", "-lorvexSeedSampleData",
      "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
    ]
    openReview(app)
    let header = app.buttons["review.day.date"]
    let back = app.buttons["review.today"]
    func reviewHabit(_ name: String) -> XCUIElement {
      app.buttons.matching(
        NSPredicate(format: "identifier BEGINSWITH %@ AND label == %@", "review.day.habits.", name)
      ).firstMatch
    }
    let habit = reviewHabit("Review the day")
    let newHabit = reviewHabit("Meditate")
    func yesterday() {
      for _ in 0..<5 where !header.isHittable { app.swipeDown() }
      header.tap()
      let item = app.buttons["Yesterday"]
      XCTAssertTrue(item.waitForExistence(timeout: 5))
      item.tap()
      XCTAssertTrue(back.wait(for: \.isEnabled, toEqual: true, timeout: 8))
      XCTAssertTrue(habit.waitForExistence(timeout: 8))
      for _ in 0..<5 where !habit.isHittable { app.swipeUp() }
      // Bring the second line of names clear of the floating tab bar.
      if habit.frame.maxY > app.frame.midY { app.swipeUp() }
      XCTAssertFalse(newHabit.exists)
      XCTAssertTrue(habit.isEnabled)
      XCTAssertFalse((habit.value as? String ?? "").isEmpty)
    }
    XCTAssertTrue(header.waitForExistence(timeout: 10))
    yesterday()
    XCTAssertFalse(habit.isSelected)
    XCTAssertGreaterThanOrEqual(habit.frame.height, minimumTapHeight)
    habit.tap()
    XCTAssertTrue(habit.wait(for: \.isSelected, toEqual: true, timeout: 5))
    capture("Checked in yesterday")
    for _ in 0..<5 where !back.isHittable { app.swipeDown() }
    back.tap()
    XCTAssertTrue(back.wait(for: \.isEnabled, toEqual: false, timeout: 8))
    XCTAssertTrue(habit.waitForExistence(timeout: 8))
    XCTAssertFalse(habit.isSelected)
    for _ in 0..<5 where !habit.isHittable { app.swipeUp() }
    XCTAssertTrue(newHabit.waitForExistence(timeout: 5))
    capture("Today remains open")
    yesterday()
    XCTAssertTrue(habit.isSelected)
  }

  @MainActor func testWriteYesterdayAndReturnToToday() throws {
    continueAfterFailure = false
    let app = LorvexApp()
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
    let back = app.buttons["review.today"]
    XCTAssertTrue(back.wait(for: \.isEnabled, toEqual: true, timeout: 8))
    note.tap()
    note.typeText(yesterdaysNote)
    // The keyboard can cover the second row after a longer entry. Finish
    // typing, then choose a different value even on a prefilled day.
    app.buttons["review.daily.keyboardDone"].tap()
    XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 5))
    let full = app.buttons["review.daily.energy.quick.5"]
    for _ in 0..<3 where !full.isHittable { app.swipeUp() }
    XCTAssertTrue(full.isHittable)
    let (level, word) = full.isSelected ? (2, "Low") : (5, "Full")
    let choice = app.buttons["review.daily.energy.quick.\(level)"]
    choice.tap()
    XCTAssertTrue(choice.isSelected)
    capture("Yesterday in the journal")
    back.tap()
    expectText(note, contains: todaysNote)
    XCTAssertFalse((note.value as? String)?.contains(yesterdaysNote) == true)

    app.buttons["Week"].firstMatch.tap()
    let savedRow = app.buttons.matching(
      NSPredicate(
        format:
          "identifier BEGINSWITH %@ AND value CONTAINS %@", "review.week.day.", yesterdaysNote)
    ).firstMatch
    XCTAssertTrue(savedRow.waitForExistence(timeout: 10), app.debugDescription)
    XCTAssertTrue((savedRow.value as? String)?.contains(word) == true)
    XCTAssertTrue((savedRow.value as? String)?.contains("Energy \(level) of 5") == true)
    XCTAssertGreaterThanOrEqual(savedRow.frame.height, minimumTapHeight)
    XCTAssertFalse(app.staticTexts["A quiet week."].exists)
    capture("Both entries in the weekly journal")
    savedRow.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.8)).tap()
    let edit = app.buttons["review.day.edit"]
    XCTAssertTrue(edit.waitForExistence(timeout: 8))
    edit.tap()
    expectText(note, contains: yesterdaysNote)
    XCTAssertTrue(app.buttons["review.daily.energy"].value.debugDescription.contains(word))
    openReview(app)
    expectText(note, contains: todaysNote)
    header.tap()
    yesterday.tap()
    expectText(note, contains: yesterdaysNote)
  }

  @MainActor func testStepDayKeepsTheDraftAndStopsAtToday() throws {
    continueAfterFailure = false
    let app = LorvexApp()
    app.launchArguments = ["-setupCompleted", "YES", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
    openReview(app)
    let note = app.textFields["review.daily.summary"]
    let previous = app.buttons["review.day.previous"]
    let next = app.buttons["review.day.next"]
    let today = app.buttons["review.today"]
    let header = app.buttons["review.day.date"]
    XCTAssertTrue(note.waitForExistence(timeout: 12))
    XCTAssertTrue(previous.isHittable)
    XCTAssertFalse(today.isEnabled)
    XCTAssertFalse(next.isEnabled)
    let position = previous.frame.origin
    let original = header.label
    for button in [previous, today, next] {
      XCTAssertGreaterThanOrEqual(button.frame.width, minimumTapHeight)
      XCTAssertGreaterThanOrEqual(button.frame.height, minimumTapHeight)
    }
    let marker = "Outline " + String(UUID().uuidString.prefix(6))
    note.tap()
    note.typeText(marker)
    previous.tap()
    XCTAssertTrue(next.wait(for: \.isEnabled, toEqual: true, timeout: 8))
    XCTAssertNotEqual(header.label, original)
    XCTAssertTrue(note.waitForExistence(timeout: 8))
    XCTAssertFalse((note.value as? String)?.contains(marker) == true)
    XCTAssertEqual(previous.frame.minX, position.x, accuracy: 1)
    capture("Day before")
    next.tap()
    expectText(note, contains: marker)
    XCTAssertEqual(header.label, original)
    XCTAssertFalse(next.isEnabled)
    capture("Back on the original day")
    app.open(try XCTUnwrap(URL(string: "lorvex://review/2001-01-01")))
    XCTAssertTrue(today.wait(for: \.isEnabled, toEqual: true, timeout: 8))
    previous.tap()
    let old = XCTNSPredicateExpectation(
      predicate: NSPredicate(format: "label CONTAINS 'December 31, 2000'"), object: header)
    XCTAssertEqual(XCTWaiter.wait(for: [old], timeout: 8), .completed)
    XCTAssertEqual(previous.frame.minX, position.x, accuracy: 1)
    XCTAssertFalse(note.exists)
    capture("Across New Year")
    today.tap()
    expectText(note, contains: marker)
  }

  @MainActor func testDatePickerCanBrowsePastTheRecentDayMenu() throws {
    continueAfterFailure = false
    let app = LorvexApp()
    app.launchArguments = ["-setupCompleted", "YES", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
    openReview(app)
    let header = app.buttons["review.day.date"]
    XCTAssertTrue(header.waitForExistence(timeout: 8))

    app.open(try XCTUnwrap(URL(string: "lorvex://review/2001-03-07")))
    let oldDate = XCTNSPredicateExpectation(
      predicate: NSPredicate(format: "label CONTAINS %@", "March 7"), object: header)
    XCTAssertEqual(XCTWaiter.wait(for: [oldDate], timeout: 8), .completed)
    XCTAssertTrue(header.label.contains("2001"), header.label)
    capture("Historical day")
    header.tap()
    app.buttons["review.day.browse"].tap()

    let otherDay = app.buttons.matching(
      NSPredicate(
        format: "label CONTAINS %@ OR value CONTAINS %@", "March 10", "March 10")
    ).firstMatch
    XCTAssertTrue(otherDay.waitForExistence(timeout: 5), app.debugDescription)
    otherDay.tap()
    app.navigationBars["Date"].buttons["Done"].tap()
    let newDate = XCTNSPredicateExpectation(
      predicate: NSPredicate(format: "label CONTAINS %@", "March 10"), object: header)
    XCTAssertEqual(XCTWaiter.wait(for: [newDate], timeout: 8), .completed)
    XCTAssertTrue(app.staticTexts["review.day.empty"].exists)
    XCTAssertTrue(app.buttons["review.today"].isHittable)
  }

  @MainActor func testChooseWeekEndingAndReturnToToday() throws {
    continueAfterFailure = false
    let app = LorvexApp()
    app.launchArguments = [
      "-setupCompleted", "YES", "-lorvexSeedSampleData", "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
      "-lorvexOpenURL", "lorvex://tab/review/week",
    ]
    app.launch()
    let date = app.buttons["review.week.date"]
    XCTAssertTrue(date.waitForExistence(timeout: 16))
    let original = date.label
    let picker = app.segmentedControls["review.mode.picker"]
    let center = picker.frame.midX
    let previous = app.buttons["review.week.previous"]
    let position = previous.frame.origin
    let today = app.buttons["review.today"]
    XCTAssertFalse(today.isEnabled)
    capture("Direct week")
    let calendar = Calendar(identifier: .gregorian)
    // Pick a day in the visible month even if today is the first of a month.
    let count = calendar.component(.day, from: Date()) == 1 ? 1 : 0
    if count == 1 {
      previous.tap()
      XCTAssertTrue(today.wait(for: \.isEnabled, toEqual: true, timeout: 8))
    }
    let base = date.label
    let target = try XCTUnwrap(calendar.date(byAdding: .day, value: -1 - count * 7, to: Date()))
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US")
    formatter.dateFormat = "MMMM d"
    // The chart behind the sheet also contains a button with this date.
    let day = app.buttons.matching(
      NSPredicate(
        format: "NOT (identifier BEGINSWITH 'review.week.shape.') AND (label CONTAINS %@ OR value CONTAINS %@)",
        formatter.string(from: target), formatter.string(from: target))
    ).firstMatch
    let preview = app.staticTexts["review.week.preview"]
    let sheet = app.navigationBars["Week Ending"]
    for commit in [false, true] {
      date.tap()
      XCTAssertTrue(preview.waitForExistence(timeout: 6), app.debugDescription)
      XCTAssertEqual(preview.label, base)
      XCTAssertTrue(day.waitForExistence(timeout: 6), app.debugDescription)
      day.tap()
      let range = preview.label
      XCTAssertNotEqual(range, base)
      if commit { capture("Preview before choosing a week") }
      sheet.buttons[commit ? "Done" : "Cancel"].tap()
      XCTAssertTrue(date.wait(for: \.label, toEqual: commit ? range : base, timeout: 8))
    }
    XCTAssertTrue(today.isEnabled)
    XCTAssertEqual(previous.frame.origin, position)
    XCTAssertTrue(previous.wait(for: \.isEnabled, toEqual: true, timeout: 8))
    let selected = date.label
    previous.tap()
    let changed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label != %@", selected), object: date)
    XCTAssertEqual(XCTWaiter.wait(for: [changed], timeout: 8), .completed)
    XCTAssertTrue(today.wait(for: \.isEnabled, toEqual: true, timeout: 8))
    today.tap()
    XCTAssertTrue(date.wait(for: \.label, toEqual: original, timeout: 8))
    XCTAssertFalse(today.isEnabled)
    picker.buttons.firstMatch.tap()
    XCTAssertTrue(app.buttons["review.day.date"].waitForExistence(timeout: 8))
    XCTAssertEqual(picker.frame.midX, center, accuracy: 1)
    capture("Day after switching")
  }

  @MainActor func testWeekReviewCanStepToAnOlderPeriodAndBack() {
    continueAfterFailure = false
    let app = LorvexApp()
    app.launchArguments = ["-setupCompleted", "YES", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
    openReview(app)
    app.buttons["Week"].firstMatch.tap()
    let date = app.buttons["review.week.date"]
    XCTAssertTrue(date.waitForExistence(timeout: 8))
    XCTAssertFalse(date.label.isEmpty)
    let original = date.label
    let next = app.buttons["review.week.next"]
    XCTAssertFalse(next.isEnabled)
    app.buttons["review.week.previous"].tap()
    let older = XCTNSPredicateExpectation(
      predicate: NSPredicate(format: "label != %@", original), object: date)
    XCTAssertEqual(XCTWaiter.wait(for: [older], timeout: 8), .completed)
    let enabled = XCTNSPredicateExpectation(predicate: NSPredicate(format: "enabled == YES"), object: next)
    XCTAssertEqual(XCTWaiter.wait(for: [enabled], timeout: 8), .completed)
    next.tap()
    let back = XCTNSPredicateExpectation(
      predicate: NSPredicate(format: "label == %@", original), object: date)
    XCTAssertEqual(XCTWaiter.wait(for: [back], timeout: 8), .completed)
  }

  @MainActor func testDatedLinkRevealsTheEntryFromWeekAndFromSearch() throws {
    continueAfterFailure = false
    let app = LorvexApp()
    app.launchArguments = ["-setupCompleted", "YES", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
    openReview(app)
    app.buttons["Week"].firstMatch.tap()
    let url = try XCTUnwrap(URL(string: "lorvex://review/2001-01-02"))
    XCUIDevice.shared.system.open(url)
    let header = app.buttons["review.day.date"]
    XCTAssertTrue(header.waitForExistence(timeout: 8))
    let hasDate = NSPredicate(format: "label CONTAINS %@", "January 2")
    XCTAssertEqual(
      XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: hasDate, object: header)], timeout: 8), .completed)
    let empty = app.descendants(matching: .any)["review.day.empty"].firstMatch
    XCTAssertTrue(empty.exists)
    app.buttons["review.search.open"].tap()
    let field = app.descendants(matching: .any)["review.search.field"].firstMatch
    field.tap()
    field.typeText("unwritten")
    XCUIDevice.shared.system.open(url)
    XCTAssertTrue(field.waitForNonExistence(timeout: 8))
    XCTAssertTrue(empty.isHittable)
  }

  @MainActor func testColdLaunchKeepsTheLinkedDayAfterTodayLoads() throws {
    let app = LorvexApp()
    app.launchArguments = ["-setupCompleted", "YES", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
    openReview(app)
    app.terminate()
    app.open(try XCTUnwrap(URL(string: "lorvex://review/2001-03-07")))
    let header = app.buttons["review.day.date"]
    let hasDate = NSPredicate(format: "exists == true AND label CONTAINS %@", "March 7")
    XCTAssertEqual(
      XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: hasDate, object: header)], timeout: 8), .completed)
    XCTAssertTrue(app.buttons["review.today"].isEnabled)
  }

  @MainActor func testWeekJournalOpensRatingOnlyDay() throws {
    continueAfterFailure = false
    let app = LorvexApp()
    app.launchArguments = [
      "-setupCompleted", "YES", "-lorvexSeedSampleData",
      "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
    ]
    XCUIDevice.shared.orientation = .portrait
    openReview(app)
    app.buttons["Week"].firstMatch.tap()
    // Three days before the seed's today, only feeling and energy were recorded.
    let day = try XCTUnwrap(Calendar.current.date(byAdding: .day, value: -3, to: Date()))
    let format = DateFormatter()
    format.locale = Locale(identifier: "en_US_POSIX")
    format.dateFormat = "yyyy-MM-dd"
    let row = app.buttons["review.week.day.\(format.string(from: day))"]
    for _ in 0..<12 where !row.isHittable { app.swipeUp() }
    let value = try XCTUnwrap(row.value as? String)
    for part in ["Okay", "Feeling 3 of 5", "Steady", "Energy 3 of 5"] {
      XCTAssertTrue(value.contains(part), value)
    }
    XCTAssertGreaterThanOrEqual(row.frame.height, minimumTapHeight)
    capture("Ratings in the weekly journal")
    row.tap()
    let edit = app.buttons["review.day.edit"]
    XCTAssertTrue(edit.waitForExistence(timeout: 8))
    XCTAssertGreaterThanOrEqual(edit.frame.height, minimumTapHeight)
    XCTAssertGreaterThanOrEqual(edit.frame.width, minimumTapHeight)
    XCTAssertGreaterThanOrEqual(app.buttons["review.today"].frame.height, minimumTapHeight)
    XCTAssertTrue(app.descendants(matching: .any)["reviews.readonly.energy"].firstMatch.exists)
    let habit = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "review.day.habits.")).firstMatch
    XCTAssertTrue(habit.waitForExistence(timeout: 8))
    XCTAssertFalse(habit.isEnabled)
    capture("Review opened from Week")
    edit.tap()
    XCTAssertTrue(app.textFields["review.daily.summary"].waitForExistence(timeout: 8))
    XCTAssertTrue(habit.wait(for: \.isEnabled, toEqual: true, timeout: 8))
  }

  @MainActor func testWeekJournalAndPlansFollowWindowWidth() throws {
    continueAfterFailure = false
    let app = LorvexApp()
    app.launchArguments = [
      "-setupCompleted", "YES", "-lorvexSeedSampleData",
      "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
    ]
    XCUIDevice.shared.orientation = UIDevice.current.userInterfaceIdiom == .pad ? .landscapeLeft : .portrait
    defer { XCUIDevice.shared.orientation = .portrait }
    openReview(app)
    XCTAssertTrue(app.buttons["review.day.date"].waitForExistence(timeout: 10))
    let picker = app.segmentedControls["review.mode.picker"]
    let week = picker.buttons["Week"]
    XCTAssertTrue(week.waitForExistence(timeout: 8))
    week.tap()
    let page = app.scrollViews["review.week"]
    let day = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "review.week.day.")).firstMatch
    let agenda = app.descendants(matching: .any)["review.week.ahead"].firstMatch
    XCTAssertTrue(day.waitForExistence(timeout: 10), app.debugDescription)
    XCTAssertTrue(agenda.waitForExistence(timeout: 10), app.debugDescription)
    if page.frame.width >= 920 {
      XCTAssertGreaterThan(agenda.frame.maxX - day.frame.minX, min(980, page.frame.width * 0.85))
      XCTAssertGreaterThan(agenda.frame.minX, day.frame.maxX)
      XCTAssertLessThanOrEqual(agenda.frame.maxX, page.frame.maxX + 1)
    } else {
      XCTAssertTrue(agenda.frame.minX <= day.frame.midX && day.frame.midX <= agenda.frame.maxX)
      XCTAssertGreaterThan(agenda.frame.minY, day.frame.maxY)
    }
    capture("Weekly journal and plans")
  }

  @MainActor func testOpenFinishedTaskFromDayAndWeek() throws {
    continueAfterFailure = false
    let app = LorvexApp()
    app.launchArguments = [
      "-setupCompleted", "YES", "-lorvexSeedSampleData", "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
    ]
    openReview(app)
    for scope in ["day", "week"] {
      if scope == "week" { app.buttons["Week"].firstMatch.tap() }
      let row = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "review.\(scope).moved."))
        .firstMatch
      // The list is lazy, so its rows exist only once they are near the screen.
      for _ in 0..<8 where !(row.waitForExistence(timeout: 2) && row.isHittable) { app.swipeUp() }
      XCTAssertTrue(row.isHittable)
      capture("Finished tasks in the \(scope) review")
      let title = row.label
      XCTAssertFalse(title.isEmpty)
      row.tap()
      XCTAssertTrue(app.taskTitle.waitForExistence(timeout: 10))
      XCTAssertTrue(title.hasPrefix(app.taskTitle.value as? String ?? "-"), title)
      app.backButton.tap()
      XCTAssertTrue(row.waitForExistence(timeout: 5))
    }
  }

  @MainActor func testExpandAndCollapseCompletedTasksFromDayAndWeek() throws {
    continueAfterFailure = false
    let app = LorvexApp()
    app.launchArguments = [
      "-setupCompleted", "YES", "-lorvexSeedSampleData", "-lorvexSeedStressData",
      "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
    ]
    openReview(app)
    for scope in ["day", "week"] {
      if scope == "week" { app.buttons["Week"].firstMatch.tap() }
      let prefix = "review.\(scope).moved."
      let disclosure = app.buttons[prefix + "more"]
      let rows = app.buttons.matching(
        NSPredicate(format: "identifier BEGINSWITH %@ AND identifier != %@", prefix, prefix + "more"))
      for _ in 0..<12 where !disclosure.isHittable { app.swipeUp() }
      XCTAssertTrue(disclosure.isHittable)
      let countLabel = disclosure.label
      let preview = Set(rows.allElementsBoundByIndex.map(\.identifier))
      disclosure.tap()
      let expanded = NSPredicate(format: "label == %@", "Show less")
      XCTAssertEqual(
        XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: expanded, object: disclosure)], timeout: 8),
        .completed)
      // The added rows can reach under the tab bar, and one full swipe can carry them past the top.
      func added() -> XCUIElement? {
        rows.allElementsBoundByIndex.last { !preview.contains($0.identifier) && $0.isHittable }
      }
      var visible = added()
      for _ in 0..<4 where visible == nil {
        app.swipeUp(velocity: .slow)
        visible = added()
      }
      let extra = try XCTUnwrap(visible)
      let extraID = extra.identifier
      let title = extra.label
      capture("Expanded finished tasks in the \(scope) review")
      extra.tap()
      XCTAssertTrue(app.taskTitle.waitForExistence(timeout: 8))
      XCTAssertTrue(title.hasPrefix(app.taskTitle.value as? String ?? "-"), title)
      app.backButton.tap()
      XCTAssertTrue(disclosure.waitForExistence(timeout: 8))
      for _ in 0..<8 where !disclosure.isHittable { app.swipeUp() }
      disclosure.tap()
      XCTAssertEqual(disclosure.label, countLabel)
      XCTAssertFalse(app.buttons[extraID].exists)
    }
  }

  @MainActor func testWeekAheadExpandsOneDayAndInterleavesScheduledTasks() throws {
    continueAfterFailure = false
    let app = LorvexApp()
    app.launchArguments = [
      "-setupCompleted", "YES", "-lorvexSeedSampleData", "-lorvexSeedStressData",
      "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
    ]
    openReview(app)
    let week = app.segmentedControls["review.mode.picker"].buttons["Week"]
    week.tap()
    XCTAssertTrue(week.wait(for: \.isSelected, toEqual: true, timeout: 5), app.debugDescription)
    XCTAssertTrue(app.buttons["review.week.date"].waitForExistence(timeout: 8))

    let more = app.buttons.matching(
      NSPredicate(
        format: "identifier BEGINSWITH %@ AND identifier ENDSWITH %@",
        "review.week.ahead.", ".more")
    ).firstMatch
    for _ in 0..<16 where !more.isHittable { app.swipeUp() }
    XCTAssertTrue(more.isHittable)
    let day = app.buttons[more.identifier]
    let countLabel = day.label
    let task = app.buttons.matching(
      NSPredicate(
        format: "identifier BEGINSWITH %@ AND label CONTAINS %@",
        "review.week.ahead.", "Overlap A: draft the announcement")
    ).firstMatch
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
    capture("Timed tasks and events in an expanded week-ahead day")
    task.tap()
    XCTAssertTrue(app.taskTitle.waitForExistence(timeout: 8))
    app.backButton.tap()
    for _ in 0..<12 where !day.isHittable { app.swipeUp() }
    XCTAssertEqual(day.label, "Show less")
    day.tap()
    XCTAssertEqual(day.label, countLabel)
    XCTAssertFalse(task.exists)
  }

  @MainActor func testQuietWeekStillOpensEveryDay() throws {
    continueAfterFailure = false
    let app = LorvexApp()
    app.launchArguments = ["-setupCompleted", "YES", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
    openReview(app)
    app.buttons["Week"].firstMatch.tap()
    let previous = app.buttons["review.week.previous"]
    XCTAssertTrue(previous.waitForExistence(timeout: 8))
    // Go back far enough to avoid any entries created by the other tests.
    for _ in 0..<2 {
      let heading = app.buttons["review.week.date"]
      let before = heading.label
      previous.tap()
      let changed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label != %@", before), object: heading)
      XCTAssertEqual(XCTWaiter.wait(for: [changed], timeout: 8), .completed)
    }
    let prefix = "review.week.shape."
    let days = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", prefix))
    capture("A week without completions")
    XCTAssertTrue(days.firstMatch.waitForExistence(timeout: 5))
    let buttons = days.allElementsBoundByIndex
    XCTAssertEqual(Set(buttons.map(\.identifier)).count, 7)
    XCTAssertTrue(buttons.allSatisfy { $0.isHittable && $0.frame.height >= 44 })
    let selected = buttons[3]
    let date = selected.label
    selected.tap()
    let header = app.buttons["review.day.date"]
    XCTAssertTrue(header.waitForExistence(timeout: 8))
    XCTAssertEqual(date, header.label)
  }

  @MainActor func testWeeklyJournalAtAccessibilitySize() throws {
    continueAfterFailure = false
    let app = LorvexApp()
    app.launchArguments = [
      "-setupCompleted", "YES", "-lorvexSeedSampleData",
      "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL",
      "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
    ]
    openReview(app)
    app.buttons["Week"].firstMatch.tap()
    let toggle = app.buttons["review.week.disclose"]
    XCTAssertTrue(toggle.waitForExistence(timeout: 10))
    let dates = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "review.week.shape."))
    XCTAssertFalse(dates.firstMatch.exists)
    for _ in 0..<4 where !toggle.isHittable { app.swipeUp() }
    toggle.tap()
    XCTAssertTrue(dates.firstMatch.waitForExistence(timeout: 5))
    let rows = dates.allElementsBoundByIndex
    XCTAssertEqual(rows.count, 7)
    XCTAssertTrue(rows.allSatisfy { $0.frame.minX >= 0 && $0.frame.maxX <= app.frame.width })
    let marked = try XCTUnwrap(rows.first { ($0.value as? String)?.contains("Feeling 3 of 5") == true })
    XCTAssertTrue((marked.value as? String)?.contains("Energy 3 of 5") == true)
    for _ in 0..<6 where !marked.isHittable { app.swipeUp() }
    capture("Weekly dates and journal markers in large text")
    marked.tap()
    XCTAssertTrue(app.buttons["review.day.date"].waitForExistence(timeout: 8))
  }

  @MainActor func testWeekKeepsMoodWhenEnergyIsClearedOnTheDay() throws {
    continueAfterFailure = false
    let app = LorvexApp()
    app.launchArguments = [
      "-setupCompleted", "YES", "-lorvexSeedSampleData", "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
    ]
    openReview(app)
    let week = app.buttons["Week"].firstMatch
    week.tap()
    let today = app.buttons.matching(
      NSPredicate(format: "identifier BEGINSWITH %@ AND value CONTAINS %@", "review.week.shape.", "Energy 4 of 5")
    ).firstMatch
    XCTAssertTrue(today.waitForExistence(timeout: 10))
    let key = today.identifier
    today.tap()
    let energy = app.buttons["review.daily.energy.quick.4"]
    XCTAssertTrue(energy.waitForExistence(timeout: 8))
    for _ in 0..<4 where !energy.isHittable { app.swipeUp() }
    XCTAssertTrue(energy.isSelected)
    energy.tap()
    XCTAssertFalse(energy.isSelected)
    week.tap()
    let changed = app.buttons[key]
    let updated = NSPredicate(
      format: "exists == true AND value CONTAINS %@ AND NOT (value CONTAINS %@)",
      "Feeling 4 of 5", "Energy")
    XCTAssertEqual(
      XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: updated, object: changed)], timeout: 10), .completed)
    XCTAssertTrue((changed.value as? String)?.contains("Journal entry") == true)
    capture("Clearing one rating keeps the other on the same day")
  }

  @MainActor func testWeekChartOpensTheSelectedDayIncludingZeroCompletions() throws {
    continueAfterFailure = false
    let app = LorvexApp()
    app.launchArguments = [
      "-setupCompleted", "YES", "-lorvexSeedSampleData", "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
    ]
    openReview(app)
    let week = app.buttons["Week"].firstMatch
    week.tap()
    XCTAssertTrue(week.wait(for: \.isSelected, toEqual: true, timeout: 5))
    XCTAssertTrue(app.buttons["review.toolbar.shareWeekly"].waitForExistence(timeout: 10))
    XCTAssertFalse(app.buttons["review.toolbar.shareDaily"].exists)
    let prefix = "review.week.shape."
    let columns = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", prefix))
    XCTAssertTrue(columns.firstMatch.waitForExistence(timeout: 10))
    let buttons = columns.allElementsBoundByIndex
    XCTAssertEqual(buttons.count, 7)
    // The sample has an empty day and a day with both completions and a journal entry.
    let quiet = try XCTUnwrap(buttons.first { $0.label.hasSuffix("0") && ($0.value as? String ?? "").isEmpty })
    let busy = try XCTUnwrap(
      buttons.first { !$0.label.hasSuffix("0") && ($0.value as? String)?.hasPrefix("Journal entry") == true })
    let spoken = try XCTUnwrap(busy.value as? String)
    XCTAssertTrue(spoken.contains("Feeling 4 of 5") && spoken.contains("Energy 4 of 5"), spoken)
    let keys = [quiet.identifier, busy.identifier]
    for _ in 0..<8 where !quiet.isHittable { app.swipeUp() }
    XCTAssertGreaterThanOrEqual(quiet.frame.height, minimumTapHeight)
    XCTAssertEqual(quiet.frame.height, busy.frame.height, accuracy: 1)
    capture("Open any day from the weekly completion chart")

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
      let dailyShare = app.buttons["review.toolbar.shareDaily"]
      if index == 0 {
        XCTAssertTrue(app.staticTexts["review.day.empty"].waitForExistence(timeout: 8))
        XCTAssertFalse(dailyShare.exists)
      } else {
        XCTAssertTrue(dailyShare.waitForExistence(timeout: 10))
      }
      XCTAssertFalse(app.buttons["review.toolbar.shareWeekly"].exists)
      capture("Day after choosing a weekly column")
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
    XCTAssertEqual(
      XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: match, object: field)], timeout: 8), .completed)
  }

  @MainActor private func capture(_ name: String) {
    let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
    attachment.name = name
    attachment.lifetime = .keepAlways
    add(attachment)
  }
}
