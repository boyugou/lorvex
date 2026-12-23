import XCTest

/// Lorvex as a test launches it: with an empty store the first time, so nothing an
/// earlier test wrote is there. A second launch in the same test keeps the store.
final class LorvexApp: XCUIApplication {
  override func launch() {
    let argument = "-lorvexFreshStore"
    if !launchArguments.contains(argument) {
      launchArguments += [argument, FreshStoreToken.shared.value]
    }
    super.launch()
  }
}

/// One token for each test, renewed as the test before it finishes.
@MainActor
private final class FreshStoreToken: NSObject, XCTestObservation {
  static let shared = FreshStoreToken()
  private(set) var value = UUID().uuidString

  private override init() {
    super.init()
    XCTestObservationCenter.shared.addTestObserver(self)
  }

  nonisolated func testCaseDidFinish(_ testCase: XCTestCase) {
    MainActor.assumeIsolated { value = UUID().uuidString }
  }
}
