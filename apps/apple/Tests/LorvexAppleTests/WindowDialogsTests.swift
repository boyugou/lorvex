import Foundation
import Testing

/// A window that takes the Task menu's commands can be asked to cancel a repeating task or fail to
/// save, and only the window itself can show the question or the reason.
@Test func everyWindowThatTakesTaskCommandsShowsItsDialogs() throws {
  let views = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
    .deletingLastPathComponent().appendingPathComponent("Sources/LorvexApple/Views")
  var windows = 0
  for name in try FileManager.default.contentsOfDirectory(atPath: views.path) where name.hasSuffix(".swift") {
    let source = try String(contentsOf: views.appendingPathComponent(name), encoding: .utf8)
    guard source.contains("focusedSceneValue("), source.contains("\\.lorvexTaskCommandContext") else { continue }
    windows += 1
    #expect(source.contains(".lorvexStoreDialogs("), "\(name)")
  }
  #expect(windows >= 5, "the scan found the windows")
}
