import Foundation

/// A folder of its own in the temporary directory, removed with the test that
/// holds it.
final class TestTemporaryDirectory: Sendable {
  let url = FileManager.default.temporaryDirectory
    .appendingPathComponent("lorvex-test-\(UUID().uuidString)")

  init() throws {
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
  }

  deinit { try? FileManager.default.removeItem(at: url) }

  /// A path that nothing holds yet, in a folder that does not exist yet.
  func unusedURL(_ name: String) -> URL {
    url.appendingPathComponent(UUID().uuidString).appendingPathComponent(name)
  }
}
