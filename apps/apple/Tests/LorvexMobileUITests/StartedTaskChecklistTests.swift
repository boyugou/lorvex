import XCTest

final class StartedTaskChecklistTests: XCTestCase {
  @MainActor
  func testChecklistCountUpdatesInSearch() {
    continueAfterFailure = false
    let app = LorvexApp()
    app.launchArguments = [
      "-setupCompleted", "YES", "-lorvexSeedSampleData", "-lorvexPreviewDayState", "checklist",
      "-lorvexOpenURL", "lorvex://tab/tasks/search/agenda", "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
      "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityL",
    ]
    app.launch()
    // Today can briefly show the same task with its next step instead of the search summary.
    let results = app.descendants(matching: .any).matching(identifier: "mobileTasksHome.root").firstMatch
    let row = offsiteRow(results)
    XCTAssertTrue(row.waitForExistence(timeout: 25), app.debugDescription)
    XCTAssertTrue(row.label.contains("Checklist, 0 of 2 completed"), row.label)
    row.tap()
    let first = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Confirm session topics'")).firstMatch
    XCTAssertTrue(first.waitForExistence(timeout: 8))
    first.tap()
    XCTAssertTrue(first.waitForNonExistence(timeout: 8))
    app.backButton.tap()
    XCTAssertTrue(row.waitForExistence(timeout: 8))
    expectation(for: NSPredicate(format: "label CONTAINS 'Checklist, 1 of 2 completed'"), evaluatedWith: row)
    waitForExpectations(timeout: 8)
    let shot = XCTAttachment(screenshot: app.screenshot())
    shot.name = "Checklist in search"
    shot.lifetime = .keepAlways
    add(shot)
  }

  @MainActor
  private func offsiteRow(_ app: XCUIElement) -> XCUIElement {
    app.buttons.matching(
      NSPredicate(format: "identifier BEGINSWITH 'mobile.task.row.' AND label BEGINSWITH 'Draft the team offsite'")
    ).firstMatch
  }

  @MainActor
  private func checklistToday(largeText: Bool = false) -> LorvexApp {
    continueAfterFailure = false
    let app = LorvexApp()
    app.launchArguments = [
      "-setupCompleted", "YES", "-lorvexSeedSampleData",
      "-lorvexPreviewNow", "20:00", "-lorvexPreviewDayState", "checklist",
      "-lorvexOpenURL", "lorvex://tab/today", "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
    ]
    if largeText {
      app.launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityL"]
    }
    app.launch()
    return app
  }

  @MainActor
  func testLastStepLeavesTaskOpenAndCanBeUndoneWithLargeText() {
    let app = checklistToday(largeText: true)
    let row = offsiteRow(app)
    let step = app.buttons["today.work.nextStep"]
    let undo = app.buttons["today.work.undoStep"]
    XCTAssertTrue(step.waitForExistence(timeout: 35))
    step.tap()
    XCTAssertTrue(undo.waitForExistence(timeout: 8))
    XCTAssertEqual(step.value as? String, "1/2")
    XCTAssertFalse(step.frame.intersects(undo.frame))
    let active = XCTAttachment(screenshot: app.screenshot())
    active.name = "Large next step"
    active.lifetime = .keepAlways
    add(active)
    step.tap()
    XCTAssertTrue(step.waitForNonExistence(timeout: 8))
    XCTAssertTrue(row.label.contains("Checklist, 2 of 2 completed"), row.label)
    let complete = XCTAttachment(screenshot: app.screenshot())
    complete.name = "Last step checked"
    complete.lifetime = .keepAlways
    add(complete)
    undo.tap()
    XCTAssertTrue(step.waitForExistence(timeout: 8))
    XCTAssertEqual(step.value as? String, "1/2")
    XCTAssertFalse(row.label.contains("Checklist,"))
  }

  /// Like the other sample-day scenarios, start on a fresh simulator.
  @MainActor
  func testTodayChecksOnlyOneStepAndCanUndoWithoutOpeningDetails() {
    let app = checklistToday()
    let step = app.buttons["today.work.nextStep"]
    let undo = app.buttons["today.work.undoStep"]
    let resume = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'today.work.action.'")).firstMatch
    XCTAssertTrue(step.waitForExistence(timeout: 35), app.debugDescription)
    XCTAssertTrue(step.label.contains("Confirm session topics"))
    XCTAssertEqual(step.value as? String, "0/2")
    let row = offsiteRow(app)
    XCTAssertTrue(row.exists)
    XCTAssertFalse(row.label.contains("Checklist,"))
    step.assertTapHeight()
    XCTAssertLessThanOrEqual(step.frame.maxY, resume.frame.minY)
    step.doubleTap()
    XCTAssertTrue(undo.waitForExistence(timeout: 8), app.debugDescription)
    XCTAssertTrue(step.label.contains("Share the draft"))
    XCTAssertEqual(step.value as? String, "1/2")
    XCTAssertFalse(step.frame.intersects(undo.frame))
    undo.assertTapHeight()
    XCTAssertEqual(resume.label, "Continue")
    let proof = XCTAttachment(screenshot: app.screenshot())
    proof.name = "Today step"
    proof.lifetime = .keepAlways
    add(proof)
    undo.tap()
    XCTAssertTrue(undo.waitForNonExistence(timeout: 8))
    XCTAssertTrue(step.label.contains("Confirm session topics"))
    XCTAssertEqual(step.value as? String, "0/2")
    resume.tap()
    XCTAssertTrue(app.taskTitle.waitForExistence(timeout: 8))
    let first = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Confirm session topics'")).firstMatch
    XCTAssertTrue(first.waitForExistence(timeout: 8))
    XCTAssertEqual(first.value as? String, "Not Completed")
  }

