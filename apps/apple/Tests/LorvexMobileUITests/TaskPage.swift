import XCTest

extension XCUIApplication {
  /// The open task page's headline, whose value is the title: it is edited in
  /// place, so it is a text field and not a label.
  var taskTitle: XCUIElement {
    descendants(matching: .any).matching(identifier: "task.detail.title").firstMatch
  }

  var backButton: XCUIElement { navigationBars.buttons["BackButton"].firstMatch }

  /// Waits for the page of the task named `title`.
  func showsTask(_ title: String, timeout: TimeInterval) -> Bool {
    let shown = NSPredicate { _, _ in self.taskTitle.exists && self.taskTitle.value as? String == title }
    return XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: shown, object: nil)], timeout: timeout)
      == .completed
  }
}
