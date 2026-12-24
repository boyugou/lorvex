import Foundation

/// The part of an erase that empties the system's search.
public enum SystemSearchCleanup {
  /// Runs `clear` and says whether it finished by the deadline.
  ///
  /// An erase never depends on the answer. The system can take minutes, answer nothing, or have its
  /// search turned off, and a person who asked for their data to be erased gets that. The next write to
  /// the search removes what an erase left there (``SpotlightIndexer``).
  @MainActor
  public static func run(
    deadline: Duration, _ clear: @escaping @MainActor () async throws -> Void
  ) async -> Bool {
    let (results, result) = AsyncStream.makeStream(of: Bool.self)
    let cleanup = Task {
      do {
        try await clear()
        result.yield(true)
      } catch {
        result.yield(false)
      }
    }
    let timer = Task {
      try? await Task.sleep(for: deadline)
      result.yield(false)
    }
    defer {
      timer.cancel()
      cleanup.cancel()
    }
    var answers = results.makeAsyncIterator()
    return await answers.next() ?? false
  }
}
