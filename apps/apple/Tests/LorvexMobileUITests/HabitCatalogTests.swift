import XCTest

@MainActor
final class HabitCatalogTests: XCTestCase {
  func testCheckInAndResetFromCatalog() {
    continueAfterFailure = false
    let app = LorvexApp()
    app.launchArguments = [
      "-setupCompleted", "YES", "-lorvexSeedSampleData", "-lorvexOpenURL", "lorvex://tab/habits",
      "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
    ]
    app.launch()
    let header = app.descendants(matching: .any).matching(identifier: "mobileHabits.progress").firstMatch
    // The first cold launch seeds the entire workspace before navigating.
    XCTAssertTrue(header.waitForExistence(timeout: 35))
    XCTAssertTrue(header.label.contains("2/4"), header.label)
    let ring = app.buttons["Complete Meditate"]
    XCTAssertTrue(ring.waitForExistence(timeout: 5))
    ring.tap()
    let reset = app.buttons["Reset Meditate"]
    XCTAssertTrue(reset.waitForExistence(timeout: 8))
    XCTAssertTrue(header.label.contains("3/4"), header.label)
    XCTAssertTrue(reset.wait(for: \.isEnabled, toEqual: true, timeout: 8))
    reset.tap()
    XCTAssertTrue(ring.waitForExistence(timeout: 8))
    XCTAssertTrue(header.label.contains("2/4"), header.label)
    let select = app.buttons["mobileHabits.batch.toggle"]
    select.tap()
    XCTAssertTrue(header.waitForNonExistence(timeout: 5))
    XCTAssertFalse(ring.exists)
    select.tap()
    XCTAssertTrue(header.waitForExistence(timeout: 5))
    XCTAssertTrue(ring.waitForExistence(timeout: 5))
  }
}

@MainActor
final class CatalogBatchSearchTests: XCTestCase {
  func testHabitBatchFollowsSearch() { checkBatch(tab: "habits", prefix: "mobileHabits") }
  func testMemoryReviewKeepsDraftUntilExplicitSave() {
    checkMemoryReview(loadSaved: false)
  }

  func testMemoryReviewUsesSavedTextWithoutLosingRename() {
    checkMemoryReview(loadSaved: true)
  }

  private func checkMemoryReview(loadSaved: Bool) {
    continueAfterFailure = false
    let app = LorvexApp()
    app.launchArguments = [
      "-setupCompleted", "YES", "-lorvexSeedSampleData", "-lorvexOpenURL", "lorvex://dest/memory",
      "-lorvexStaleMemoryEditor", "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
    ]
    app.launch()
    func element(_ id: String) -> XCUIElement {
      app.descendants(matching: .any).matching(identifier: id).firstMatch
    }
    let field = element("mobileMemory.editor.content")
    let save = app.buttons["mobileMemory.editor.save"].firstMatch
    XCTAssertTrue(field.waitForExistence(timeout: LorvexApp.seededDestinationTimeout), app.debugDescription)
    XCTAssertTrue(save.wait(for: \.isEnabled, toEqual: false, timeout: 3), app.debugDescription)
    if loadSaved {
      let title = element("mobileMemory.editor.key")
      title.tap()
      title.typeText("new_")
    }
    field.tap()
    field.typeText(loadSaved ? "Leave time for lunch. " : "Keep Fridays free. ")
    save.tap()
    let keep = element("memory.review.keep")
    XCTAssertTrue(keep.waitForExistence(timeout: 8))
    XCTAssertTrue(save.wait(for: \.isEnabled, toEqual: false, timeout: 3), app.debugDescription)
    XCTAssertTrue(element("memory.review.load").exists)
    if loadSaved {
      element("memory.review.load").tap()
      XCTAssertTrue(keep.waitForNonExistence(timeout: 5))
      XCTAssertTrue((element("mobileMemory.editor.key").value as? String)?.contains("new_") == true)
      let savedText = field.value as? String ?? ""
      XCTAssertFalse(savedText.isEmpty)
      XCTAssertFalse(savedText.contains("Leave time for lunch"))
      XCTAssertTrue(save.isEnabled)
      element("mobileMemory.editor.cancel").tap()
      return
    }
    let shot = XCTAttachment(screenshot: app.screenshot())
    shot.name = "Compare memory"
    shot.lifetime = .keepAlways
    add(shot)
    // An earlier run on the same simulator may already have saved this
    // exact text. Confirm the disabled no-op, then make a distinct edit.
    let same = element("memory.review.content").label == (field.value as? String)
    keep.tap()
    XCTAssertTrue(keep.waitForNonExistence(timeout: 5))
    XCTAssertTrue((field.value as? String)?.contains("Fridays") == true)
    if same {
      XCTAssertFalse(save.isEnabled)
      field.tap()
      field.typeText("Protect lunch. ")
    }
    XCTAssertTrue(save.wait(for: \.isEnabled, toEqual: true, timeout: 5))
    save.tap()
    XCTAssertTrue(save.waitForNonExistence(timeout: 8))
  }

