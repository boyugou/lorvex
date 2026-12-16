#if DEBUG && os(iOS)
  import LorvexMobile
  import XCTest

  /// Runs inside the separately signed receiver. A normal Test action
  /// must never pair with a zone or reuse a previous run.
  final class PeerTests: XCTestCase {
    @MainActor func testStep() async throws {
      let env = ProcessInfo.processInfo.environment
      try XCTSkipUnless(env["LORVEX_QA_PAIR"] != nil || env["LORVEX_QA_STEP"] != nil,
                        "Requires a disposable proposal run and an explicit step.")
      let run = try XCTUnwrap(UUID(uuidString: env["LORVEX_QA_PAIR"] ?? ""))
      let command = try XCTUnwrap(env["LORVEX_QA_STEP"])
      guard Bundle.main.bundleIdentifier == "com.lorvex.apple.proposalqa" else {
        return XCTFail("Expected the isolated proposal receiver")
      }
      print("iOS app on Mac: \(ProcessInfo.processInfo.isiOSAppOnMac)")
      do {
        let inbox = try DevelopmentMobileInbox(run: run)
        try await inbox.exercise(command)
      } catch {
        // Never put an account identifier, record contents or paths in a failure.
        let failure = error as NSError
        XCTFail("Receiver: \(failure.domain) \(failure.code)")
      }
    }
  }
#endif
