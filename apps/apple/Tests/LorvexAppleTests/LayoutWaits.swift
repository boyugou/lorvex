import Foundation

/// Stands in for one of the layout's waits: each wait goes on until the test
/// ends it.
@MainActor
final class LayoutWaits {
  private var waiters: [CheckedContinuation<Void, Never>] = []
  private var ended = 0
  private var returned = 0

  /// Suspends until the test ends this wait.
  func wait() async {
    await withCheckedContinuation { waiters.append($0) }
    returned += 1
  }

  /// Whether `count` waits are going, polled for up to two seconds.
  func started(_ count: Int) async -> Bool {
    for _ in 0..<100 {
      if waiters.count == count { return true }
      try? await Task.sleep(for: .milliseconds(20))
    }
    return false
  }

  /// Ends the earliest wait still going, and returns once the code that
  /// waited has run on from it; false if it has not within two seconds.
  func endNext() async -> Bool {
    guard !waiters.isEmpty else { return false }
    waiters.removeFirst().resume()
    ended += 1
    for _ in 0..<400 {
      // The wait returns and its caller runs on in one turn of the main
      // actor, so a turn that sees the wait returned comes after both.
      if returned == ended { return true }
      try? await Task.sleep(for: .milliseconds(5))
    }
    return false
  }
}
