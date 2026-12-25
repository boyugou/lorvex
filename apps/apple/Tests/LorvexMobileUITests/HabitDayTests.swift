import XCTest

/// Exercise the pushed detail and its persisted history using the DEBUG
/// sample habit. The fixture starts with no check-ins for Meditate.
@MainActor
final class HabitDayTests: XCTestCase {
  private func launch(largeText: Bool = false) -> XCUIApplication {
    continueAfterFailure = false
    let app = LorvexApp()
    app.launchArguments = [
      "-setupCompleted", "YES", "-lorvexSeedSampleData", "-lorvexOpenURL", "lorvex://firsthabit",
      "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
    ]
    if largeText {
      app.launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
    }
    app.launch()
    XCTAssertTrue(app.staticTexts["Meditate"].waitForExistence(timeout: 15))
    let picker = largeText ? app.buttons["mobileHabits.detail.chooseDate"] : days(app).element(boundBy: 6)
    XCTAssertTrue(picker.waitForExistence(timeout: 10))
    return app
  }

  private func days(_ app: XCUIApplication) -> XCUIElementQuery {
    app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'mobileHabits.day.'"))
  }

  private func attach(_ app: XCUIApplication, _ title: String) {
    let attachment = XCTAttachment(screenshot: app.screenshot())
    attachment.name = title
    attachment.lifetime = .keepAlways
    add(attachment)
  }

  private func tap(_ button: XCUIElement) {
    XCTAssertTrue(button.wait(for: \.isEnabled, toEqual: true, timeout: 8))
    XCTAssertTrue(button.isHittable)
    button.tap()
  }

  func testWeeklyHistoryNamesPartialAndCompleteWeeks() {
    continueAfterFailure = false
    let app = LorvexApp()
    app.launchArguments = [
      "-setupCompleted", "YES", "-lorvexSeedSampleData", "-lorvexSeedStressData",
      "-lorvexOpenURL", "lorvex://firsthabit?times_per_week", "-lorvexScrollHabitDetailToMiddle",
      "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
    ]
    app.launch()
    let marks = app.descendants(matching: .any)
      .matching(NSPredicate(format: "identifier BEGINSWITH 'mobileHabits.period.'"))
    XCTAssertTrue(marks.firstMatch.waitForExistence(timeout: 30))
    let weeks = marks.allElementsBoundByIndex
    XCTAssertEqual(weeks.count, 8)
    for (week, count) in zip(weeks, [0, 3, 2, 0, 1, 3, 2, 1]) {
      XCTAssertTrue(week.label.contains("\(count) of 3"), week.label)
    }
    XCTAssertEqual(Set(weeks.map { $0.label.components(separatedBy: " · ").first }).count, 8)
    attach(app, "Weekly history")
  }

  func testMonthlyHistoryKeepsSixNamedMonthsAtLargeType() {
    continueAfterFailure = false
    let app = LorvexApp()
    app.launchArguments = [
      "-setupCompleted", "YES", "-lorvexSeedSampleData", "-lorvexSeedStressData",
      "-lorvexOpenURL", "lorvex://firsthabit?monthly", "-lorvexScrollHabitDetailToMiddle",
      "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
      "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL",
    ]
    app.launch()
    let marks = app.descendants(matching: .any)
      .matching(NSPredicate(format: "identifier BEGINSWITH 'mobileHabits.period.'"))
    XCTAssertTrue(marks.firstMatch.waitForExistence(timeout: 30))
    let months = marks.allElementsBoundByIndex
    XCTAssertEqual(Set(months.map(\.label)).count, 6)
    for month in months {
      XCTAssertGreaterThanOrEqual(month.frame.minX, 0)
      XCTAssertLessThanOrEqual(month.frame.maxX, app.frame.width)
    }
    // The six labels can exist below the fold. Prove the middle of the list
    // can actually be brought into view when the text is this large.
    let middle = months[3]
    for _ in 0..<5 where middle.frame.midY > app.frame.height * 0.85 {
      app.swipeUp()
    }
    XCTAssertGreaterThan(middle.frame.midY, app.frame.height * 0.1)
    XCTAssertLessThan(middle.frame.midY, app.frame.height * 0.9)
    attach(app, "Monthly history at large type")
  }

