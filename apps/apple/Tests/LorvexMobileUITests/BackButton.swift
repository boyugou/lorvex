import XCTest

extension XCUIElement {
  /// A navigation bar's back button. iOS 26 gives it an identifier; before
  /// that it is known only as the bar's first button.
  @MainActor var backButton: XCUIElement {
    if #available(iOS 26, *) { return buttons["BackButton"] }
    return buttons.element(boundBy: 0)
  }
}
