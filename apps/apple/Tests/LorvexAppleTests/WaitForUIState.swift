/// Undo, link detection and derived views finish after the initiating action.
/// Observe the result on the main actor and leave time for the pending work to run.
@MainActor
func waitForUIState(
  timeout: Duration = .seconds(30), _ condition: () async throws -> Bool
) async throws -> Bool {
  let clock = ContinuousClock()
  let deadline = clock.now.advanced(by: timeout)
  while try await !condition() {
    guard clock.now < deadline else { return false }
    try await Task.sleep(for: .milliseconds(50))
  }
  return true
}
