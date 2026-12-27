import XCTest

extension XCUIApplication {
  /// Seeded launches can show the same task IDs on Today before the deep
  /// link opens Tasks. Only the loaded scope has an enabled Select button.
  @discardableResult
  func waitForTaskScope(file: StaticString = #filePath, line: UInt = #line) -> XCUIElement {
    let select = buttons["mobileTasks.batch.toggle"]
    XCTAssertTrue(select.waitForExistence(timeout: 35), debugDescription, file: file, line: line)
    XCTAssertTrue(select.wait(for: \.isEnabled, toEqual: true, timeout: 12), debugDescription, file: file, line: line)
    return select
  }

  /// The open task page's headline, whose value is the title: it is edited in
  /// place, so it is a text field and not a label.
  var taskTitle: XCUIElement {
    descendants(matching: .any).matching(identifier: "task.detail.title").firstMatch
  }

  /// Waits for the page of the task named `title`.
  func showsTask(_ title: String, timeout: TimeInterval) -> Bool {
    let shown = NSPredicate { _, _ in self.taskTitle.exists && self.taskTitle.value as? String == title }
    return XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: shown, object: nil)], timeout: timeout)
      == .completed
  }
}

extension XCUIElement {
  /// Turns a labeled switch over by its own control: the row's middle is the
  /// label. A loaded machine can drop a tap, so the value says whether it took.
  func flip(file: StaticString = #filePath, line: UInt = #line) {
    let before = value as? String
    let control = switches.firstMatch
    for _ in 0..<3 where value as? String == before {
      (control.exists ? control : self).tap()
      let turned = NSPredicate { _, _ in self.value as? String != before }
      _ = XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: turned, object: nil)], timeout: 3)
    }
    XCTAssertNotEqual(value as? String, before, file: file, line: line)
  }
}
