/// Holds core reads or writes until released, so a test can act while they
/// are in flight. Install it through a `StubCoreService` gate, such as
/// `upsertDailyReviewGate`, `loadDailyReviewGate` or `completeTaskGate`:
/// `waitUntilHeld()` returns once an operation reached the gate, and
/// `release()` lets every operation held there finish, and any that reach it
/// later pass straight through.
actor ReviewGate {
  private var held = false
  private var released = false
  private var heldContinuation: CheckedContinuation<Void, Never>?
  private var releaseContinuations: [CheckedContinuation<Void, Never>] = []

  func hold() async {
    held = true
    heldContinuation?.resume()
    heldContinuation = nil
    if !released {
      await withCheckedContinuation { releaseContinuations.append($0) }
    }
  }

  /// Whether an operation has reached the gate.
  var hasHeld: Bool { held }

  func waitUntilHeld() async {
    if held { return }
    await withCheckedContinuation { heldContinuation = $0 }
  }

  func release() {
    released = true
    for continuation in releaseContinuations { continuation.resume() }
    releaseContinuations = []
  }
}
