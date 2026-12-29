import XCTest

final class WidgetLinkTests: XCTestCase {
  @MainActor
  private func gallery(_ section: String, largeText: Bool = false) -> XCUIApplication {
    continueAfterFailure = false
    let app = LorvexApp()
    app.launchArguments = [
      "-lorvexWidgetGallery", "-lorvexWidgetGallerySection", section,
      "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
    ]
    if largeText {
      app.launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
    }
    app.launch()
    let first =
      switch section {
      case "large": "gallery.systemLarge"
      case "events": "gallery.upcoming"
      default: "gallery.running"
      }
    XCTAssertTrue(app.staticTexts[first].waitForExistence(timeout: 20))
    let image = XCTAttachment(screenshot: app.screenshot())
    image.name = largeText ? "Large text" : section
    image.lifetime = .keepAlways
    add(image)
    return app
  }

  @MainActor
  func testSmallCalendarEntryOpensTheDayItShows() {
    let app = gallery("events")
    for (index, tile) in ["upcoming", "current"].enumerated() {
      let event = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Design review")).element(
        boundBy: index)
      XCTAssertTrue(event.isHittable, app.debugDescription)
      event.tap()
      let caption = app.staticTexts["gallery.\(tile)"]
      XCTAssertTrue(
        caption.wait(for: \.label, toEqual: "lorvex://open/calendar?day=2026-06-30", timeout: 5), caption.label)
    }
  }

  @MainActor
  func testBothWidgetSizesKeepTheNextEventAtLargestTextSize() {
    let app = gallery("events", largeText: true)
    let events = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Design review"))
    XCTAssertTrue(events.element(boundBy: 0).isHittable, app.debugDescription)
    let medium = events.element(boundBy: 2)
    if !medium.isHittable { app.swipeUp() }
    XCTAssertTrue(medium.isHittable, app.debugDescription)
    medium.tap()
    let caption = app.staticTexts["gallery.same day"]
    XCTAssertTrue(
      caption.wait(for: \.label, toEqual: "lorvex://open/calendar?day=2026-06-30", timeout: 5), caption.label)
  }

  @MainActor
  func testTodayTitlesOpenTheirTasks() {
    let app = gallery("today")
    // The first two tiles show the same task at two clocks. Check each
    // destination independently so a tap on another tile cannot pass.
    let titles = app.descendants(matching: .any).matching(
      NSPredicate(format: "label == %@", "Review the Q3 planning doc"))
    let rings = app.buttons.matching(NSPredicate(format: "label == %@", "Complete Review the Q3 planning doc"))
    for (index, tile) in ["running", "next"].enumerated() {
      let ring = rings.element(boundBy: index)
      XCTAssertTrue(ring.isHittable)
      XCTAssertFalse(ring.isSelected)
      let title = titles.element(boundBy: index)
      XCTAssertTrue(title.isHittable)
      title.tap()
      let caption = app.staticTexts["gallery.\(tile)"]
      XCTAssertTrue(caption.wait(for: \.label, toEqual: "lorvex://task/task-0", timeout: 5), caption.label)
    }
    app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", "Read the GRPO paper")).firstMatch.tap()
    let open = app.staticTexts["gallery.open day"]
    XCTAssertTrue(open.wait(for: \.label, toEqual: "lorvex://task/open-0", timeout: 5), open.label)

    let medium = titles.element(boundBy: 2)
    if !medium.isHittable { app.swipeUp() }
    XCTAssertFalse(rings.element(boundBy: 2).isSelected)
    medium.tap()
    let card = app.staticTexts["gallery.systemMedium"]
    XCTAssertTrue(card.wait(for: \.label, toEqual: "lorvex://task/task-0", timeout: 5), card.label)
    app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", "Refactor the sync layer"))
      .firstMatch.tap()
    XCTAssertTrue(card.wait(for: \.label, toEqual: "lorvex://task/task-1", timeout: 5), card.label)
  }

  @MainActor
  func testLargeTitleOpensItsTask() {
    let app = gallery("large")
    let card = app.staticTexts["gallery.systemLarge"]
    let ring = app.buttons["Complete Review the Q3 planning doc"]
    XCTAssertTrue(ring.isHittable)
    XCTAssertFalse(ring.isSelected)
    app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", "Review the Q3 planning doc"))
      .firstMatch.tap()
    XCTAssertTrue(card.wait(for: \.label, toEqual: "lorvex://task/task-0", timeout: 5), card.label)
  }

  @MainActor
  func testOpenDayStillHasATaskAtLargestTextSize() {
    let app = gallery("today", largeText: true)
    let tile = app.staticTexts["gallery.open day"]
    let title = app.buttons["Read the GRPO paper"]
    XCTAssertTrue(title.isHittable)
    title.tap()
    XCTAssertTrue(tile.wait(for: \.label, toEqual: "lorvex://task/open-0", timeout: 5), tile.label)
  }
}