  @MainActor
  func testEditStepKeepsItsPlaceAndUpdatesToday() {
    let app = checklistToday()
    let next = app.buttons["today.work.nextStep"]
    XCTAssertTrue(next.waitForExistence(timeout: 35))
    let resume = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'today.work.action.'")).firstMatch
    resume.tap()
    XCTAssertTrue(app.taskTitle.waitForExistence(timeout: 8))
    let first = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Confirm session topics'")).firstMatch
    XCTAssertTrue(first.waitForExistence(timeout: 8))
    let original = first.label
    let id = first.identifier
    first.swipeLeft()
    let edit = app.buttons["Edit"].firstMatch
    XCTAssertTrue(edit.waitForExistence(timeout: 5), app.debugDescription)
    func record(_ name: String) {
      let shot = XCTAttachment(screenshot: app.screenshot())
      shot.name = name
      shot.lifetime = .keepAlways
      add(shot)
    }
    record("Step actions")
    edit.tap()
    let done = app.buttons["task.detail.checklist.done"]
    XCTAssertTrue(done.waitForExistence(timeout: 5), app.debugDescription)
    XCTAssertFalse(done.isEnabled)
    let editor = app.textViews.matching(NSPredicate(format: "value == %@", original)).firstMatch
    XCTAssertTrue(editor.waitForExistence(timeout: 5), app.debugDescription)
    editor.typeText(" by Friday")
    record("Step editor")
    done.tap()
    XCTAssertTrue(done.waitForNonExistence(timeout: 8))
    XCTAssertEqual(first.identifier, id)
    XCTAssertEqual(first.label, original + " by Friday")
    XCTAssertEqual(first.value as? String, "Not Completed")
    record("Saved step")
    app.backButton.tap()
    XCTAssertTrue(next.waitForExistence(timeout: 8))
    XCTAssertTrue(next.label.contains(original + " by Friday"), next.label)
    XCTAssertEqual(next.value as? String, "0/2")
    record("Today updated")
  }

  @MainActor
  func testLongPressStepAndDiscardEditAtLargeText() {
    let app = checklistToday(largeText: true)
    let resume = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'today.work.action.'")).firstMatch
    XCTAssertTrue(resume.waitForExistence(timeout: 35))
    resume.tap()
    XCTAssertTrue(app.taskTitle.waitForExistence(timeout: 8))
    let first = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Confirm session topics'")).firstMatch
    XCTAssertTrue(first.waitForExistence(timeout: 8))
    let original = first.label
    first.press(forDuration: 0.8)
    let edit = app.buttons["Edit"].firstMatch
    XCTAssertTrue(edit.waitForExistence(timeout: 5), app.debugDescription)
    edit.tap()
    let editor = app.textViews.matching(NSPredicate(format: "value == %@", original)).firstMatch
    XCTAssertTrue(editor.waitForExistence(timeout: 5), app.debugDescription)
    editor.typeText(" tomorrow")
    let proof = XCTAttachment(screenshot: app.screenshot())
    proof.name = "Step editor"
    proof.lifetime = .keepAlways
    add(proof)
    app.buttons["Cancel"].firstMatch.tap()
    let discard = app.alerts.firstMatch.buttons["Discard"]
    XCTAssertTrue(discard.waitForExistence(timeout: 5))
    discard.tap()
    XCTAssertTrue(app.buttons["task.detail.checklist.done"].waitForNonExistence(timeout: 5))
    XCTAssertEqual(first.label, original)
    XCTAssertEqual(first.value as? String, "Not Completed")
  }

