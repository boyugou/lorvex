import XCTest

extension XCUIElement {
  /// The back button of a navigation bar, or of the app's first one. iOS 26
  /// gives it an identifier; before that it is known only as the bar's first
  /// button.
  @MainActor var backButton: XCUIElement {
    if #available(iOS 26, *) { return buttons.matching(identifier: "BackButton").firstMatch }
    let bar = self is XCUIApplication ? navigationBars.firstMatch : self
    return bar.buttons.element(boundBy: 0)
  }
}
