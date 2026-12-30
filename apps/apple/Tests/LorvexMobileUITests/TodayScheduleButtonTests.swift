import XCTest

final class TodayScheduleButtonTests: XCTestCase {
  @MainActor func testAfternoonWorkPrecedesMorningRoutine() {
    continueAfterFailure = false
    let app = LorvexApp()
    app.launchArguments = [
      "-setupCompleted", "YES", "-lorvexSeedSampleData", "-lorvexPreviewNow", "15:40",
      "-lorvexOpenURL", "lorvex://tab/today", "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
    ]
    app.launch()
    let task = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'mobile.task.row.'")).firstMatch
    XCTAssertTrue(task.waitForExistence(timeout: 15), app.debugDescription)
    XCTAssertTrue(task.isHittable)
    let routine = app.buttons["today.routine.disclosure"]
    XCTAssertTrue(routine.waitForExistence(timeout: 5), app.debugDescription)
    XCTAssertLessThan(task.frame.maxY, routine.frame.minY)
  }

  @MainActor func testTodayOpensPendingSuggestions() throws {
    continueAfterFailure = false
    let app = LorvexApp()
    app.launchArguments = [
      "-setupCompleted", "YES", "-lorvexSeedSampleData", "-lorvexPreviewNow", "15:40",
      "-lorvexPreviewSuggestions", "-lorvexOpenURL", "lorvex://tab/today", "-AppleLanguages", "(en)", "-AppleLocale",
      "en_US",
    ]
    app.launch()
    let disclosure = app.buttons["today.briefing.disclosure"].firstMatch
    let note = app.staticTexts["today.briefing"].firstMatch
    XCTAssertTrue(disclosure.waitForExistence(timeout: 20), app.debugDescription)
    XCTAssertGreaterThanOrEqual(disclosure.frame.height, 44)
    XCTAssertTrue(note.waitForExistence(timeout: 5))
    let suggestions = app.buttons["suggestions.open"].firstMatch
    XCTAssertTrue(suggestions.waitForExistence(timeout: 5))
    let original = suggestions.frame.minY
    captureSchedule("briefing-open")
    disclosure.tap()
    XCTAssertTrue(note.waitForNonExistence(timeout: 5))
    XCTAssertTrue(suggestions.isHittable)
    XCTAssertLessThan(suggestions.frame.minY, original)
    captureSchedule("briefing-folded")
    disclosure.tap()
    XCTAssertTrue(note.waitForExistence(timeout: 5))
    disclosure.tap()
    XCTAssertTrue(note.waitForNonExistence(timeout: 5))
    XCTAssertTrue(suggestions.waitForExistence(timeout: 20))
    XCTAssertGreaterThanOrEqual(suggestions.frame.height, 44)
    XCTAssertTrue(suggestions.isHittable)
    let preview = try XCTUnwrap(suggestions.value as? String)
    XCTAssertTrue(preview.contains("Prepare the weekly studio brief"), preview)
    XCTAssertTrue(preview.contains("Wed"), preview)
    let task = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'mobile.task.row.'")).firstMatch
    XCTAssertTrue(task.waitForExistence(timeout: 5))
    XCTAssertLessThanOrEqual(suggestions.frame.maxY, task.frame.minY)
    suggestions.tap()
    let title = app.descendants(matching: .any).matching(identifier: "suggestions.title").firstMatch
    XCTAssertTrue(title.waitForExistence(timeout: 8))
    XCTAssertEqual(title.value as? String, "Prepare the weekly studio brief")
    XCTAssertTrue(app.buttons["suggestions.accept"].firstMatch.waitForExistence(timeout: 8))
  }