  @MainActor
  func testAddCompleteAndReopenTheFirstStepOfAStartedTask() {
    continueAfterFailure = false
    let app = LorvexApp()
    app.launchArguments = ["-setupCompleted", "YES", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
    app.launch()
    XCTAssertTrue(app.navigationBars["Today"].waitForExistence(timeout: 15))
    app.buttons["Capture"].firstMatch.tap()
    let field = app.descendants(matching: .any).matching(identifier: "mobileCapture.title").firstMatch
    XCTAssertTrue(field.waitForExistence(timeout: 8))
    field.tap()
    field.typeText("Check the transcript " + UUID().uuidString.prefix(6))
    app.buttons["mobileCapture.confirm"].tap()
    let receipt = app.buttons["capture.receipt.button"]
    XCTAssertTrue(receipt.waitForExistence(timeout: 10))
    receipt.tap()

    let start = app.buttons["task.detail.start"]
    XCTAssertTrue(start.waitForExistence(timeout: 8))
    start.tap()
    let checklist = app.buttons["task.detail.quick.checklist"]
    XCTAssertTrue(checklist.waitForExistence(timeout: 5))
    checklist.tap()
    let composer = app.textFields["task.detail.checklist.composer"]
    XCTAssertTrue(composer.waitForExistence(timeout: 5))
    composer.tap()
    let instruction = "Verify the quoted sentence"
    composer.typeText(instruction + "\n")

    let step = app.buttons.matching(NSPredicate(format: "label == %@", instruction)).firstMatch
    XCTAssertTrue(step.waitForExistence(timeout: 8))
    XCTAssertEqual(step.value as? String, "Not Completed")
    step.tap()
    XCTAssertTrue(step.waitForNonExistence(timeout: 8))
    let completed = app.buttons.containing(.staticText, identifier: "task.detail.checklist.completed").firstMatch
    XCTAssertTrue(completed.isHittable)
    completed.tap()
    XCTAssertTrue(step.waitForExistence(timeout: 5))
    XCTAssertEqual(step.value as? String, "Completed")
    step.tap()
    let pendingAgain = NSPredicate(format: "value == %@", "Not Completed")
    expectation(for: pendingAgain, evaluatedWith: step)
    waitForExpectations(timeout: 8)
    XCTAssertFalse(completed.exists)
  }

  @MainActor
  func testTaskShareOffersAssistantContextSeparately() {
    let app = openSample("lorvex://findtask/Reply%20to%20the%20investor%20update%20email")
    XCTAssertTrue(app.buttons["task.detail.more"].waitForExistence(timeout: 35))
    defer { app.terminate() }
    app.buttons["task.detail.more"].tap()
    let plain = app.buttons["Share"]
    let withContext = app.buttons["Share with Assistant Context"]
    XCTAssertTrue(plain.waitForExistence(timeout: 5))
    XCTAssertTrue(withContext.waitForExistence(timeout: 5))
    XCTAssertTrue(plain.isHittable && withContext.isHittable)
    XCTAssertLessThanOrEqual(plain.frame.maxY, withContext.frame.minY)
    let shot = XCTAttachment(screenshot: app.screenshot())
    shot.name = "Share choices"
    shot.lifetime = .keepAlways
    add(shot)
  }

  @MainActor
  func testTaskShareWithoutAssistantContextHasOneChoice() {
    let app = openBlockedTask()
    XCTAssertTrue(app.buttons["task.detail.more"].waitForExistence(timeout: 35))
    defer { app.terminate() }
    app.buttons["task.detail.more"].tap()
    XCTAssertTrue(app.buttons["Share"].waitForExistence(timeout: 5))
    XCTAssertFalse(app.buttons["Share with Assistant Context"].exists)
  }

  @MainActor
  func testTasksChoosesAReplyOutsideToday() throws {
    continueAfterFailure = false
    let app = LorvexApp()
    app.launchArguments = [
      "-setupCompleted", "YES", "-lorvexSeedSampleData", "-lorvexPreviewMultipleReplies",
      "-lorvexOpenURL", "lorvex://tab/tasks", "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
    ]
    app.launch()
    let link = app.buttons["tasks.assistantReplies"]
    XCTAssertTrue(link.waitForExistence(timeout: 35), app.debugDescription)
    XCTAssertEqual(link.value as? String, "2")
    link.tap()
    let title = "Submit the weekly timesheet"
    let choice = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", title)).firstMatch
    XCTAssertTrue(choice.waitForExistence(timeout: 8), app.debugDescription)
    XCTAssertTrue(choice.label.contains("Work"))
    let shot = XCTAttachment(screenshot: app.screenshot())
    shot.name = "Choose a reply"
    shot.lifetime = .keepAlways
    add(shot)
    choice.tap()
    XCTAssertTrue(app.showsTask(title, timeout: 10), app.debugDescription)
    let read = app.buttons["task.detail.markRead"]
    XCTAssertTrue(read.waitForExistence(timeout: 8))
    read.tap()
    XCTAssertTrue(read.waitForNonExistence(timeout: 8))
    app.backButton.tap()
    XCTAssertTrue(link.waitForExistence(timeout: 8))
    let remaining = app.buttons.matching(
      NSPredicate(
        format: "identifier == %@ AND value == %@", "tasks.assistantReplies", "Reply to the investor update email"
      )
    ).firstMatch
    XCTAssertTrue(remaining.waitForExistence(timeout: 8), app.debugDescription)
  }

  @MainActor
  func testTasksOpensReplyUntilExplicitlyMarkedRead() throws {
    continueAfterFailure = false
    let app = openSample("lorvex://tab/tasks")
    let link = app.buttons["tasks.assistantReplies"]
    XCTAssertTrue(link.waitForExistence(timeout: 35), app.debugDescription)
    XCTAssertEqual(link.label, "Assistant replied")
    link.assertTapHeight()
    let read = app.buttons["task.detail.markRead"]
    for mark in [false, true] {
      link.tap()
      XCTAssertTrue(app.showsTask("Reply to the investor update email", timeout: 10), app.debugDescription)
      XCTAssertTrue(read.waitForExistence(timeout: 8))
      if mark {
        read.tap()
        XCTAssertTrue(read.waitForNonExistence(timeout: 8))
        XCTAssertTrue(app.buttons["task.detail.complete"].exists)
      }
      app.backButton.tap()
      if !mark { XCTAssertTrue(link.waitForExistence(timeout: 8)) }
    }
    XCTAssertTrue(app.navigationBars["Tasks"].waitForExistence(timeout: 10), app.debugDescription)
    XCTAssertTrue(link.waitForNonExistence(timeout: 8), app.debugDescription)
  }

  @MainActor
  func testReturnedTaskMarksReadWithoutCompletingIt() throws {
    continueAfterFailure = false
    let app = openSample("lorvex://findtask/Reply%20to%20the%20investor%20update%20email")
    let markRead = app.buttons["task.detail.markRead"]
    XCTAssertTrue(markRead.waitForExistence(timeout: 35), app.debugDescription)
    XCTAssertEqual(markRead.label, "Mark as Read")
    markRead.tap()
    XCTAssertTrue(markRead.waitForNonExistence(timeout: 8))
    XCTAssertFalse(app.buttons["task.detail.takeBack"].exists)
    XCTAssertTrue(app.buttons["task.detail.complete"].exists)
    XCTAssertTrue(app.buttons["task.detail.start"].exists)
    XCTAssertTrue(app.staticTexts["Assistant Context"].firstMatch.exists)
    let shot = XCTAttachment(screenshot: app.screenshot())
    shot.name = "After reading"
    shot.lifetime = .keepAlways
    add(shot)
  }

  @MainActor
  func testShortTaskTitleAppearsOnlyOnceOnOpening() {
    let app = openSample("lorvex://findtask/Submit%20the%20weekly%20timesheet")
    XCTAssertTrue(app.taskTitle.waitForExistence(timeout: 35))
    XCTAssertTrue(app.taskTitle.isHittable)
    XCTAssertFalse(app.navigationBars.staticTexts["Submit the weekly timesheet"].exists)
  }

  @MainActor
  func testNavigationTitleFollowsTheScrollingHeadline() {
    continueAfterFailure = false
    let title = "Submit the weekly timesheet"
    let app = openSample(
      "lorvex://findtask/Submit%20the%20weekly%20timesheet", textSize: "UICTContentSizeCategoryAccessibilityL")
    let barTitle = app.navigationBars.staticTexts[title]
    XCTAssertTrue(app.taskTitle.waitForExistence(timeout: 35))
    XCTAssertTrue(app.taskTitle.isHittable)
    XCTAssertFalse(barTitle.exists)
    app.swipeUp()
    XCTAssertTrue(barTitle.waitForExistence(timeout: 6), app.debugDescription)
    app.swipeDown()
    XCTAssertTrue(app.taskTitle.waitForExistence(timeout: 6))
    XCTAssertTrue(barTitle.waitForNonExistence(timeout: 6))
  }

  @MainActor
  func testReturnedTaskKeepsReplyAndHandoffActionsAbovePlanningFields() {
    continueAfterFailure = false
    let app = openSample("lorvex://findtask/Reply%20to%20the%20investor%20update%20email")
    // The first cold launch seeds the entire workspace before navigating.
    XCTAssertTrue(app.taskTitle.waitForExistence(timeout: 35), app.debugDescription)
    let context = app.staticTexts["task.detail.delegation"].firstMatch
    XCTAssertTrue(context.waitForExistence(timeout: 8), app.debugDescription)
    XCTAssertEqual(context.label, "Assistant replied")
    let markRead = app.buttons["task.detail.markRead"]
    let delegate = app.buttons["task.detail.handToAssistant"]
    XCTAssertTrue(markRead.isHittable)
    XCTAssertEqual(markRead.label, "Mark as Read")
    XCTAssertFalse(app.buttons["task.detail.takeBack"].exists)
    XCTAssertTrue(delegate.isHittable)
    markRead.assertTapHeight()
    XCTAssertLessThan(context.frame.maxY, markRead.frame.minY)
    XCTAssertLessThanOrEqual(markRead.frame.maxY, app.buttons["task.detail.start"].frame.minY)
    let reply = XCTAttachment(screenshot: app.screenshot())
    reply.name = "Returned task"
    reply.lifetime = .keepAlways
    add(reply)
    XCTAssertTrue(app.buttons["task.detail.start"].isHittable)
    checkReminderChoices(app)
  }

  @MainActor
  func testRereadAssistantContextWithoutDiscardingTheDraft() {
    continueAfterFailure = false
    let app = openSample("lorvex://findtask/Reply%20to%20the%20investor%20update%20email")
    let hand = app.buttons["task.detail.handToAssistant"]
    XCTAssertTrue(hand.waitForExistence(timeout: 35), app.debugDescription)
    let read = app.buttons["task.detail.markRead"]
    hand.assertTapHeight()
    if app.frame.width >= 390 {
      XCTAssertEqual(read.frame.midY, hand.frame.midY, accuracy: 2)
      XCTAssertLessThan(read.frame.maxX, hand.frame.minX)
    }
    hand.tap()
    let excerpt = app.buttons["handoff.context"]
    XCTAssertTrue(excerpt.waitForExistence(timeout: 8), app.debugDescription)
    let field = app.descendants(matching: .any)["handoff.instructions"].firstMatch
    field.tap()
    let draft = "Suggest a shorter subject"
    field.typeText(draft)
    expectValue(draft, in: field)
    excerpt.assertTapHeight()
    XCTAssertTrue(excerpt.isHittable)
    let folded = XCTAttachment(screenshot: app.screenshot())
    folded.name = "Follow-up draft"
    folded.lifetime = .keepAlways
    add(folded)
    excerpt.tap()
    let reference = app.staticTexts["handoff.context.text"].firstMatch
    XCTAssertTrue(reference.waitForExistence(timeout: 6), app.debugDescription)
    XCTAssertTrue(reference.label.contains("Drafts folder"))
    excerpt.assertTapHeight()
    XCTAssertEqual(field.value as? String, draft)
    XCTAssertTrue(app.buttons["handoff.confirm"].isHittable)
    let opened = XCTAttachment(screenshot: app.screenshot())
    opened.name = "Follow-up reference"
    opened.lifetime = .keepAlways
    add(opened)
    app.buttons["handoff.cancel"].tap()
    XCTAssertTrue(excerpt.waitForNonExistence(timeout: 5))
    XCTAssertTrue(read.isHittable)
  }

  @MainActor
  func testLargeGermanReplyKeepsItsLastSentenceAboveTheActions() {
    continueAfterFailure = false
    let app = LorvexApp()
    app.launchArguments = [
      "-setupCompleted", "YES", "-lorvexSeedSampleData", "-lorvexOpenURL", "lorvex://firsttask",
      "-AppleLanguages", "(de)", "-AppleLocale", "de_DE",
      "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityL",
    ]
    app.launch()
    XCTAssertTrue(app.taskTitle.waitForExistence(timeout: 35), app.debugDescription)
    let reply = app.staticTexts.matching(
      NSPredicate(format: "label ENDSWITH %@", "prüfen und abschicken.")
    ).firstMatch
    XCTAssertTrue(reply.waitForExistence(timeout: 8), app.debugDescription)
    let read = app.buttons["task.detail.markRead"]
    if !read.exists || !read.isHittable {
      app.swipeUp(velocity: .slow)
    }
    XCTAssertTrue(read.waitForExistence(timeout: 5))
    XCTAssertLessThanOrEqual(reply.frame.maxY, read.frame.minY)
    let shot = XCTAttachment(screenshot: app.screenshot())
    shot.name = "German reply before acknowledgement"
    shot.lifetime = .keepAlways
    add(shot)
  }

  @MainActor
  func testReturnedTaskKeepsBothChoicesDistinctAtAccessibilitySizes() {
    continueAfterFailure = false
    let app = openSample(
      "lorvex://findtask/Reply%20to%20the%20investor%20update%20email",
      textSize: "UICTContentSizeCategoryAccessibilityL")
    let delegate = app.buttons["task.detail.handToAssistant"]
    let markRead = app.buttons["task.detail.markRead"]
    XCTAssertTrue(app.taskTitle.waitForExistence(timeout: 35), app.debugDescription)
    let bar = app.tabBars.firstMatch
    // On an SE the reply fills the viewport. Scroll the list before
    // querying its next cell, which is created only as it approaches.
    if !delegate.exists || !delegate.isHittable || (bar.exists && delegate.frame.maxY > bar.frame.minY) {
      app.swipeUp(velocity: .slow)
    }
    XCTAssertTrue(delegate.waitForExistence(timeout: 5), app.debugDescription)
    XCTAssertTrue(markRead.waitForExistence(timeout: 5))
    let reply = XCTAttachment(screenshot: app.screenshot())
    reply.name = "Large reply"
    reply.lifetime = .keepAlways
    add(reply)
    XCTAssertLessThan(markRead.frame.maxY, delegate.frame.minY)
    XCTAssertEqual(markRead.frame.width, delegate.frame.width, accuracy: 1)
    for choice in [delegate, markRead] {
      XCTAssertTrue(choice.isHittable)
      choice.assertTapHeight()
      XCTAssertTrue(app.frame.contains(choice.frame))
      if bar.exists { XCTAssertLessThanOrEqual(choice.frame.maxY, bar.frame.minY) }
    }
  }

  @MainActor
  func testActionsAndReminderChoicesAreReachableWithoutSearchingBelowTheTabBar() {
    continueAfterFailure = false
    let app = openSample("lorvex://firsttask")
    XCTAssertTrue(app.taskTitle.waitForExistence(timeout: 35), app.debugDescription)
    let firstProperty = app.buttons["task.detail.row.doOn"]
    XCTAssertTrue(firstProperty.waitForExistence(timeout: 10))
    for id in ["start", "defer", "moveToSomeday"] {
      let action = app.buttons["task.detail." + id]
      XCTAssertTrue(action.isHittable)
      action.assertTapHeight()
      XCTAssertLessThanOrEqual(action.frame.maxY, firstProperty.frame.minY)
    }
    checkReminderChoices(app)
  }

  @MainActor
  func testPlanningActionsKeepTheirNamesAndSeparateTargetsInLargeGermanText() {
    continueAfterFailure = false
    let app = LorvexApp()
    app.launchArguments = [
      "-setupCompleted", "YES",
      "-lorvexOpenURL", "lorvex://sheet/capture/Plan%20lesen%20\(UUID().uuidString.prefix(5))",
      "-AppleLanguages", "(de)", "-AppleLocale", "de_DE",
      "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityL",
    ]
    app.launch()
    // The previous scenario may have seeded a workspace in another language.
    let save = app.buttons["mobileCapture.confirm"]
    XCTAssertTrue(save.waitForExistence(timeout: 15), app.debugDescription)
    save.tap()
    let receipt = app.buttons["capture.receipt.button"]
    XCTAssertTrue(receipt.waitForExistence(timeout: 10))
    receipt.tap()
    let start = app.buttons["task.detail.start"]
    XCTAssertTrue(start.waitForExistence(timeout: 8), app.debugDescription)
    let controls = [start, app.buttons["task.detail.defer"], app.buttons["task.detail.moveToSomeday"]]
    for button in controls {
      XCTAssertTrue(button.isHittable)
      XCTAssertFalse(button.label.isEmpty)
      XCTAssertTrue(app.frame.contains(button.frame))
      button.assertTapHeight()
    }
    for (upper, lower) in zip(controls, controls.dropFirst()) {
      XCTAssertLessThanOrEqual(upper.frame.maxY, lower.frame.minY)
    }
    let shot = XCTAttachment(screenshot: app.screenshot())
    shot.name = "Large German actions"
    shot.lifetime = .keepAlways
    add(shot)
    controls[1].tap()
    XCTAssertTrue(app.buttons["Morgen"].waitForExistence(timeout: 5), app.debugDescription)
  }

  @MainActor
  private func checkReminderChoices(_ app: XCUIApplication) {
    let addDetail = app.buttons["task.detail.add"]
    let bar = app.tabBars.firstMatch
    XCTAssertTrue(addDetail.waitForExistence(timeout: 5), app.debugDescription)
    if !app.frame.intersects(addDetail.frame) || (bar.exists && addDetail.frame.maxY > bar.frame.minY) {
      app.swipeUp()
    }
    // iOS 18 nests two same-frame buttons for this Menu. The outer button
    // reports isHittable == false even on screen. Verify the tap opens the
    // menu and never substitute the adjacent reminder shortcut.
    addDetail.assertTapHeight()
    if bar.exists { XCTAssertLessThanOrEqual(addDetail.frame.maxY, bar.frame.minY) }
    addDetail.tap()
    let reminder = app.buttons.matching(
      NSPredicate(format: "label == %@ AND identifier != %@", "Reminder", "task.detail.quick.reminder")
    ).firstMatch
    XCTAssertTrue(reminder.waitForExistence(timeout: 5), app.debugDescription)
    reminder.tap()
    let preset = app.buttons["task.detail.reminders.preset.inOneHour"]
    let other = app.buttons["task.detail.reminders.other"]
    let confirm = app.buttons["task.detail.reminders.confirm"]
    XCTAssertTrue(preset.waitForExistence(timeout: 8))
    XCTAssertTrue(preset.isHittable)
    XCTAssertTrue(other.isHittable)
    if bar.exists { XCTAssertLessThanOrEqual(other.frame.maxY, bar.frame.minY) }
    XCTAssertFalse(confirm.exists)
    let snapshot = XCTAttachment(screenshot: app.screenshot())
    snapshot.name = "Reminder choices"
    snapshot.lifetime = .keepAlways
    add(snapshot)
    other.tap()
    XCTAssertTrue(confirm.waitForExistence(timeout: 8))
    XCTAssertTrue(confirm.isHittable)
    let custom = XCTAttachment(screenshot: app.screenshot())
    custom.name = "Custom reminder"
    custom.lifetime = .keepAlways
    add(custom)
    app.buttons["task.detail.reminders.back"].tap()
    XCTAssertTrue(confirm.waitForNonExistence(timeout: 5))
    XCTAssertTrue(preset.isHittable)
    XCTAssertFalse(app.buttons["task.detail.reminders.add"].exists)
    app.buttons["task.detail.reminders.cancel"].tap()
    XCTAssertTrue(preset.waitForNonExistence(timeout: 5))
  }

  @MainActor
  func testReminderSavesOnceFromThePickerThenOffersQuickChoicesAgain() throws {
    #if !targetEnvironment(simulator)
      throw XCTSkip("Only change notification permission on a simulator")
    #endif
    continueAfterFailure = false
    let app = openSample("lorvex://firsttask")
    let reminder = app.buttons["task.detail.quick.reminder"]
    XCTAssertTrue(reminder.waitForExistence(timeout: 35))
    if !reminder.isHittable { app.swipeUp() }
    reminder.tap()
    let other = app.buttons["task.detail.reminders.other"]
    XCTAssertTrue(other.waitForExistence(timeout: 8))
    other.tap()
    let confirm = app.buttons["task.detail.reminders.confirm"]
    XCTAssertTrue(confirm.waitForExistence(timeout: 8))
    confirm.tap()
    let system = XCUIApplication(bundleIdentifier: "com.apple.springboard")
    let alert = system.alerts.firstMatch
    let prompted = alert.waitForExistence(timeout: 4)
    if prompted {
      let deny = alert.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Don' AND label ENDSWITH 'Allow'"))
        .firstMatch
      XCTAssertTrue(deny.exists, alert.debugDescription)
      deny.tap()
    }
    let again = app.buttons["task.detail.reminders.add"]
    XCTAssertTrue(again.waitForExistence(timeout: 12), app.debugDescription)
    XCTAssertTrue(confirm.waitForNonExistence(timeout: 8))
    XCTAssertFalse(other.exists)
    let rows = app.descendants(matching: .any).matching(
      NSPredicate(format: "identifier BEGINSWITH 'task.detail.reminders.saved.'"))
    // A saved row can expose its label and its swipe container with
    // the same identifier. Count the reminder IDs, not the elements.
    let first = Set(rows.allElementsBoundByIndex.map(\.identifier))
    XCTAssertEqual(first.count, 1, app.debugDescription)
    if prompted {
      let notice = app.descendants(matching: .any)["task.detail.reminders.notificationsOff"].firstMatch
      XCTAssertTrue(notice.waitForExistence(timeout: 6), app.debugDescription)
      XCTAssertTrue(notice.isHittable)
    }
    again.tap()
    let preset = app.buttons["task.detail.reminders.preset.inOneHour"]
    XCTAssertTrue(preset.waitForExistence(timeout: 8))
    XCTAssertTrue(preset.isEnabled)
    preset.tap()
    XCTAssertTrue(again.waitForExistence(timeout: 12))
    XCTAssertTrue(preset.waitForNonExistence(timeout: 8))
    let both = Set(rows.allElementsBoundByIndex.map(\.identifier))
    XCTAssertEqual(both.count, 2, app.debugDescription)
    XCTAssertTrue(first.isSubset(of: both))
    let saved = XCTAttachment(screenshot: app.screenshot())
    saved.name = "Saved reminders"
    saved.lifetime = .keepAlways
    self.add(saved)
  }

  @MainActor
  func testReminderTimeWrapsBelowALongPresetAtLargeText() {
    continueAfterFailure = false
    let app = LorvexApp()
    app.launchArguments = [
      "-setupCompleted", "YES", "-lorvexSeedSampleData", "-lorvexOpenURL", "lorvex://firsttask/compose/reminder",
      "-AppleLanguages", "(de)", "-AppleLocale", "de_DE",
      "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityL",
    ]
    app.launch()
    let morning = app.buttons["task.detail.reminders.preset.tomorrowMorning"]
    let other = app.buttons["task.detail.reminders.other"]
    let bar = app.tabBars.firstMatch
    let first = app.buttons["task.detail.reminders.preset.inOneHour"]
    XCTAssertTrue(first.waitForExistence(timeout: 35) || morning.exists)
    for _ in 0..<5 {
      if other.exists && other.isHittable && (!bar.exists || other.frame.maxY <= bar.frame.minY) { break }
      app.swipeUp()
    }
    XCTAssertTrue(morning.isHittable)
    XCTAssertTrue(other.isHittable)
    XCTAssertGreaterThan(morning.frame.height, other.frame.height)
    XCTAssertLessThanOrEqual(morning.frame.maxY.rounded(), other.frame.minY.rounded())
    let shot = XCTAttachment(screenshot: app.screenshot())
    shot.name = "Large reminder choices"
    shot.lifetime = .keepAlways
    add(shot)
    other.tap()
    let addReminder = app.buttons["task.detail.reminders.confirm"]
    XCTAssertTrue(addReminder.waitForExistence(timeout: 6))
    XCTAssertTrue(addReminder.isHittable)
    let editor = XCTAttachment(screenshot: app.screenshot())
    editor.name = "Large reminder picker"
    editor.lifetime = .keepAlways
    add(editor)
    app.buttons["task.detail.reminders.back"].tap()
    XCTAssertTrue(addReminder.waitForNonExistence(timeout: 6))
  }

  @MainActor
  func testBlockedTaskShowsItsPrerequisiteBeforePlanningFields() {
    continueAfterFailure = false
    let app = openBlockedTask()
    let start = app.buttons["task.detail.start"]
    let reason = app.staticTexts["task.detail.start.heldUpReason"]
    XCTAssertTrue(reason.waitForExistence(timeout: 10))
    XCTAssertFalse(start.isEnabled)
    let prerequisite = app.buttons.matching(
      NSPredicate(
        format: "identifier BEGINSWITH 'mobile.task.complete.' AND label CONTAINS 'spring offsite'")
    ).firstMatch
    XCTAssertTrue(prerequisite.waitForExistence(timeout: 8))
    XCTAssertTrue(prerequisite.wait(for: \.isHittable, toEqual: true, timeout: 5))
    XCTAssertGreaterThanOrEqual(prerequisite.frame.minY, reason.frame.maxY)
    XCTAssertLessThanOrEqual(prerequisite.frame.maxY, app.buttons["task.detail.row.doOn"].frame.minY)
  }

  @MainActor
  func testEditAndRemoveLastPrerequisite() {
    continueAfterFailure = false
    let app = openBlockedTask()
    let edit = app.buttons["task.detail.waitsOn.edit"]
    let start = app.buttons["task.detail.start"]
    let original = app.buttons["task.detail.waitsOn.row"].firstMatch
    XCTAssertTrue(original.waitForExistence(timeout: 10))
    XCTAssertTrue(edit.waitForExistence(timeout: 4))
    XCTAssertFalse(start.isEnabled)
    edit.tap()
    let remove = app.buttons.matching(
      NSPredicate(format: "label BEGINSWITH 'Remove dependency' AND label CONTAINS 'spring offsite'")
    ).firstMatch
    XCTAssertTrue(remove.waitForExistence(timeout: 6))
    let shot = XCTAttachment(screenshot: app.screenshot())
    shot.name = "Edit prerequisites"
    shot.lifetime = .keepAlways
    add(shot)
    remove.tap()
    XCTAssertTrue(remove.waitForNonExistence(timeout: 5))
    app.buttons["task.field.done"].tap()
    XCTAssertTrue(edit.waitForNonExistence(timeout: 8))
    XCTAssertFalse(original.exists)
    XCTAssertTrue(start.wait(for: \.isEnabled, toEqual: true, timeout: 5))
    XCTAssertTrue(app.buttons["task.detail.add"].exists)
  }

  @MainActor
  func testReopenPrerequisiteFromTheDependentTask() {
    continueAfterFailure = false
    let app = openBlockedTask()
    let start = app.buttons["task.detail.start"]
    let circle = app.buttons.matching(
      NSPredicate(format: "identifier BEGINSWITH 'mobile.task.complete.' AND label CONTAINS 'spring offsite'")
    ).firstMatch
    XCTAssertTrue(circle.waitForExistence(timeout: 12))
    XCTAssertFalse(start.isEnabled)
    let id = circle.identifier
    circle.tap()
    XCTAssertTrue(start.wait(for: \.isEnabled, toEqual: true, timeout: 8))
    let check = app.buttons[id].firstMatch
    XCTAssertTrue(check.waitForExistence(timeout: 5))
    XCTAssertTrue(check.isEnabled)
    XCTAssertTrue(check.label.contains("Reopen"), check.label)
    check.tap()
    XCTAssertTrue(app.staticTexts["task.detail.start.heldUpReason"].waitForExistence(timeout: 8))
    XCTAssertFalse(start.isEnabled)
  }

  @MainActor
  func testDiscardAnotherPrerequisiteKeepsOriginalLink() {
    continueAfterFailure = false
    let app = openBlockedTask()
    let edit = app.buttons["task.detail.waitsOn.edit"]
    XCTAssertTrue(edit.waitForExistence(timeout: 10))
    edit.tap()
    let addLink = app.buttons["Add Dependency"]
    XCTAssertTrue(addLink.waitForExistence(timeout: 6))
    addLink.tap()
    let candidate = app.buttons.matching(
      NSPredicate(format: "identifier == 'task.detail.waitsOn.candidate' AND label CONTAINS 'investor'")
    ).firstMatch
    XCTAssertTrue(candidate.waitForExistence(timeout: 8))
    XCTAssertTrue((candidate.value as? String)?.contains("Inbox") == true, candidate.debugDescription)
    let shot = XCTAttachment(screenshot: app.screenshot())
    shot.name = "Choose a prerequisite"
    shot.lifetime = .keepAlways
    add(shot)
    candidate.tap()
    let added = app.buttons.matching(
      NSPredicate(format: "label BEGINSWITH 'Remove dependency' AND label CONTAINS 'investor'")
    ).firstMatch
    XCTAssertTrue(added.waitForExistence(timeout: 6))
    XCTAssertTrue(added.label.contains("Inbox"), added.label)
    app.buttons["Cancel"].firstMatch.tap()
    XCTAssertTrue(added.waitForNonExistence(timeout: 6))
    let rows = app.buttons.matching(identifier: "task.detail.waitsOn.row")
    XCTAssertTrue(rows.firstMatch.waitForExistence(timeout: 6))
    XCTAssertEqual(rows.count, 1)
    XCTAssertTrue(rows.firstMatch.label.contains("spring offsite"), rows.firstMatch.label)
  }

  @MainActor
  private func openBlockedTask(file: StaticString = #filePath, line: UInt = #line) -> XCUIApplication {
    let app = openSample("lorvex://findtask/Book%20the%20offsite%20venue")
    XCTAssertTrue(
      app.showsTask("Book the offsite venue", timeout: LorvexApp.seededDestinationTimeout),
      file: file, line: line)
    return app
  }

  @MainActor
  private func openSample(_ url: String, textSize: String? = nil) -> XCUIApplication {
    let app = LorvexApp()
    app.launchArguments = [
      "-setupCompleted", "YES", "-lorvexSeedSampleData", "-lorvexOpenURL", url,
      "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
    ]
    if let textSize { app.launchArguments += ["-UIPreferredContentSizeCategoryName", textSize] }
    app.launch()
    return app
  }
}
