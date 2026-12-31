import XCTest

/// Lorvex as a test launches it: with an empty store the first time, so nothing an
/// earlier test wrote is there. A second launch in the same test keeps the store.
final class LorvexApp: XCUIApplication {
  /// Only tests of system search or device erasure should publish their
  /// temporary tasks, lists, habits and events to the shared system index.
  var usesSystemSearch = false

  /// Fresh stores seed and refresh before following the launch URL. On a
  /// loaded runner the first screen may still be Today after 20 seconds.
  static let seededDestinationTimeout: TimeInterval = 45

  override func launch() {
    launchArguments.removeAll { $0 == "-lorvexIsolateSearch" }
    if !usesSystemSearch { launchArguments.append("-lorvexIsolateSearch") }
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

extension XCUIElement {
  /// Accessibility converts screen coordinates back into a height. A 44 pt
  /// target can measure 43.99999999999997 pt on iOS 18. Keep subpixel misses
  /// visible while ignoring that arithmetic noise.
  @MainActor func assertTapHeight(file: StaticString = #filePath, line: UInt = #line) {
    XCTAssertGreaterThanOrEqual(frame.height, 44 - 1e-9, file: file, line: line)
  }
}

extension XCTestCase {
  /// The simulator can finish synthesizing keys while the field is still
  /// receiving them. Require the exact value before the next action.
  @MainActor
  func expectValue(
    _ expected: String, in field: XCUIElement, file: StaticString = #filePath, line: UInt = #line
  ) {
    let received = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", expected), object: field)
    wait(for: [received], timeout: 20)
    XCTAssertEqual(field.value as? String, expected, file: file, line: line)
  }
}