  @MainActor func testMorningRoutineStaysInReachForUndo() {
    continueAfterFailure = false
    let app = LorvexApp()
    app.launchArguments = [
      "-setupCompleted", "YES", "-lorvexSeedSampleData", "-lorvexPreviewNow", "07:45",
      "-lorvexOpenURL", "lorvex://tab/today", "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
    ]
    app.launch()
    let check = app.buttons.matching(
      NSPredicate(
        format: "identifier BEGINSWITH 'today.routine.check.' AND label CONTAINS 'Meditate'")
    ).firstMatch
    XCTAssertTrue(check.waitForExistence(timeout: 10), app.debugDescription)
    let task = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'mobile.task.row.'")).firstMatch
    XCTAssertTrue(task.waitForExistence(timeout: 5), app.debugDescription)
    XCTAssertLessThan(check.frame.maxY, task.frame.minY)
    let original = check.frame.minY
    let done = NSPredicate(format: "value != nil AND value != ''")
    check.tap()
    XCTAssertEqual(
      XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: done, object: check)], timeout: 6), .completed)
    XCTAssertTrue(check.isHittable)
    XCTAssertEqual(check.frame.minY, original, accuracy: 1)
    check.tap()
    let undone = XCTNSPredicateExpectation(
      predicate: NSCompoundPredicate(notPredicateWithSubpredicate: done), object: check)
    XCTAssertEqual(XCTWaiter.wait(for: [undone], timeout: 6), .completed)
  }

  @MainActor private func captureSchedule(_ name: String) {
    let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
    shot.name = name
    shot.lifetime = .keepAlways
    add(shot)
  }

  @MainActor private func openEarlierTask(_ app: XCUIApplication) -> XCUIElement {
    let earlier = app.buttons["today.schedule.earlier.toggle"]
    XCTAssertTrue(earlier.waitForExistence(timeout: 8))
    earlier.tap()
    let task = app.buttons.matching(
      NSPredicate(
        format: "identifier BEGINSWITH 'today.schedule.task.' AND label CONTAINS %@", "Review the Q3")
    ).firstMatch
    XCTAssertTrue(task.waitForExistence(timeout: 6), app.debugDescription)
    captureSchedule("Expanded")
    task.coordinate(withNormalizedOffset: CGVector(dx: 0.56, dy: 0.5)).tap()
    let back = app.backButton
    XCTAssertTrue(back.waitForExistence(timeout: 8), app.debugDescription)
    captureSchedule("Inspect")
    return back
  }

  @MainActor func testUndoTaskCompletionInsideSchedule() {
    continueAfterFailure = false
    let app = openScheduleFromSeed()
    let back = openEarlierTask(app)
    let complete = app.buttons["task.detail.complete"]
    XCTAssertTrue(complete.waitForExistence(timeout: 5))
    complete.tap()
    let undo = app.buttons["today.schedule.undo.button"]
    XCTAssertTrue(undo.waitForExistence(timeout: 5))
    XCTAssertTrue(undo.isHittable)
    XCTAssertFalse(app.buttons["mobile.undo.button"].exists)
    captureSchedule("Undo in task")
    undo.tap()
    XCTAssertTrue(complete.waitForExistence(timeout: 5))
    back.tap()
    XCTAssertTrue(app.navigationBars["Schedule"].waitForExistence(timeout: 6))
  }

  /// The schedule's own title is covered by the task, so the sheet itself shows the reason.
  @MainActor func testARefusedTitleKeepsTheTaskOpenInTheSchedule() {
    continueAfterFailure = false
    let app = openScheduleFromSeed()
    let back = openEarlierTask(app)
    let title = app.descendants(matching: .any)["task.detail.title"].firstMatch
    XCTAssertTrue(title.waitForExistence(timeout: 5), app.debugDescription)
    title.tap()
    // A task's title holds 1,000 characters.
    title.typeText(String(repeating: "word ", count: 210))
    // On its own: a Return inside a burst of letters arrives as part of a paste.
    title.typeText("\n")
    let alert = app.alerts.firstMatch
    let shown = alert.waitForExistence(timeout: 8)
    captureSchedule("Refused title")
    XCTAssertTrue(shown, app.debugDescription)
    alert.buttons.firstMatch.tap()
    XCTAssertTrue(title.waitForExistence(timeout: 3))
    XCTAssertTrue(back.isHittable)
  }

  @MainActor func testTaskReturnsToExpandedSchedule() {
    continueAfterFailure = false
    let app = openScheduleFromSeed()
    let back = openEarlierTask(app)
    back.tap()
    let returned = app.navigationBars["Schedule"].waitForExistence(timeout: 6)
    captureSchedule("Return")
    XCTAssertTrue(returned)
    let standup = app.buttons.matching(
      NSPredicate(
        format: "identifier == %@ AND label CONTAINS %@", "today.schedule.event", "Team standup")
    ).firstMatch
    XCTAssertTrue(standup.isHittable)
    let task = app.buttons.matching(
      NSPredicate(
        format: "identifier BEGINSWITH 'today.schedule.task.' AND label CONTAINS %@", "Review the Q3")
    ).firstMatch
    XCTAssertTrue(task.isHittable)
    XCTAssertTrue(app.buttons["today.schedule.done"].isHittable)
  }

  @MainActor func testClosingAnEarlierEventReturnsToTheExpandedSchedule() {
    continueAfterFailure = false
    let app = openScheduleFromSeed()
    let earlier = app.buttons["today.schedule.earlier.toggle"]
    XCTAssertTrue(earlier.waitForExistence(timeout: 8))
    earlier.tap()
    let event = app.buttons.matching(
      NSPredicate(
        format: "identifier == %@ AND label CONTAINS %@", "today.schedule.event", "Team standup")
    ).firstMatch
    XCTAssertTrue(event.waitForExistence(timeout: 5))
    event.tap()
    let close = app.buttons["mobileEditCalendarEvent.cancel"]
    XCTAssertTrue(close.waitForExistence(timeout: 8), app.debugDescription)
    XCTAssertEqual(app.textFields["mobileEditCalendarEvent.title"].value as? String, "Team standup")
    close.tap()
    XCTAssertTrue(app.navigationBars["Schedule"].waitForExistence(timeout: 8))
    XCTAssertTrue(event.isHittable)
  }

  @MainActor func testKeepScheduledTimesSwitchComparesBothDrafts() {
    continueAfterFailure = false
    let app = LorvexApp()
    app.launchArguments = [
      "-setupCompleted", "YES", "-lorvexSeedSampleData",
      "-lorvexPreviewNow", "08:00", "-lorvexUIPreviewSuggestedTimes", "-lorvexOpenURL", "lorvex://tab/today",
      "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
    ]
    app.launch()
    let keep = app.switches["today.suggestion.keepTimes"].firstMatch
    XCTAssertTrue(keep.waitForExistence(timeout: 15), app.debugDescription)
    let rows = app.descendants(matching: .any).matching(identifier: "today.suggestion.task")
    let planning = rows.matching(NSPredicate(format: "label CONTAINS %@", "Review the Q3")).firstMatch
    let moved = rows.matching(
      NSPredicate(
        format: "label CONTAINS %@ AND label CONTAINS %@", "Review the Q3", "Suggested Times")
    ).firstMatch
    XCTAssertTrue(planning.label.contains("Current Schedule"), planning.label)
    XCTAssertTrue(planning.label.contains("9:45"), planning.label)
    func capture(_ name: String) {
      let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
      shot.name = name
      shot.lifetime = .keepAlways
      add(shot)
    }
    capture("Keep times")
    keep.flip()
    XCTAssertTrue(moved.waitForExistence(timeout: 4), planning.label)
    capture("Replan")
    keep.flip()
    XCTAssertTrue(moved.waitForNonExistence(timeout: 4))
    XCTAssertTrue(planning.label.contains("9:45"), planning.label)
    XCTAssertTrue(app.buttons["today.suggestion.use"].isHittable)
  }

  @MainActor func testCompareSurvivesTaskInspection() {
    continueAfterFailure = false
    let app = LorvexApp()
    app.launchArguments = [
      "-setupCompleted", "YES", "-lorvexSeedSampleData",
      "-lorvexPreviewNow", "08:00", "-lorvexUIPreviewSuggestedTimes", "-lorvexOpenURL", "lorvex://tab/today",
      "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
    ]
    app.launch()
    let keep = app.switches["today.suggestion.keepTimes"].firstMatch
    XCTAssertTrue(keep.waitForExistence(timeout: 15))
    keep.flip()
    let moved = app.descendants(matching: .any).matching(identifier: "today.suggestion.task")
      .matching(NSPredicate(format: "label CONTAINS %@ AND label CONTAINS %@", "Review the Q3", "Suggested Times"))
      .firstMatch
    XCTAssertTrue(moved.waitForExistence(timeout: 5))
    let draft = moved.label
    let compare = app.buttons["today.suggestion.compare"]
    compare.tap()
    let task = app.buttons.matching(
      NSPredicate(
        format: "identifier BEGINSWITH 'today.schedule.task.' AND label CONTAINS %@", "Review the Q3")
    ).firstMatch
    XCTAssertTrue(task.waitForExistence(timeout: 6))
    if !task.isHittable { compare.swipeUp() }
    XCTAssertTrue(task.isHittable)
    captureSchedule("Comparing")
    task.coordinate(withNormalizedOffset: CGVector(dx: 0.56, dy: 0.5)).tap()
    let back = app.backButton
    XCTAssertTrue(back.waitForExistence(timeout: 8))
    back.tap()
    XCTAssertTrue(app.buttons["today.suggestion.use"].waitForExistence(timeout: 6))
    captureSchedule("Comparison restored")
    XCTAssertTrue(task.isHittable)
    XCTAssertEqual(moved.label, draft)
    XCTAssertTrue(app.buttons["today.suggestion.use"].isHittable)
  }

  @MainActor func testInspectUntimedReplyWithoutSavingTheDraft() throws {
    continueAfterFailure = false
    let app = LorvexApp()
    app.launchArguments = [
      "-setupCompleted", "YES", "-lorvexSeedSampleData",
      "-lorvexPreviewNow", "10:00", "-lorvexUIPreviewSuggestedTimes", "-lorvexOpenURL", "lorvex://tab/today",
      "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
    ]
    app.launch()
    let reply = app.buttons.matching(identifier: "today.suggestion.task")
      .matching(NSPredicate(format: "label CONTAINS %@", "Assistant replied")).firstMatch
    XCTAssertTrue(reply.waitForExistence(timeout: 15))
    let draft = reply.label
    XCTAssertGreaterThanOrEqual(reply.frame.height, 44)
    captureSchedule("Draft tasks")
    reply.tap()
    let title = "Reply to the investor update email"
    XCTAssertTrue(app.showsTask(title, timeout: 8))
    XCTAssertTrue(app.buttons["task.detail.markRead"].waitForExistence(timeout: 5))
    captureSchedule("Reply before confirming")
    let time = app.staticTexts["task.detail.suggestedTime"]
    XCTAssertTrue(time.exists)
    XCTAssertTrue(time.label.contains("Suggested Times"), time.label)
    let start = try XCTUnwrap(draft.range(of: #"[0-9]{1,2}:[0-9]{2}"#, options: .regularExpression))
    XCTAssertTrue(time.label.contains(String(draft[start])), time.label)
    app.backButton.tap()
    XCTAssertTrue(reply.waitForExistence(timeout: 6))
    XCTAssertEqual(reply.label, draft)
    XCTAssertTrue(app.buttons["today.suggestion.use"].isHittable)
    app.buttons["today.suggestion.dismiss"].tap()
    XCTAssertTrue(app.buttons["today.schedule.done"].waitForExistence(timeout: 6))
    XCTAssertFalse(
      app.buttons.matching(
        NSPredicate(format: "identifier BEGINSWITH 'today.schedule.task.' AND label CONTAINS %@", title)
      ).firstMatch.exists)
  }

  @MainActor func testSuggestedScheduleDistinguishesSavedHandoffFromReply() {
    continueAfterFailure = false
    let app = LorvexApp()
    app.launchArguments = [
      "-setupCompleted", "YES", "-lorvexSeedSampleData",
      "-lorvexPreviewNow", "10:00", "-lorvexUIPreviewSuggestedTimes", "-lorvexOpenURL", "lorvex://tab/today",
      "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
    ]
    app.launch()
    let proposed = app.descendants(matching: .any).matching(identifier: "today.suggestion.task")
    let reservation = proposed.matching(NSPredicate(format: "label CONTAINS %@", "Refactor the sync layer")).firstMatch
    XCTAssertTrue(reservation.waitForExistence(timeout: 12))
    XCTAssertTrue(reservation.label.contains("With assistant"), reservation.label)
    XCTAssertTrue(reservation.label.contains("11:00"), reservation.label)
    let reply = proposed.matching(NSPredicate(format: "label CONTAINS %@", "Assistant replied")).firstMatch
    XCTAssertTrue(reply.exists)
    XCTAssertTrue(reply.label.contains("Suggested Times"), reply.label)
    XCTAssertTrue(reservation.label.contains("Current Schedule"), reservation.label)
    let compare = app.buttons["today.suggestion.compare"]
    XCTAssertTrue(compare.waitForExistence(timeout: 4))
    let event = app.buttons.matching(
      NSPredicate(
        format: "identifier == %@ AND label CONTAINS %@", "today.schedule.event", "Design review")
    ).firstMatch
    XCTAssertFalse(event.exists)
    compare.tap()
    XCTAssertTrue(event.waitForExistence(timeout: 5))
    compare.tap()
    XCTAssertTrue(event.waitForNonExistence(timeout: 5))
    XCTAssertTrue(app.buttons["today.suggestion.use"].isHittable)
  }

  @MainActor func testSuggestTimesIsVisibleAndOpensAPreview() {
    continueAfterFailure = false
    let app = openScheduleFromSeed()
    let suggest = app.buttons["today.schedule.suggest"]
    XCTAssertTrue(suggest.isHittable)
    suggest.tap()
    let dismiss = app.buttons["today.suggestion.dismiss"]
    XCTAssertTrue(dismiss.waitForExistence(timeout: 8))
    XCTAssertFalse(app.buttons["today.schedule.done"].exists)
    XCTAssertFalse(app.buttons["today.schedule.menu"].exists)
    dismiss.tap()
    XCTAssertTrue(suggest.waitForExistence(timeout: 8))
  }

  @MainActor func testPlanTomorrowFromSuggestedTimes() {
    XCUIDevice.shared.orientation = .portrait
    exercisePlanTomorrow()
  }

  @MainActor func testPlanTomorrowBesideTasks() throws {
    try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad)
    XCUIDevice.shared.orientation = .landscapeLeft
    defer { XCUIDevice.shared.orientation = .portrait }
    exercisePlanTomorrow(besideTasks: true)
  }

  @MainActor private func exercisePlanTomorrow(besideTasks: Bool = false) {
    continueAfterFailure = false
    let app = LorvexApp()
    app.launchArguments = [
      "-setupCompleted", "YES", "-lorvexSeedSampleData",
      "-lorvexPreviewNow", "21:50", "-lorvexUIPreviewSuggestedTimes", "-lorvexOpenURL", "lorvex://tab/today",
      "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
    ]
    app.launch()
    func capture(_ name: String) {
      let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
      shot.name = name
      shot.lifetime = .keepAlways
      add(shot)
    }
    let remainder = app.buttons["today.suggestion.remainder"]
    XCTAssertTrue(remainder.waitForExistence(timeout: 15))
    if besideTasks { XCTAssertGreaterThan(app.frame.width, app.frame.height) }
    remainder.tap()
    let plan = app.buttons["today.suggestion.moveToTomorrow"]
    XCTAssertTrue(plan.waitForExistence(timeout: 5))
    capture("Overflow")
    let row = app.buttons.matching(identifier: "today.suggestion.wontFit").firstMatch
    XCTAssertTrue(row.isHittable)
    let label = row.label
    row.tap()
    XCTAssertTrue(app.taskTitle.waitForExistence(timeout: 8))
    XCTAssertTrue(label.contains(app.taskTitle.value as? String ?? "-"), label)
    XCTAssertFalse(app.staticTexts["task.detail.suggestedTime"].exists)
    app.backButton.tap()
    XCTAssertTrue(plan.waitForExistence(timeout: 6))
    XCTAssertEqual(row.label, label)
    plan.tap()
    let forecast = app.staticTexts["review.plan.forecast"]
    XCTAssertTrue(forecast.waitForExistence(timeout: 8))
    let rows = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'review.plan.task.'"))
    let original = rows.allElementsBoundByIndex.map(\.identifier)
    XCTAssertFalse(original.isEmpty)
    let first = rows.firstMatch
    let initial = first.isSelected
    if first.label.localizedCaseInsensitiveContains("due today") { XCTAssertFalse(initial) }
    first.tap()
    XCTAssertNotEqual(first.isSelected, initial)
    capture("Select tomorrow")
    app.buttons["review.plan.cancel"].tap()
    XCTAssertTrue(plan.waitForExistence(timeout: 5))
    plan.tap()
    XCTAssertTrue(forecast.waitForExistence(timeout: 8))
    XCTAssertEqual(rows.allElementsBoundByIndex.map(\.identifier), original)
    XCTAssertEqual(first.isSelected, initial)
    for row in rows.allElementsBoundByIndex where row.isSelected { row.tap() }
    let move = app.buttons["review.plan.move"]
    XCTAssertFalse(move.isEnabled)
    first.tap()
    XCTAssertTrue(move.isEnabled)
    capture("Confirm tomorrow")
    move.tap()
    let undo = app.buttons["today.schedule.undo.button"]
    XCTAssertTrue(undo.waitForExistence(timeout: 6))
    let duplicated = app.buttons["mobile.undo.button"].exists
    capture("Schedule after move")
    XCTAssertTrue(undo.isHittable)
    let use = app.buttons["today.suggestion.use"]
    let canAccept = use.exists && use.isHittable && !use.frame.intersects(undo.frame)
    let stillPlanning = plan.exists
    undo.tap()
    XCTAssertTrue(undo.waitForNonExistence(timeout: 5))
    XCTAssertFalse(duplicated)
    XCTAssertFalse(stillPlanning)
    XCTAssertTrue(canAccept, app.debugDescription)
    XCTAssertTrue(use.isHittable)
  }

  @MainActor func testSuggestedTimesKeepConfirmationReachableWhileInspectingOverflow() {
    continueAfterFailure = false
    let app = LorvexApp()
    // A late clock leaves room for one task even when a previous test
    // already populated the sample workspace and seeding is a no-op.
    app.launchArguments = [
      "-setupCompleted", "YES", "-lorvexSeedSampleData",
      "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL",
      "-lorvexPreviewNow", "21:50", "-lorvexUIPreviewSuggestedTimes", "-lorvexOpenURL", "lorvex://tab/today",
      "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
    ]
    app.launch()
    let remainder = app.buttons["today.suggestion.remainder"]
    XCTAssertTrue(remainder.waitForExistence(timeout: 15), app.debugDescription)
    let use = app.buttons["today.suggestion.use"]
    XCTAssertTrue(use.isHittable)
    XCTAssertGreaterThanOrEqual(use.frame.height, 44)
    let dismiss = app.buttons["today.suggestion.dismiss"]
    XCTAssertTrue(dismiss.isHittable)
    XCTAssertLessThan(dismiss.frame.maxY, use.frame.minY)
    XCTAssertGreaterThan(use.frame.width, app.frame.width * 0.8)
    let row = app.descendants(matching: .any).matching(identifier: "today.suggestion.wontFit").firstMatch
    XCTAssertFalse(row.exists)
    remainder.tap()
    XCTAssertTrue(row.waitForExistence(timeout: 5))
    XCTAssertFalse(app.buttons["today.schedule.clear"].exists)
    let y = use.frame.midY
    app.swipeUp()
    XCTAssertTrue(use.isHittable)
    XCTAssertEqual(use.frame.midY, y, accuracy: 2)
    use.tap()
    XCTAssertTrue(use.waitForNonExistence(timeout: 10))
    let undo = app.buttons["today.schedule.undo.button"]
    XCTAssertTrue(undo.waitForExistence(timeout: 6), app.debugDescription)
    XCTAssertTrue(undo.isHittable)
    XCTAssertGreaterThanOrEqual(undo.frame.height, 44)
    let shot = XCTAttachment(screenshot: app.screenshot())
    shot.name = "Schedule undo at accessibility size"
    shot.lifetime = .keepAlways
    add(shot)
    undo.tap()
    XCTAssertTrue(undo.waitForNonExistence(timeout: 5))
    XCTAssertTrue(app.buttons["today.schedule.done"].waitForExistence(timeout: 5))
  }

  @MainActor func testUndoClearedTimesFromTheScheduleSheet() {
    continueAfterFailure = false
    let app = openScheduleFromSeed()
    let menu = app.buttons["today.schedule.menu"]
    XCTAssertTrue(menu.waitForExistence(timeout: 6))
    menu.tap()
    let clear = app.buttons["today.schedule.clear"]
    XCTAssertTrue(clear.waitForExistence(timeout: 5), app.debugDescription)
    clear.tap()
    let confirm = app.buttons["Clear Times"].firstMatch
    XCTAssertTrue(confirm.waitForExistence(timeout: 5), app.debugDescription)
    confirm.tap()
    let undo = app.buttons["today.schedule.undo.button"]
    XCTAssertTrue(undo.waitForExistence(timeout: 8), app.debugDescription)
    XCTAssertFalse(menu.exists)
    XCTAssertTrue(undo.isHittable)
    let shot = XCTAttachment(screenshot: app.screenshot())
    shot.name = "Undo cleared times"
    shot.lifetime = .keepAlways
    add(shot)
    undo.tap()
    XCTAssertTrue(menu.waitForExistence(timeout: 8))
    XCTAssertFalse(undo.exists)
  }

  @MainActor func testScheduleMarksTheCurrentMeetingOnly() {
    continueAfterFailure = false
    let app = openScheduleFromSeed(at: "14:10")
    func event(_ title: String) -> XCUIElement {
      app.buttons.matching(
        NSPredicate(format: "identifier == %@ AND label CONTAINS %@", "today.schedule.event", title)
      ).firstMatch
    }
    let current = event("1:1 with Alex")
    let upcoming = event("Design review")
    XCTAssertTrue(current.waitForExistence(timeout: 6))
    XCTAssertEqual(current.value as? String, "Now")
    XCTAssertTrue(upcoming.exists)
    XCTAssertNotEqual(upcoming.value as? String, "Now")
    captureSchedule("Current and upcoming meetings")
  }

  @MainActor private func openScheduleFromSeed(at clock: String = "11:20") -> XCUIApplication {
    let app = LorvexApp()
    app.launchArguments = [
      "-setupCompleted", "YES", "-lorvexSeedSampleData",
      "-lorvexPreviewNow", clock, "-lorvexOpenURL", "lorvex://tab/today",
      "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
    ]
    app.launch()
    let schedule = app.buttons["today.schedule.open"]
    XCTAssertTrue(schedule.waitForExistence(timeout: 12))
    schedule.tap()
    XCTAssertTrue(app.navigationBars["Schedule"].waitForExistence(timeout: 6))
    return app
  }

  @MainActor func testCompletedTimedTaskRemainsReachableFromToday() {
    continueAfterFailure = false
    let app = LorvexApp()
    app.launchArguments = [
      "-setupCompleted", "YES", "-lorvexPreviewNow", "11:20",
      "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
    ]
    app.launch()
    let title = "Proofread the outline " + UUID().uuidString.prefix(5)
    app.buttons["Capture"].firstMatch.tap()
    let field = app.descendants(matching: .any).matching(identifier: "mobileCapture.title").firstMatch
    field.tap()
    field.typeText("\(title) today at 9am for 30 min")
    app.buttons["mobileCapture.confirm"].tap()
    let complete = app.buttons["Complete \(title), Inbox"]
    XCTAssertTrue(complete.waitForExistence(timeout: 10), app.debugDescription)
    complete.tap()
    XCTAssertTrue(complete.waitForNonExistence(timeout: 10))
    let schedule = app.buttons["today.schedule.open"]
    XCTAssertTrue(schedule.waitForExistence(timeout: 10), app.debugDescription)
    schedule.tap()
    XCTAssertTrue(app.navigationBars["Schedule"].waitForExistence(timeout: 6))
    let row = app.buttons.matching(
      NSPredicate(
        format: "identifier BEGINSWITH 'today.schedule.task.' AND label CONTAINS %@", title)
    ).firstMatch
    let earlier = app.buttons["today.schedule.earlier.toggle"]
    if earlier.exists && !row.exists { earlier.tap() }
    XCTAssertTrue(row.waitForExistence(timeout: 8), app.debugDescription)
    XCTAssertEqual(row.value as? String, "Completed", app.debugDescription)
  }

  @MainActor func testHandoffUsesTheTaskDetailInsteadOfStartingForTheAssistant() {
    continueAfterFailure = false
    let app = LorvexApp()
    app.launchArguments = [
      "-setupCompleted", "YES", "-lorvexSeedSampleData", "-lorvexPreviewNow", "11:20",
      "-lorvexOpenURL", "lorvex://tab/today", "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
    ]
    app.launch()
    // The sample writer commits tasks and calendar entries separately.
    // Exercise the handoff on the complete sample, including the row above it.
    let meeting = app.buttons.matching(
      NSPredicate(
        format: "(identifier == %@ OR identifier == %@) AND label CONTAINS %@",
        "today.appointment", "today.schedule.event", "1:1 with Alex")
    ).firstMatch
    XCTAssertTrue(meeting.waitForExistence(timeout: 20), app.debugDescription)
    if meeting.identifier == "today.appointment" {
      XCTAssertGreaterThanOrEqual(meeting.frame.height, 44)
    }
    let waiting = app.buttons.matching(
      NSPredicate(
        format: "label CONTAINS %@ AND label CONTAINS %@", "Refactor the sync layer", "With assistant")
    ).firstMatch
    XCTAssertTrue(waiting.waitForExistence(timeout: 20), app.debugDescription)
    // Other work may already be started. Only this task must be absent.
    let work = app.buttons.matching(
      NSPredicate(
        format: "identifier BEGINSWITH 'today.work.action.' AND value == %@", "Refactor the sync layer")
    ).firstMatch
    XCTAssertFalse(work.exists, app.debugDescription)
    let snapshot = XCTAttachment(screenshot: app.screenshot())
    snapshot.name = "With assistant"
    snapshot.lifetime = .keepAlways
    add(snapshot)
    waiting.tap()
    let opened = app.buttons["task.detail.complete"]
    XCTAssertTrue(opened.waitForExistence(timeout: 8), app.debugDescription)
    XCTAssertEqual(opened.label, "Complete Refactor the sync layer")
    let takeBack = app.buttons["task.detail.takeBack"]
    XCTAssertTrue(takeBack.waitForExistence(timeout: 8))
    XCTAssertTrue(takeBack.isHittable)
    XCTAssertGreaterThanOrEqual(takeBack.frame.height, 44)
    let start = app.buttons["task.detail.start"]
    XCTAssertFalse(start.exists)
    XCTAssertTrue(app.buttons["task.detail.defer"].isHittable)
    takeBack.tap()
    XCTAssertTrue(takeBack.waitForNonExistence(timeout: 8))
    XCTAssertTrue(start.waitForExistence(timeout: 5))
    XCTAssertTrue(start.isHittable)
    app.backButton.tap()
    XCTAssertTrue(work.waitForExistence(timeout: 10))
    XCTAssertEqual(work.label, "Start")
    // Restore the seeded assignment for other scenarios in this installation.
    restoreSeededHandoff(app)
  }

  @MainActor private func restoreSeededHandoff(_ app: XCUIApplication) {
    let row = app.buttons.matching(
      NSPredicate(
        format: "identifier BEGINSWITH 'mobile.task.row.' AND label BEGINSWITH %@", "Refactor the sync layer")
    ).firstMatch
    XCTAssertTrue(row.waitForExistence(timeout: 8))
    row.tap()
    let hand = app.buttons["task.detail.handToAssistant"]
    XCTAssertTrue(hand.waitForExistence(timeout: 8))
    if !hand.isHittable { app.swipeUp() }
    hand.tap()
    let confirm = app.buttons["handoff.confirm"]
    XCTAssertTrue(confirm.waitForExistence(timeout: 6))
    confirm.tap()
    XCTAssertTrue(app.buttons["task.detail.takeBack"].waitForExistence(timeout: 8))
  }

  @MainActor func testHandoffAtAccessibilitySizeKeepsBothChoicesReachable() {
    continueAfterFailure = false
    let app = LorvexApp()
    app.launchArguments = [
      "-setupCompleted", "YES", "-lorvexSeedSampleData",
      "-lorvexOpenURL", "lorvex://findtask/Reply%20to%20the%20investor%20update%20email",
      "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityL",
      "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
    ]
    app.launch()
    let hand = app.buttons["task.detail.handToAssistant"]
    XCTAssertTrue(app.taskTitle.waitForExistence(timeout: 25), app.debugDescription)
    if !hand.exists || !hand.isHittable { app.swipeUp(velocity: .slow) }
    XCTAssertTrue(hand.waitForExistence(timeout: 5), app.debugDescription)
    hand.tap()
    let cancel = app.buttons["handoff.cancel"]
    XCTAssertTrue(cancel.waitForExistence(timeout: 8))
    let field = app.descendants(matching: .any)["handoff.instructions"].firstMatch
    XCTAssertTrue(field.waitForExistence(timeout: 5))
    field.tap()
    field.typeText("Follow up")
    let confirm = app.buttons["handoff.confirm"]
    let shot = XCTAttachment(screenshot: app.screenshot())
    shot.name = "Large handoff"
    shot.lifetime = .keepAlways
    add(shot)
    XCTAssertTrue(confirm.isHittable)
    XCTAssertTrue(cancel.isHittable)
    XCTAssertFalse(confirm.frame.intersects(cancel.frame))
    cancel.tap()
    XCTAssertTrue(app.buttons["task.detail.markRead"].waitForExistence(timeout: 5))
  }

  @MainActor func testCancelThenHandOffWithInstructionsAndTakeBack() {
    continueAfterFailure = false
    let app = LorvexApp()
    app.launchArguments = [
      "-setupCompleted", "YES", "-lorvexSeedSampleData",
      "-lorvexOpenURL", "lorvex://findtask/Review%20the%20Q3%20planning%20doc",
      "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
    ]
    app.launch()
    let hand = app.buttons["task.detail.handToAssistant"]
    XCTAssertTrue(hand.waitForExistence(timeout: 20), app.debugDescription)
    for _ in 0..<3 where !hand.isHittable { app.swipeUp() }
    hand.tap()
    let cancel = app.buttons["handoff.cancel"]
    XCTAssertTrue(cancel.waitForExistence(timeout: 8), app.debugDescription)
    let field = app.descendants(matching: .any)["handoff.instructions"].firstMatch
    XCTAssertTrue(field.waitForExistence(timeout: 6))
    field.tap()
    field.typeText("Discard this")
    cancel.tap()
    XCTAssertTrue(cancel.waitForNonExistence(timeout: 5))
    XCTAssertTrue(hand.isHittable)
    hand.tap()
    XCTAssertTrue(field.waitForExistence(timeout: 6))
    field.tap()
    let request = "List two options. Keep the original document unchanged."
    field.typeText(request)
    let confirm = app.buttons["handoff.confirm"]
    XCTAssertTrue(confirm.isHittable)
    let shot = XCTAttachment(screenshot: app.screenshot())
    shot.name = "Handoff instructions"
    shot.lifetime = .keepAlways
    add(shot)
    confirm.tap()
    let takeBack = app.buttons["task.detail.takeBack"]
    XCTAssertTrue(takeBack.waitForExistence(timeout: 8), app.debugDescription)
    if !takeBack.isHittable { app.swipeDown() }
    let shown = app.staticTexts["task.detail.handoffRequest"]
    XCTAssertTrue(shown.waitForExistence(timeout: 5), app.debugDescription)
    XCTAssertEqual(shown.label, request)
    XCTAssertTrue(app.staticTexts["Your request"].isHittable)
    XCTAssertFalse(app.buttons["task.detail.start"].exists)
    let submitted = XCTAttachment(screenshot: app.screenshot())
    submitted.name = "Request with assistant"
    submitted.lifetime = .keepAlways
    add(submitted)
    takeBack.tap()
    XCTAssertTrue(shown.waitForNonExistence(timeout: 8))
  }

  @MainActor func testUpcomingPersonalBlockOpensWithoutStartingAndYieldsToMeetingWhenDone() {
    continueAfterFailure = false
    let app = LorvexApp()
    app.launchArguments = [
      "-setupCompleted", "YES", "-lorvexSeedSampleData", "-lorvexPreviewNow", "10:00",
      "-lorvexOpenURL", "lorvex://tab/today", "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
    ]
    app.launch()
    let action = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'today.work.action.'")).firstMatch
    XCTAssertTrue(action.waitForExistence(timeout: 20), app.debugDescription)
    let currentID = action.identifier
    let currentAction = action.label
    let title = "Send the proposal"
    app.buttons["Capture"].firstMatch.tap()
    let field = app.descendants(matching: .any).matching(identifier: "mobileCapture.title").firstMatch
    XCTAssertTrue(field.waitForExistence(timeout: 6))
    field.tap()
    field.typeText("\(title) today at 10:45am for 10 min")
    app.buttons["mobileCapture.confirm"].tap()
    let next = app.buttons["today.work.nextTask"]
    XCTAssertTrue(next.waitForExistence(timeout: 10), app.debugDescription)
    XCTAssertTrue(next.label.contains(title), next.label)
    XCTAssertTrue(next.label.contains("45"), next.label)
    XCTAssertFalse(app.buttons["today.appointment"].exists)
    XCTAssertGreaterThanOrEqual(next.frame.height, 44)
    XCTAssertLessThanOrEqual(action.frame.maxY, next.frame.minY)
    let shot = XCTAttachment(screenshot: app.screenshot())
    shot.name = "Next personal block"
    shot.lifetime = .keepAlways
    add(shot)
    next.tap()
    XCTAssertTrue(app.buttons["task.detail.row.doOn"].waitForExistence(timeout: 8), app.debugDescription)
    XCTAssertTrue(app.buttons["Start"].firstMatch.exists, app.debugDescription)
    app.backButton.tap()
    XCTAssertTrue(next.waitForExistence(timeout: 8))
    XCTAssertEqual(app.buttons[currentID].label, currentAction)
    let complete = app.buttons["Complete \(title), Inbox"]
    XCTAssertTrue(complete.waitForExistence(timeout: 8), app.debugDescription)
    // Rows pass under the floating tab bar, where a tap would reach the bar.
    if complete.frame.maxY > app.buttons["Capture"].firstMatch.frame.minY { app.swipeUp() }
    complete.tap()
    XCTAssertTrue(next.waitForNonExistence(timeout: 10))
    XCTAssertTrue(app.buttons["today.appointment"].waitForExistence(timeout: 8))
  }

  @MainActor func testFocusCardSeparatesAppointmentFromStart() {
    continueAfterFailure = false
    let app = LorvexApp()
    // The planning review belongs to the person. The later block is delegated.
    app.launchArguments = [
      "-setupCompleted", "YES", "-lorvexSeedSampleData", "-lorvexPreviewNow", "10:00",
      "-lorvexOpenURL", "lorvex://tab/today", "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
    ]
    app.launch()
    let appointment = app.buttons["today.appointment"]
    XCTAssertTrue(appointment.waitForExistence(timeout: 20), app.debugDescription)
    let action = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'today.work.action.'")).firstMatch
    XCTAssertTrue(action.waitForExistence(timeout: 8))
    let taskActionID = action.identifier
    XCTAssertEqual(action.label, "Start")
    XCTAssertGreaterThanOrEqual(action.frame.height, 44)
    XCTAssertGreaterThanOrEqual(appointment.frame.height, 44)
    XCTAssertLessThanOrEqual(action.frame.maxY, appointment.frame.minY)
    appointment.tap()
    let close = app.buttons["mobileEditCalendarEvent.cancel"]
    XCTAssertTrue(close.waitForExistence(timeout: 8), app.debugDescription)
    close.tap()
    XCTAssertTrue(action.waitForExistence(timeout: 8))
    action.tap()
    XCTAssertTrue(app.buttons["task.detail.row.doOn"].waitForExistence(timeout: 10), app.debugDescription)
    app.backButton.tap()
    let resume = app.buttons[taskActionID]
    XCTAssertTrue(resume.waitForExistence(timeout: 8), app.debugDescription)
    XCTAssertEqual(resume.label, "Continue")
  }

  @MainActor func testOpenTaskFromWorkload() {
    continueAfterFailure = false
    let app = LorvexApp()
    app.launchArguments = [
      "-setupCompleted", "YES", "-lorvexSeedSampleData", "-lorvexPreviewNow", "11:20",
      "-lorvexOpenURL", "lorvex://tab/today", "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
    ]
    app.launch()
    let summary = app.buttons["today.workload"]
    XCTAssertTrue(summary.waitForExistence(timeout: 12))
    // AX can report a 44 pt frame as 43.99999999999997 after conversion.
    XCTAssertGreaterThanOrEqual(summary.frame.height, 44 - 1e-9)
    XCTAssertTrue(summary.label.contains("No estimate"))
    let standing = app.descendants(matching: .any)["today.schedulePane"].firstMatch.exists
    let events = (standing ? app.staticTexts : app.buttons)["today.headline.events"]
    XCTAssertTrue(events.waitForExistence(timeout: 10))
    XCTAssertTrue(events.label.contains("timed events left"))
    if app.frame.width >= 400 {
      XCTAssertGreaterThan(events.frame.minX, summary.frame.maxX)
      XCTAssertEqual(events.frame.midY, summary.frame.midY, accuracy: 3)
    }
    summary.tap()
    let needed = app.descendants(matching: .any)["today.workload.needed"].firstMatch
    let available = app.descendants(matching: .any)["today.workload.available"].firstMatch
    XCTAssertTrue(available.waitForExistence(timeout: 6), app.debugDescription)
    XCTAssertTrue(needed.label.contains("No estimate"), needed.label)
    XCTAssertTrue(available.label.contains("Time available"), available.label)
    let reply = app.buttons.matching(
      NSPredicate(format: "identifier BEGINSWITH 'today.workload.task.' AND label CONTAINS 'Reply to the investor'")
    ).firstMatch
    XCTAssertTrue(reply.waitForExistence(timeout: 6), app.debugDescription)
    reply.tap()
    XCTAssertTrue(app.buttons["task.detail.row.doOn"].waitForExistence(timeout: 10), app.debugDescription)
    app.backButton.tap()
    XCTAssertTrue(summary.waitForExistence(timeout: 6))
    let pane = app.descendants(matching: .any)["today.schedulePane"].firstMatch
    XCTAssertTrue(pane.exists || app.buttons["today.schedule.open"].isHittable)
    XCTAssertFalse(app.descendants(matching: .any)["today.strip"].exists)
  }

  @MainActor func testEventCountOpensScheduleWithoutAnyTasksLeft() throws {
    continueAfterFailure = false
    let app = LorvexApp()
    app.launchArguments = [
      "-setupCompleted", "YES", "-lorvexSeedSampleData", "-lorvexPreviewNow", "11:20",
      "-lorvexPreviewDayState", "allDone", "-lorvexOpenURL", "lorvex://tab/today",
      "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
    ]
    app.launch()
    XCTAssertTrue(app.staticTexts["today.date"].waitForExistence(timeout: 25), app.debugDescription)
    if app.descendants(matching: .any)["today.schedulePane"].firstMatch.exists {
      XCTAssertFalse(app.buttons["today.headline.events"].exists)
      return
    }
    let events = app.buttons["today.headline.events"]
    XCTAssertTrue(events.waitForExistence(timeout: 8), app.debugDescription)
    XCTAssertTrue(events.label.contains("timed events left"))
    XCTAssertGreaterThanOrEqual(events.frame.height, 44)
    XCTAssertFalse(app.buttons["today.workload"].exists)
    captureSchedule("No tasks left with events ahead")
    events.tap()
    XCTAssertTrue(app.navigationBars["Schedule"].waitForExistence(timeout: 8))
  }

  @MainActor func testOpenScheduleFromSummary() {
    checkSchedule()
  }

  @MainActor func testOpenScheduleAtAccessibilitySize() {
    checkSchedule(arguments: ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"])
  }

  @MainActor private func checkSchedule(arguments: [String] = []) {
    continueAfterFailure = false
    let app = LorvexApp()
    app.launchArguments =
      [
        "-setupCompleted", "YES", "-lorvexSeedSampleData", "-lorvexPreviewNow", "11:20",
        "-lorvexOpenURL", "lorvex://tab/today", "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
      ] + arguments
    app.launch()
    let schedule = app.buttons["today.schedule.open"]
    XCTAssertTrue(schedule.waitForExistence(timeout: 12))
    XCTAssertEqual(schedule.label, "Schedule")
    XCTAssertTrue(schedule.isHittable)
    // An icon-only control can still announce “Schedule” to VoiceOver.
    // The English icon and visible title together occupy more than 60 points.
    XCTAssertGreaterThan(schedule.frame.width, 60)
    let date = app.staticTexts["today.date"]
    XCTAssertTrue(date.waitForExistence(timeout: 6))
    XCTAssertLessThanOrEqual(schedule.frame.maxY, date.frame.minY)
    XCTAssertTrue(app.buttons["today.toolbar.settings"].isHittable)
    XCTAssertFalse(app.descendants(matching: .any)["today.strip"].exists)
    let shot = XCTAttachment(screenshot: app.screenshot())
    shot.name = arguments.isEmpty ? "Today" : "Today at accessibility size"
    shot.lifetime = .keepAlways
    add(shot)
    schedule.tap()
    XCTAssertTrue(app.navigationBars["Schedule"].waitForExistence(timeout: 6))
  }
}