  func testAccessibleDateMenuSelectsWithoutWriting() {
    let app = launch(largeText: true)
    let picker = app.buttons["mobileHabits.detail.chooseDate"]
    let complete = app.buttons["mobileHabits.detail.complete"]
    XCTAssertTrue(complete.isHittable)
    XCTAssertGreaterThanOrEqual(complete.frame.height, 44)
    let today = picker.label
    attach(app, "Large type")
    tap(picker)
    let previous = days(app).element(boundBy: 1)
    XCTAssertTrue(previous.waitForExistence(timeout: 8))
    tap(previous)
    XCTAssertTrue(picker.waitForExistence(timeout: 8))
    XCTAssertNotEqual(picker.label, today)
    XCTAssertEqual(complete.label, "Complete")
  }

  func testBackfillDoesNotChangeToday() {
    let app = launch()
    let yesterday = days(app).element(boundBy: 5)
    let today = days(app).element(boundBy: 6)
    let complete = app.buttons["mobileHabits.detail.complete"]
    let skip = app.buttons["mobileHabits.detail.skip"]
    XCTAssertGreaterThanOrEqual(complete.frame.height, 44)
    XCTAssertEqual(days(app).count, 7)
    let dates = days(app).allElementsBoundByIndex
    var edge: CGFloat = 0
    for date in dates {
      XCTAssertGreaterThanOrEqual(date.frame.width, 44)
      XCTAssertGreaterThanOrEqual(date.frame.height, 44)
      XCTAssertGreaterThanOrEqual(date.frame.minX, edge - 1)
      XCTAssertLessThanOrEqual(date.frame.maxX, app.frame.width)
      edge = date.frame.maxX
    }
    let heading = app.staticTexts["mobileHabits.detail.date"]
    XCTAssertEqual(heading.label, "Today")
    let chart = app.descendants(matching: .any)["mobileHabits.detail.heatmap"]
    XCTAssertFalse(chart.exists)
    let progress = app.descendants(matching: .any)["mobileHabits.detail.momentum"]
    XCTAssertFalse(progress.exists)
    XCTAssertTrue(app.descendants(matching: .any)["mobileHabits.milestone.progress"].exists)
    attach(app, "Check in today")
    tap(yesterday)
    XCTAssertTrue(yesterday.isSelected)
    XCTAssertFalse(today.isSelected)
    XCTAssertTrue(heading.exists)
    XCTAssertNotEqual(heading.label, "Today")
    XCTAssertEqual(complete.label, "Complete")
    tap(skip)
    XCTAssertTrue(skip.wait(for: \.label, toEqual: "Undo Skip", timeout: 8))
    XCTAssertTrue(chart.waitForExistence(timeout: 8))
    tap(complete)
    XCTAssertTrue(complete.wait(for: \.label, toEqual: "Reset", timeout: 8))
    attach(app, "Yesterday kept")
    XCTAssertTrue(progress.waitForExistence(timeout: 8))
    XCTAssertTrue((progress.value as? String)?.contains("50%, 1/2") == true)
    tap(today)
    XCTAssertEqual(heading.label, "Today")
    XCTAssertEqual(complete.label, "Complete")
    tap(yesterday)
    XCTAssertEqual(complete.label, "Reset")
    XCTAssertGreaterThanOrEqual(complete.frame.height, 44)
    tap(complete)
    XCTAssertTrue(complete.wait(for: \.label, toEqual: "Complete", timeout: 8))
  }

  func testDeleteRequiresConfirmationFromMore() {
    let app = launch()
    let more = app.buttons["mobileHabits.detail.more"]
    let archive = app.buttons["mobileHabits.detail.archive"]
    let delete = app.buttons["mobileHabits.detail.delete"]
    XCTAssertFalse(archive.exists)
    XCTAssertFalse(delete.exists)
    tap(more)
    XCTAssertTrue(archive.waitForExistence(timeout: 5))
    XCTAssertTrue(archive.isHittable)
    attach(app, "Manage habit")
    tap(delete)
    let prompt = app.staticTexts["Delete habit “Meditate”?"]
    XCTAssertTrue(prompt.waitForExistence(timeout: 5))
    XCTAssertTrue(app.buttons["Delete"].exists)
    let dismiss = app.otherElements["PopoverDismissRegion"]
    if dismiss.exists {
      dismiss.coordinate(withNormalizedOffset: CGVector(dx: 0.12, dy: 0.65)).tap()
    } else {
      tap(app.buttons["Cancel"])
    }
    XCTAssertTrue(prompt.waitForNonExistence(timeout: 5))
    XCTAssertTrue(app.staticTexts["Meditate"].waitForExistence(timeout: 5))
    XCTAssertTrue(app.buttons["mobileHabits.detail.complete"].isHittable)
  }

