import XCTest

final class CalendarWeekTests: XCTestCase {
  @MainActor func testSearchExplainsANoteMatchAndClearsItOnNewQuery() {
    continueAfterFailure = false
    let app = LorvexApp()
    app.launchArguments = [
      "-setupCompleted", "YES", "-lorvexSeedSampleData", "-lorvexOpenURL", "lorvex://sheet/event/days",
      "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
    ]
    app.launch()
    let notes = app.descendants(matching: .any).matching(identifier: "mobileCreateCalendarEvent.notes").firstMatch
    XCTAssertTrue(notes.waitForExistence(timeout: 35))
    notes.tap()
    notes.typeText("Meet at the orchard entrance")
    let create = app.buttons["mobileCreateCalendarEvent.confirm"]
    create.tap()
    XCTAssertTrue(create.waitForNonExistence(timeout: 8))

    let search = app.navigationBars.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'search'")).firstMatch
    XCTAssertTrue(search.waitForExistence(timeout: 8), app.debugDescription)
    search.tap()
    let field = app.searchFields.firstMatch
    XCTAssertTrue(field.waitForExistence(timeout: 8))
    field.typeText("orchard")
    let event = app.buttons.matching(
      NSPredicate(
        format: "label CONTAINS 'Design conference' AND label CONTAINS 'orchard entrance'")
    ).firstMatch
    XCTAssertTrue(event.waitForExistence(timeout: 8), app.debugDescription)
    XCTAssertTrue(event.isHittable)
    let shot = XCTAttachment(screenshot: app.screenshot())
    shot.name = "Note match in calendar"
    shot.lifetime = .keepAlways
    add(shot)
    field.typeText("zzz")
    XCTAssertTrue(event.waitForNonExistence(timeout: 5))
  }