  func testMemoryBatchFollowsSearch() { checkBatch(tab: "memory", prefix: "mobileMemory") }

  /// One tap opens one page, so one Back returns to the list.
  func testAMemoryOpensOnce() {
    continueAfterFailure = false
    let app = LorvexApp()
    app.launchArguments = [
      "-setupCompleted", "YES", "-lorvexSeedSampleData", "-lorvexOpenURL", "lorvex://dest/memory",
      "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
    ]
    app.launch()
    let select = app.buttons["mobileMemory.batch.toggle"]
    XCTAssertTrue(select.waitForExistence(timeout: 15))
    let entry = app.cells.buttons.firstMatch
    XCTAssertTrue(entry.waitForExistence(timeout: 5), app.debugDescription)
    entry.tap()
    XCTAssertTrue(select.waitForNonExistence(timeout: 8), app.debugDescription)
    app.navigationBars.firstMatch.backButton.tap()
    XCTAssertTrue(select.waitForExistence(timeout: 8), app.debugDescription)
  }

  private func checkBatch(tab: String, prefix: String) {
    continueAfterFailure = false
    let app = LorvexApp()
    app.launchArguments = [
      "-setupCompleted", "YES", "-lorvexSeedSampleData", "-lorvexOpenURL", "lorvex://dest/\(tab)",
      "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
    ]
    app.launch()
    let toggle = app.buttons["\(prefix).batch.toggle"]
    XCTAssertTrue(toggle.waitForExistence(timeout: 15))
    XCTAssertTrue(toggle.wait(for: \.isEnabled, toEqual: true, timeout: 8))
    toggle.tap()
    let rows = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "\(prefix).selectable."))
    XCTAssertTrue(rows.firstMatch.waitForExistence(timeout: 8))
    rows.firstMatch.tap()
    let delete = app.buttons["Delete"].firstMatch
    XCTAssertTrue(delete.waitForExistence(timeout: 5))
    XCTAssertTrue(delete.isEnabled)
    let prompt = app.staticTexts[tab == "habits" ? "Select a Habit" : "Select a Memory"]
    XCTAssertFalse(prompt.exists)
    attach(app, "Selected \(tab)")
    rows.element(boundBy: 1).tap()
    delete.tap()
    let title = app.staticTexts[tab == "habits" ? "Delete selected habits?" : "Delete selected memory?"]
    XCTAssertTrue(title.waitForExistence(timeout: 5))
    attach(app, "Confirm \(tab)")
    let dismiss = app.otherElements["PopoverDismissRegion"]
    if dismiss.exists {
      dismiss.coordinate(withNormalizedOffset: CGVector(dx: 0.12, dy: 0.35)).tap()
    } else {
      app.buttons["Cancel"].tap()
    }
    XCTAssertTrue(title.waitForNonExistence(timeout: 5))
    let search = app.navigationBars.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'search'")).firstMatch
    let field = app.searchFields.firstMatch
    if field.exists && field.isHittable {
      field.tap()
    } else {
      XCTAssertTrue(search.waitForExistence(timeout: 5))
      search.tap()
      XCTAssertTrue(field.waitForExistence(timeout: 8))
    }
    field.typeText("xyz")
    XCTAssertTrue(rows.firstMatch.waitForNonExistence(timeout: 6))
    XCTAssertFalse(prompt.exists)
    attach(app, "Empty \(tab)")
    XCTAssertTrue(delete.waitForNonExistence(timeout: 5))
    // Clear the entire query in one action even if the keyboard has
    // dismissed or changed the text. Verify the selection did not return.
    let clear = field.buttons.firstMatch
    XCTAssertTrue(clear.waitForExistence(timeout: 8), app.debugDescription)
    clear.tap()
    XCTAssertTrue(rows.firstMatch.waitForExistence(timeout: 10), app.debugDescription)
    XCTAssertFalse(rows.firstMatch.isSelected)
    XCTAssertFalse(delete.exists)
  }

  private func attach(_ app: XCUIApplication, _ title: String) {
    let attachment = XCTAttachment(screenshot: app.screenshot())
    attachment.name = title
    attachment.lifetime = .keepAlways
    add(attachment)
  }
}