  func testEmptyReminderRowOpensTheTimeEditor() {
    let app = launch()
    let reminder = app.buttons["mobileHabits.detail.reminders.add"]
    XCTAssertTrue(reminder.exists)
    XCTAssertGreaterThanOrEqual(reminder.frame.height, 44)
    XCTAssertGreaterThanOrEqual(reminder.frame.width, 250)
    if !reminder.isHittable || reminder.frame.maxY > app.tabBars.firstMatch.frame.minY {
      app.swipeUp()
    }
    attach(app, "Reminder row")
    tap(reminder)
    XCTAssertTrue(app.buttons["mobileHabits.reminderTime.confirm"].waitForExistence(timeout: 8))
    tap(app.buttons["Cancel"])
    XCTAssertTrue(reminder.waitForExistence(timeout: 8))
  }

  func testLoweringDailyGoalKeepsBothCheckIns() {
    let app = launch()
    let edit = app.buttons["mobileHabits.detail.edit"]
    let stepper = app.steppers["mobileEditHabit.targetCount"]
    let save = app.buttons["mobileEditHabit.confirm"]
    tap(edit)
    XCTAssertTrue(stepper.waitForExistence(timeout: 8))
    tap(stepper.buttons["mobileEditHabit.targetCount-Increment"])
    tap(save)
    let add = app.buttons["mobileHabits.detail.increment"]
    let count = app.staticTexts["mobileHabits.detail.count"]
    XCTAssertTrue(add.waitForExistence(timeout: 8))
    for value in 1...2 {
      tap(add)
      XCTAssertTrue(count.wait(for: \.label, toEqual: "\(value) / 2", timeout: 8))
    }
    tap(edit)
    XCTAssertTrue(stepper.waitForExistence(timeout: 8))
    tap(stepper.buttons["mobileEditHabit.targetCount-Decrement"])
    tap(save)
    XCTAssertTrue(count.wait(for: \.label, toEqual: "2 / 1", timeout: 8))
    XCTAssertFalse(add.isEnabled)
    attach(app, "Two check-ins kept after changing the goal")
    tap(app.buttons["mobileHabits.detail.decrement"])
    XCTAssertTrue(count.waitForNonExistence(timeout: 8))
    XCTAssertTrue(app.buttons["mobileHabits.detail.complete"].waitForExistence(timeout: 8))
    XCTAssertEqual(days(app).element(boundBy: 6).value as? String, "1 / 1")
  }

  func testEditTargetThenRemoveOneFromAFullDay() {
    let app = launch()
    tap(app.buttons["mobileHabits.detail.edit"])
    let stepper = app.steppers["mobileEditHabit.targetCount"]
    XCTAssertTrue(stepper.waitForExistence(timeout: 8))
    tap(stepper.buttons["mobileEditHabit.targetCount-Increment"])
    tap(app.buttons["mobileEditHabit.confirm"])
    let add = app.buttons["mobileHabits.detail.increment"]
    let minus = app.buttons["mobileHabits.detail.decrement"]
    let count = app.staticTexts["mobileHabits.detail.count"]
    XCTAssertTrue(add.waitForExistence(timeout: 8))
    XCTAssertEqual(count.label, "0 / 2")
    tap(add)
    XCTAssertTrue(count.wait(for: \.label, toEqual: "1 / 2", timeout: 8))
    tap(add)
    XCTAssertTrue(count.wait(for: \.label, toEqual: "2 / 2", timeout: 8))
    XCTAssertFalse(add.isEnabled)
    tap(minus)
    XCTAssertTrue(count.wait(for: \.label, toEqual: "1 / 2", timeout: 8))
    attach(app, "One of two")
    let yesterday = days(app).element(boundBy: 5)
    let today = days(app).element(boundBy: 6)
    tap(yesterday)
    XCTAssertTrue(yesterday.isSelected)
    XCTAssertEqual(today.value as? String, "1 / 2")
    XCTAssertEqual(count.label, "0 / 2")
    attach(app, "Partial day beside selection")
    tap(today)
    XCTAssertEqual(count.label, "1 / 2")
    tap(minus)
    XCTAssertTrue(count.wait(for: \.label, toEqual: "0 / 2", timeout: 8))
    tap(app.buttons["mobileHabits.detail.edit"])
    XCTAssertTrue(stepper.waitForExistence(timeout: 8))
    tap(stepper.buttons["mobileEditHabit.targetCount-Decrement"])
    tap(app.buttons["mobileEditHabit.confirm"])
    XCTAssertTrue(app.buttons["mobileHabits.detail.complete"].waitForExistence(timeout: 8))
  }
}
