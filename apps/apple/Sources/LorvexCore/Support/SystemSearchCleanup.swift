import Foundation

/// The part of an erase that empties the system's search.
public enum SystemSearchCleanup {
  public enum Failure: Error { case unresponsive }

  /// Runs `clear`, and refuses when it has not finished by the deadline. The
  /// system can stop answering, also to work that was sent before. Only the
  /// caller can erase storage, so a late reply cannot turn a refusal into an
  /// erase.
  ///
  /// A busy system has taken half a minute for one answer, and the erase is
  /// refused at the deadline, so it leaves room for that.
  @MainActor
  public static func run(
    deadline: Duration = .seconds(90), _ clear: @escaping @MainActor () async throws -> Void
  ) async throws {
    let (result, completion) = AsyncThrowingStream<Void, Error>.makeStream()
    let cleanup = Task {
      do {
        try await clear()
        completion.finish()
      } catch {
        completion.finish(throwing: error)
      }
    }
    let timer = Task {
      do { try await Task.sleep(for: deadline) } catch { return }
      completion.finish(throwing: Failure.unresponsive)
    }
    defer {
      timer.cancel()
      cleanup.cancel()
    }
    var iterator = result.makeAsyncIterator()
    _ = try await iterator.next()
    try Task.checkCancellation()
  }
}