  @MainActor func testDenseWeekOpensUntimedTasksWithoutChangingTheWeek() throws {
    continueAfterFailure = false
    let app = LorvexApp()
    app.launchArguments = [
      "-setupCompleted", "YES", "-lorvexSeedSampleData",
      "-calendar.week.prefersAgenda", "NO", "-lorvexOpenURL", "lorvex://tab/calendar/week",
      "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
    ]
    app.launch()
    let header = app.buttons["mobileCalendar.header"]
    XCTAssertTrue(header.waitForExistence(timeout: 30))
    let original = header.label
    let key = DateFormatter()
    key.locale = Locale(identifier: "en_US_POSIX")
    key.dateFormat = "yyyy-MM-dd"
    let group = app.buttons["mobileCalendar.week.tasks." + key.string(from: Date())]
    // Earlier UI tests can have seeded a sparse store. Create real untimed
    // tasks rather than assuming that a second launch reseeds that store.
    if !group.exists {
      for title in ["Pick up the prints", "Return the library books"] {
        let capture = app.buttons["Capture"].firstMatch
        XCTAssertTrue(capture.waitForExistence(timeout: 8))
        capture.tap()
        let field = app.descendants(matching: .any).matching(identifier: "mobileCapture.title").firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 8))
        let sentence = "\(title) today"
        field.tap()
        field.typeText(sentence)
        let typed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", sentence), object: field)
        XCTAssertEqual(XCTWaiter.wait(for: [typed], timeout: 5), .completed)
        app.buttons["mobileCapture.confirm"].tap()
        XCTAssertTrue(field.waitForNonExistence(timeout: 8))
      }
    }
    let loaded = group.waitForExistence(timeout: 15)
    keepWeek(app, "Busy week")
    XCTAssertTrue(loaded)
    XCTAssertTrue(group.isHittable)
    // Subtracting fractional screen coordinates can return 43.99999999999997.
    XCTAssertGreaterThanOrEqual(group.frame.height, 44 - 0.001)
    group.tap()
    let done = app.buttons["mobileCalendar.week.tasks.done"]
    XCTAssertTrue(done.waitForExistence(timeout: 8))
    let rows = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "mobileCalendar.week.open."))
    let first = rows.firstMatch
    XCTAssertTrue(first.waitForExistence(timeout: 8))
    XCTAssertGreaterThan(rows.count, 1)
    XCTAssertFalse(rows.matching(NSPredicate(format: "label CONTAINS %@", "Refactor the sync layer")).firstMatch.exists)
    keepWeek(app, "Tasks for one day")
    let id = String(first.identifier.dropFirst("mobileCalendar.week.open.".count))
    let toggle = app.buttons["mobileCalendar.week.toggle." + id]
    XCTAssertTrue(toggle.isHittable)
    let label = toggle.label
    toggle.tap()
    let changed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label != %@", label), object: toggle)
    XCTAssertEqual(XCTWaiter.wait(for: [changed], timeout: 10), .completed)
    XCTAssertTrue(toggle.wait(for: \.isEnabled, toEqual: true, timeout: 8))
    toggle.tap()
    XCTAssertTrue(toggle.wait(for: \.label, toEqual: label, timeout: 10))
    done.tap()
    XCTAssertTrue(done.waitForNonExistence(timeout: 8))
    XCTAssertEqual(header.label, original)
    XCTAssertTrue(group.isHittable)
    group.tap()
    XCTAssertTrue(first.waitForExistence(timeout: 8))
    first.tap()
    XCTAssertTrue(done.waitForNonExistence(timeout: 8))
    XCTAssertTrue(app.buttons["task.detail.more"].waitForExistence(timeout: 10))
  }

  @MainActor private func keepWeek(_ app: XCUIApplication, _ title: String) {
    let shot = XCTAttachment(screenshot: app.screenshot())
    shot.name = title
    shot.lifetime = .keepAlways
    add(shot)
  }

  @MainActor private func openWeekGap() -> XCUIApplication {
    continueAfterFailure = false
    let app = LorvexApp()
    app.launchArguments = [
      "-setupCompleted", "YES", "-lorvexSeedSampleData", "-lorvexPreviewNow", "10:00",
      "-lorvexOpenURL", "lorvex://tab/calendar/week", "-calendar.week.prefersAgenda", "NO",
      "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
    ]
    app.launch()
    // Use the seeded 09:00–09:30 block as a ruler. Three block heights below
    // its center is 10:45, halfway between the tasks ending at 10:30 and
    // starting at 11:00. This works at any scroll offset and row height.
    let standup = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Team standup")).firstMatch
    // The link opens after the first load, which takes several seconds on a slow machine.
    XCTAssertTrue(standup.waitForExistence(timeout: 25))
    XCTAssertTrue(standup.isHittable)
    keepWeek(app, "TimedWeek")
    standup.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 3.5)).tap()
    return app
  }

  @MainActor func testDayMakesRoomForLargerTypeAndOpensTheRightPlace() {
    continueAfterFailure = false
    let app = LorvexApp()
    var ordinaryHeight: CGFloat = 0
    for large in [false, true] {
      app.launchArguments = [
        "-setupCompleted", "YES", "-lorvexSeedSampleData", "-lorvexPreviewNow", "15:05",
        "-lorvexOpenURL", "lorvex://tab/calendar", "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
        "-UIPreferredContentSizeCategoryName", large ? "UICTContentSizeCategoryXXXL" : "UICTContentSizeCategoryL",
      ]
      app.launch()
      let review = app.buttons.matching(
        NSPredicate(format: "label BEGINSWITH 'Design review' AND label CONTAINS 'Studio'")
      ).firstMatch
      XCTAssertTrue(review.waitForExistence(timeout: 30))
      XCTAssertTrue(review.isHittable)
      keepWeek(app, large ? "Day with larger text" : "Day at reading size")
      if !large {
        ordinaryHeight = review.frame.height
        app.terminate()
        continue
      }
      XCTAssertGreaterThan(review.frame.height, ordinaryHeight)
      review.tap()
      let place = app.textFields["mobileEditCalendarEvent.location"]
      XCTAssertTrue(place.waitForExistence(timeout: 8))
      XCTAssertEqual(place.value as? String, "Studio")
    }
  }

  @MainActor func testOpenMeetingAlreadyUnderwayAtTopOfWeek() {
    continueAfterFailure = false
    let app = LorvexApp()
    // Use the earlier appointment so even a tall phone has enough hours
    // left to scroll to 13:00. Keep yesterday in the visible week on Sunday.
    let locale = Calendar.current.component(.weekday, from: Date()) == 1 ? "en_GB" : "en_US"
    app.launchArguments = [
      "-setupCompleted", "YES", "-lorvexSeedSampleData", "-lorvexPreviewNow", "14:20",
      "-lorvexOpenURL", "lorvex://tab/calendar/week", "-calendar.week.prefersAgenda", "NO",
      "-AppleLanguages", "(en)", "-AppleLocale", locale,
    ]
    app.launch()
    let meeting = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Lunch with Sam")).firstMatch
    XCTAssertTrue(meeting.waitForExistence(timeout: 35))
    XCTAssertTrue(meeting.isHittable)
    keepWeek(app, "Meeting across the top edge")
    let block = meeting.frame
    let edges = app.scrollViews.allElementsBoundByIndex.map { $0.frame.minY }
    XCTAssertTrue(edges.contains { block.minY < $0 && $0 < block.maxY }, "\(edges) vs \(block)")
    meeting.tap()
    let start = app.buttons["mobileEditCalendarEvent.start"]
    XCTAssertTrue(start.waitForExistence(timeout: 8))
    XCTAssertEqual(app.textFields["mobileEditCalendarEvent.title"].value as? String, "Lunch with Sam")
    let time = start.value as? String ?? ""
    XCTAssertTrue(time.contains("12:30"), time)
  }

  @MainActor func testWeekTapInGapStartsAtQuarterHour() {
    let app = openWeekGap()
    let start = app.buttons["mobileCreateCalendarEvent.start"]
    XCTAssertTrue(start.waitForExistence(timeout: 5))
    keepWeek(app, "TappedGap")
    XCTAssertTrue((start.value as? String)?.contains("10:45") == true, String(describing: start.value))
    let end = app.buttons["mobileCreateCalendarEvent.end"]
    XCTAssertTrue((end.value as? String)?.contains("11:00") == true, String(describing: end.value))
  }

  @MainActor func testPlanTaskInGap() {
    let app = openWeekGap()
    let task = app.segmentedControls["calendar.create.kind"].buttons["Task"]
    XCTAssertTrue(task.waitForExistence(timeout: 6))
    task.tap()
    let choice = app.buttons.matching(
      NSPredicate(
        format: "identifier BEGINSWITH 'calendar.plan.task.' AND label CONTAINS 'weekly timesheet'")
    ).firstMatch
    XCTAssertTrue(choice.waitForExistence(timeout: 6))
    keepWeek(app, "ChooseTask")
    choice.tap()
    let change = app.buttons["calendar.plan.change"]
    XCTAssertTrue(change.waitForExistence(timeout: 4))
    change.tap()
    XCTAssertTrue(choice.waitForExistence(timeout: 4))
    choice.tap()
    let plan = app.buttons["calendar.plan.confirm"]
    XCTAssertTrue(plan.waitForExistence(timeout: 4))
    XCTAssertTrue(plan.isEnabled)
    keepWeek(app, "PlanTask")
    plan.tap()
    let undo = app.buttons["mobile.undo.button"]
    XCTAssertTrue(undo.waitForExistence(timeout: 5))
    let block = app.buttons.matching(
      NSPredicate(
        format: "identifier == 'mobileCalendar.taskBlock' AND label CONTAINS 'weekly timesheet'")
    ).firstMatch
    XCTAssertTrue(block.waitForExistence(timeout: 3))
    XCTAssertTrue(block.label.contains("10:45") && block.label.contains("11:00"), block.label)
    keepWeek(app, "PlannedWeek")
    undo.tap()
    XCTAssertTrue(block.waitForNonExistence(timeout: 6))
  }

  @MainActor func testDurationMenuRetimesAnEventWithoutMovingItsStart() {
    continueAfterFailure = false
    let app = LorvexApp()
    app.launchArguments = [
      "-setupCompleted", "YES", "-lorvexSeedSampleData",
      "-lorvexOpenURL", "lorvex://sheet/eventdetail/with-end-edit",
      "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
    ]
    app.launch()
    let prefix = "mobileEditCalendarEvent."
    let start = app.buttons[prefix + "start"]
    let end = app.buttons[prefix + "end"]
    let duration = app.buttons[prefix + "duration"]
    XCTAssertTrue(duration.waitForExistence(timeout: 10))
    XCTAssertEqual(start.frame.maxX, end.frame.maxX, accuracy: 1)
    let originalStart = start.value as? String
    XCTAssertTrue(originalStart?.contains("10:00") == true)
    duration.tap()
    let halfHour = app.buttons[prefix + "minutes.30"]
    XCTAssertTrue(halfHour.waitForExistence(timeout: 5))
    keepWeek(app, "Event lengths")
    halfHour.tap()
    let adjusted = XCTNSPredicateExpectation(
      predicate: NSPredicate(format: "value CONTAINS %@", "10:30"), object: end)
    XCTAssertEqual(XCTWaiter.wait(for: [adjusted], timeout: 5), .completed)
    XCTAssertEqual(start.value as? String, originalStart)
    keepWeek(app, "Retimed event")
    duration.tap()
    app.buttons[prefix + "removeEndTime"].tap()
    let add = app.buttons[prefix + "addEndTime"]
    XCTAssertTrue(add.waitForExistence(timeout: 5))
    XCTAssertFalse(end.exists)
    XCTAssertFalse(duration.exists)
    add.tap()
    XCTAssertTrue(end.waitForExistence(timeout: 5))
    XCTAssertTrue((end.value as? String)?.contains("10:30") == true)
  }

  @MainActor func testWeekNavigationControlsStayInPlace() {
    continueAfterFailure = false
    let app = launchWeek()
    let next = app.buttons["mobileCalendar.week.next"]
    let title = app.buttons["mobileCalendar.header"]
    XCTAssertTrue(next.waitForExistence(timeout: 10))
    let frame = next.frame
    let current = title.label
    next.tap()
    XCTAssertNotEqual(title.label, current)
    XCTAssertEqual(next.frame.midX, frame.midX, accuracy: 1)
    XCTAssertEqual(next.frame.midY, frame.midY, accuracy: 1)

    let today = app.buttons["mobileCalendar.today"]
    XCTAssertTrue(today.isHittable)
    today.tap()
    XCTAssertEqual(title.label, current)
  }

  @MainActor func testLargeTextWeekPagingKeepsControlsAboveTheDate() {
    continueAfterFailure = false
    let app = launchWeek(dayKey: "2026-12-23", largeText: true)
    let next = app.buttons["mobileCalendar.week.next"]
    let title = app.buttons["mobileCalendar.header"]
    XCTAssertTrue(next.waitForExistence(timeout: 15))
    let position = next.frame
    let previous = title.label
    XCTAssertLessThanOrEqual(position.maxY, title.frame.minY + 1)
    next.tap()
    XCTAssertNotEqual(title.label, previous)
    XCTAssertEqual(next.frame.midY, position.midY, accuracy: 1)
    XCTAssertEqual(next.frame.midX, position.midX, accuracy: 1)
  }

  @MainActor func testDatedCalendarLinkMovesTheOpenWeek() throws {
    continueAfterFailure = false
    let app = launchWeek()
    let next = app.buttons["mobileCalendar.week.next"]
    let title = app.buttons["mobileCalendar.header"]
    XCTAssertTrue(next.waitForExistence(timeout: 30))
    let current = title.label
    next.tap()
    next.tap()
    XCTAssertNotEqual(title.label, current)

    let dateKey = DateFormatter()
    dateKey.locale = Locale(identifier: "en_US_POSIX")
    dateKey.dateFormat = "yyyy-MM-dd"
    let day = dateKey.string(from: Date())
    XCUIDevice.shared.system.open(try XCTUnwrap(URL(string: "lorvex://open/calendar?day=\(day)")))
    let returned = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", current), object: title)
    XCTAssertEqual(XCTWaiter.wait(for: [returned], timeout: 8), .completed)
  }

  @MainActor func testInvalidAllDayEndShowsAWarningUntilCorrected() {
    continueAfterFailure = false
    let app = LorvexApp()
    app.launchArguments = [
      "-setupCompleted", "YES", "-lorvexSeedSampleData", "-lorvexOpenURL", "lorvex://sheet/event/days",
      "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
    ]
    app.launch()
    let start = app.buttons["mobileCreateCalendarEvent.start"]
    XCTAssertTrue(start.waitForExistence(timeout: 12))
    // A closed field can still be tappable even when its editor has
    // stretched the row and pushed the date out of view.
    let end = app.buttons["mobileCreateCalendarEvent.end"]
    XCTAssertTrue(end.waitForExistence(timeout: 6))
    XCTAssertLessThan(start.frame.height, 100)
    XCTAssertLessThan(end.frame.height, 100)
    XCTAssertLessThan(end.frame.midY - start.frame.midY, 100)
    start.tap()
    let tomorrow = app.buttons["Tomorrow"].firstMatch
    XCTAssertTrue(tomorrow.waitForExistence(timeout: 6))
    tomorrow.tap()

    end.tap()
    let today = app.buttons["Today"].firstMatch
    XCTAssertTrue(today.waitForExistence(timeout: 6))
    today.tap()

    let warning = app.descendants(matching: .any).matching(identifier: "mobileCreateCalendarEvent.timesInvalid")
      .firstMatch
    XCTAssertTrue(warning.waitForExistence(timeout: 6))
    let create = app.buttons["mobileCreateCalendarEvent.confirm"]
    XCTAssertFalse(create.isEnabled)
    end.tap()
    XCTAssertTrue(tomorrow.waitForExistence(timeout: 6))
    tomorrow.tap()
    XCTAssertTrue(warning.waitForNonExistence(timeout: 6))
    XCTAssertTrue(create.isEnabled)
  }

  @MainActor func testFutureWeekAgendaCreatesOnTheFocusedDay() throws {
    continueAfterFailure = false
    var calendar = Calendar(identifier: .gregorian)
    calendar.locale = Locale(identifier: "en_US")
    calendar.timeZone = .gmt
    let week = try XCTUnwrap(calendar.dateInterval(of: .weekOfYear, for: Date()))
    let focusedDay = try XCTUnwrap(calendar.date(byAdding: .day, value: 17, to: week.start))
    let calendarKey = DateFormatter()
    calendarKey.locale = Locale(identifier: "en_US_POSIX")
    calendarKey.timeZone = .gmt
    calendarKey.dateFormat = "yyyy-MM-dd"

    let app = launchWeek(dayKey: calendarKey.string(from: focusedDay))
    let layout = app.buttons["mobileCalendar.week.layout"]
    XCTAssertTrue(layout.waitForExistence(timeout: 10))
    if layout.label == "Agenda" { layout.tap() }

    app.buttons["mobileCalendar.toolbarCreate"].tap()
    let start = app.buttons["mobileCreateCalendarEvent.start"]
    XCTAssertTrue(start.waitForExistence(timeout: 10))
    let dateLabel = DateFormatter()
    dateLabel.locale = Locale(identifier: "en_US")
    dateLabel.timeZone = .gmt
    dateLabel.dateStyle = .medium
    XCTAssertTrue((start.value as? String)?.contains(dateLabel.string(from: focusedDay)) == true)

    let end = app.buttons["mobileCreateCalendarEvent.end"]
    XCTAssertTrue(end.exists)
    XCTAssertLessThan(end.frame.midY - start.frame.midY, 80)

    let allDay = app.switches["mobileCreateCalendarEvent.allDay"]
    XCTAssertTrue(allDay.isHittable)
    allDay.tap()
    XCTAssertTrue(end.isHittable)
    XCTAssertLessThan(end.frame.midY - start.frame.midY, 80)
  }

  @MainActor func testMonthAndDayButtonsKeepTheSelectedDateAcrossNewYear() {
    continueAfterFailure = false
    // Use a year away from today. Entering the current month would select today.
    let year = Calendar(identifier: .gregorian).component(.year, from: Date()) + 1
    let app = launchMonth(dayKey: "\(year)-12-31")
    let title = app.buttons["mobileCalendar.header"]
    let home = app.buttons["mobileCalendar.today"]
    let next = app.buttons["mobileCalendar.month.next"]
    let fold = app.buttons["mobileCalendar.month.disclosure"]
    XCTAssertTrue(next.waitForExistence(timeout: 15))
    let anchor = next.frame
    XCTAssertEqual(next.label, "Next month")
    XCTAssertEqual(home.label, "Today")
    for button in [title, app.buttons["mobileCalendar.month.previous"], home, next, fold] {
      XCTAssertTrue(button.isHittable)
      XCTAssertGreaterThanOrEqual(button.frame.height, 44)
      XCTAssertTrue(app.frame.contains(button.frame))
    }
    keepWeek(app, "December")
    next.tap()
    let january = "\(year + 1)-01-01"
    let first = app.buttons["mobileCalendar.month.day." + january]
    XCTAssertTrue(first.wait(for: \.isSelected, toEqual: true, timeout: 8))
    XCTAssertTrue(title.label.contains(String(year + 1)))
    XCTAssertEqual(next.frame.midX, anchor.midX, accuracy: 1)
    XCTAssertEqual(next.frame.midY, anchor.midY, accuracy: 1)
    keepWeek(app, "January")
    fold.tap()
    let forward = app.buttons["mobileCalendar.week.next"]
    XCTAssertTrue(forward.waitForExistence(timeout: 6))
    XCTAssertEqual(forward.label, "Next week")
    XCTAssertEqual(forward.frame.midX, anchor.midX, accuracy: 1)
    forward.tap()
    let eighth = app.buttons["mobileCalendar.month.day.\(year + 1)-01-08"]
    XCTAssertTrue(eighth.wait(for: \.isSelected, toEqual: true, timeout: 8))
    keepWeek(app, "January one week later")
    app.buttons["mobileCalendar.week.previous"].tap()
    XCTAssertTrue(first.wait(for: \.isSelected, toEqual: true, timeout: 8))
    let day = app.segmentedControls["mobileCalendar.presentationToggle"].buttons.element(boundBy: 0)
    day.tap()
    let back = app.buttons["mobileCalendar.day.previous"]
    XCTAssertTrue(back.waitForExistence(timeout: 8))
    XCTAssertEqual(back.label, "Previous day")
    back.tap()
    let end = app.buttons["mobileCalendar.strip.\(year)-12-31"]
    XCTAssertTrue(end.wait(for: \.isSelected, toEqual: true, timeout: 8))
    keepWeek(app, "Last day")
    app.buttons["mobileCalendar.day.next"].tap()
    XCTAssertTrue(app.buttons["mobileCalendar.strip." + january].wait(for: \.isSelected, toEqual: true, timeout: 8))
    home.tap()
    XCTAssertTrue(home.wait(for: \.isEnabled, toEqual: false, timeout: 8))
    XCTAssertTrue(app.buttons["mobileCalendar.day.next"].isEnabled)
    keepWeek(app, "Today")
  }

  @MainActor func testDistantMonthKeepsItsDayThroughDayAndWeek() {
    continueAfterFailure = false
    let calendar = Calendar(identifier: .gregorian)
    let year = calendar.component(.year, from: Date()) + 5
    let key = "\(year)-10-12"
    let app = launchMonth(dayKey: key)
    let target = app.buttons["mobileCalendar.month.day." + key]
    XCTAssertTrue(target.waitForExistence(timeout: 15))
    XCTAssertTrue(target.isSelected)
    let modes = app.segmentedControls["mobileCalendar.presentationToggle"].buttons
    let header = app.buttons["mobileCalendar.header"]
    keepWeek(app, "Month")
    for (index, name) in ["Day", "Week", "Month again"].enumerated() {
      let mode = modes.element(boundBy: index)
      mode.tap()
      XCTAssertTrue(mode.wait(for: \.isSelected, toEqual: true, timeout: 6))
      keepWeek(app, name)
      XCTAssertTrue(header.label.contains(String(year)), header.label)
    }
    XCTAssertTrue(target.waitForExistence(timeout: 8))
    XCTAssertTrue(target.isSelected)
  }

  @MainActor func testDistantDayLinkAndReturnToTodayKeepTheStripInSync() throws {
    continueAfterFailure = false
    let app = launchMonth()
    let modes = app.segmentedControls["mobileCalendar.presentationToggle"].buttons
    let day = modes.element(boundBy: 0)
    XCTAssertTrue(day.waitForExistence(timeout: 15))
    day.tap()
    let header = app.buttons["mobileCalendar.header"]
    XCTAssertTrue(day.wait(for: \.isSelected, toEqual: true, timeout: 6))
    let original = header.label
    let today = app.buttons.matching(
      NSPredicate(format: "identifier BEGINSWITH %@ AND selected == 1", "mobileCalendar.strip.")
    ).firstMatch
    XCTAssertTrue(today.waitForExistence(timeout: 8))
    let todayID = today.identifier
    let year = Calendar(identifier: .gregorian).component(.year, from: Date()) - 6
    let key = "\(year)-02-11"
    XCUIDevice.shared.system.open(try XCTUnwrap(URL(string: "lorvex://open/calendar?day=\(key)")))
    let past = app.buttons["mobileCalendar.strip." + key]
    XCTAssertTrue(past.waitForExistence(timeout: 8))
    XCTAssertTrue(past.isSelected)
    XCTAssertTrue(header.label.contains(String(year)))
    app.buttons["mobileCalendar.today"].tap()
    let back = app.buttons[todayID]
    XCTAssertTrue(back.waitForExistence(timeout: 8))
    XCTAssertTrue(back.isSelected)
    XCTAssertEqual(header.label, original)
    keepWeek(app, "Back to today")
  }

  @MainActor func testCalendarDateChoicePreviewsThenCreatesOnThatWeekday() {
    continueAfterFailure = false
    let year = Calendar(identifier: .gregorian).component(.year, from: Date()) + 5
    let app = launchWeek(dayKey: "\(year)-10-12")
    let header = app.buttons["mobileCalendar.header"]
    XCTAssertTrue(header.waitForExistence(timeout: 15))
    let original = header.label
    XCTAssertTrue(original.contains(String(year)), original)
    let preview = app.staticTexts["mobileCalendar.date.preview"]
    let cancel = app.buttons["mobileCalendar.date.cancel"]
    let done = app.buttons["mobileCalendar.date.done"]
    for confirm in [false, true] {
      header.tap()
      XCTAssertTrue(preview.waitForExistence(timeout: 8))
      XCTAssertTrue(preview.label.contains("October 12"), preview.label)
      let otherDay = app.buttons.matching(
        NSPredicate(format: "label CONTAINS %@ OR value CONTAINS %@", "October 22", "October 22")
      ).firstMatch
      XCTAssertTrue(otherDay.waitForExistence(timeout: 5))
      otherDay.tap()
      XCTAssertTrue(preview.label.contains("October 22"), preview.label)
      keepWeek(app, "Preview")
      (confirm ? done : cancel).tap()
      XCTAssertTrue(preview.waitForNonExistence(timeout: 8))
      if !confirm { XCTAssertEqual(header.label, original) }
    }
    XCTAssertNotEqual(header.label, original)
    keepWeek(app, "Chosen week")
    app.buttons["mobileCalendar.toolbarCreate"].tap()
    let start = app.buttons["mobileCreateCalendarEvent.start"]
    XCTAssertTrue(start.waitForExistence(timeout: 10))
    XCTAssertTrue((start.value as? String)?.contains("Oct 22, \(year)") == true, String(describing: start.value))
  }

  @MainActor func testMonthAgendaTimesOpenTheMatchingEntries() {
    continueAfterFailure = false
    let app = launchMonth()
    func row(_ id: String, _ title: String) -> XCUIElement {
      app.buttons.matching(
        NSPredicate(format: "identifier BEGINSWITH %@ AND label CONTAINS %@", id, title)
      ).firstMatch
    }
    let event = row("mobileCalendar.agendaRow.", "Team standup")
    let task = row("mobileCalendar.agendaTaskRow.", "Review the Q3 planning doc")
    XCTAssertTrue(event.waitForExistence(timeout: 15))
    XCTAssertTrue(task.waitForExistence(timeout: 8))
    for (entry, start, end) in [(event, "9:00", "9:30"), (task, "9:45", "10:30")] {
      for time in [start, end] {
        XCTAssertEqual(entry.label.components(separatedBy: time).count, 2, entry.label)
      }
    }
    keepWeek(app, "Agenda times")
    let time = CGVector(dx: 0.92, dy: 0.5)
    event.coordinate(withNormalizedOffset: time).tap()
    let cancel = app.buttons["mobileEditCalendarEvent.cancel"]
    XCTAssertTrue(cancel.waitForExistence(timeout: 8))
    cancel.tap()
    XCTAssertTrue(cancel.waitForNonExistence(timeout: 6))
    task.coordinate(withNormalizedOffset: time).tap()
    XCTAssertTrue(app.buttons["task.detail.more"].waitForExistence(timeout: 8))
  }

  @MainActor func testMonthAgendaFoldsAndKeepsItsDay() {
    continueAfterFailure = false
    let app = launchMonth()
    let header = app.buttons["mobileCalendar.month.disclosure"]
    XCTAssertTrue(header.waitForExistence(timeout: 15))
    let first = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Team standup")).firstMatch
    XCTAssertTrue(first.waitForExistence(timeout: 8))
    let original = first.frame
    header.tap()
    // The tap can return while the month is still folding.
    let folds = NSPredicate { _, _ in first.frame.minY < original.minY - 100 }
    XCTAssertEqual(
      XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: folds, object: nil)], timeout: 6), .completed)
    let last = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Design review")).firstMatch
    XCTAssertTrue(last.isHittable)
    XCTAssertLessThan(last.frame.maxY, app.tabBars.firstMatch.frame.minY)
    last.tap()
    let cancel = app.buttons["mobileEditCalendarEvent.cancel"]
    XCTAssertTrue(cancel.waitForExistence(timeout: 8))
    cancel.tap()
    XCTAssertTrue(cancel.waitForNonExistence(timeout: 6))
    XCTAssertTrue(last.isHittable)
    let folded = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
    folded.name = "Folded month"
    folded.lifetime = .keepAlways
    add(folded)
    header.tap()
    // Animation may still be running when the tap returns.
    XCTAssertTrue(first.wait(for: \.frame, toEqual: original, timeout: 6))
  }

  @MainActor func testFoldedMonthPagesThroughNewYear() {
    continueAfterFailure = false
    let app = launchMonth(dayKey: "2026-12-31")
    let header = app.buttons["mobileCalendar.month.disclosure"]
    XCTAssertTrue(header.waitForExistence(timeout: 15))
    header.tap()
    let january = app.buttons["mobileCalendar.month.day.2027-01-01"]
    XCTAssertTrue(january.waitForExistence(timeout: 6))
    january.tap()
    XCTAssertTrue(january.isSelected)
    XCTAssertTrue(app.buttons["mobileCalendar.header"].label.contains("2027"))
    january.swipeLeft()
    let friday = app.buttons["mobileCalendar.month.day.2027-01-08"]
    XCTAssertTrue(friday.waitForExistence(timeout: 6))
    XCTAssertTrue(friday.isSelected)
    header.tap()
    XCTAssertTrue(friday.isSelected)
  }

  @MainActor func testAccessibleMonthScrollsToLastEntryAndResetsOnDayChange() throws {
    continueAfterFailure = false
    let app = launchMonth(largeText: true)
    let header = app.buttons["mobileCalendar.month.disclosure"]
    XCTAssertTrue(header.waitForExistence(timeout: 15))
    XCTAssertEqual(header.value as? String, "Week")
    let first = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Team standup")).firstMatch
    let last = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Design review")).firstMatch
    XCTAssertTrue(first.waitForExistence(timeout: 8))
    let bottom = app.tabBars.firstMatch.frame.minY
    XCTAssertLessThan(first.frame.maxY, bottom)
    let agenda = app.collectionViews["mobileCalendar.agendaPanel"]
    for _ in 0..<6 {
      if last.exists && last.frame.maxY < bottom { break }
      agenda.swipeUp()
    }
    XCTAssertTrue(last.isHittable)
    XCTAssertLessThan(last.frame.maxY, bottom)
    last.tap()
    let cancel = app.buttons["mobileEditCalendarEvent.cancel"]
    XCTAssertTrue(cancel.waitForExistence(timeout: 8))
    cancel.tap()
    XCTAssertTrue(last.isHittable)
    let dates = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "mobileCalendar.month.day."))
    // The lazy pager may cache buttons for an adjacent week offscreen.
    let today = dates.matching(NSPredicate(format: "label BEGINSWITH %@", "Today")).firstMatch
    XCTAssertTrue(today.isSelected)
    let key = today.identifier
    // Asking whether one of those can be tapped fails the test, so its frame is read first.
    let screen = app.frame
    let other = try XCTUnwrap(
      dates.allElementsBoundByIndex.first { screen.contains($0.frame) && $0.isHittable && !$0.isSelected })
    other.tap()
    XCTAssertFalse(today.isSelected)
    app.buttons[key].tap()
    XCTAssertTrue(first.waitForExistence(timeout: 6))
    XCTAssertLessThan(first.frame.maxY, bottom)
    XCTAssertTrue(first.isHittable)
  }

  @MainActor private func launchMonth(dayKey: String? = nil, largeText: Bool = false) -> XCUIApplication {
    let route = "lorvex://tab/calendar/month" + (dayKey.map { "/" + $0 } ?? "")
    let app = LorvexApp()
    app.launchArguments = [
      "-setupCompleted", "YES", "-lorvexSeedSampleData", "-lorvexOpenURL", route,
      "-lorvexPreviewNow", "11:20", "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
    ]
    if largeText {
      app.launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
    }
    app.launch()
    return app
  }

  @MainActor private func launchWeek(dayKey: String? = nil, largeText: Bool = false) -> XCUIApplication {
    let app = LorvexApp()
    let route = "lorvex://tab/calendar/week" + (dayKey.map { "/" + $0 } ?? "")
    app.launchArguments = [
      "-setupCompleted", "YES", "-lorvexSeedSampleData", "-lorvexOpenURL", route,
      "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
    ]
    if largeText {
      app.launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
    }
    app.launch()
    return app
  }
}
