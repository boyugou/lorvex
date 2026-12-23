import Foundation
import Testing

@testable import LorvexApple

/// The app carries the file it hands to Claude, and the file starts what the
/// app installs. Its content against its sources is a static gate
/// (`script/build_claude_extension.py --check`).
@Test
func theClaudeExtensionShipsWithTheApp() throws {
  let file = try #require(ClaudeExtension.fileURL)
  let directory = FileManager.default.temporaryDirectory
    .appendingPathComponent("claude-extension-\(UUID().uuidString)", isDirectory: true)
  defer { try? FileManager.default.removeItem(at: directory) }
  let unpack = Process()
  unpack.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
  unpack.arguments = ["-x", "-k", file.path, directory.path]
  try unpack.run()
  unpack.waitUntilExit()
  #expect(unpack.terminationStatus == 0)

  let manifest = try #require(
    try JSONSerialization.jsonObject(
      with: Data(contentsOf: directory.appendingPathComponent("manifest.json"))) as? [String: Any])
  let server = try #require(manifest["server"] as? [String: Any])
  let entryPoint = try #require(server["entry_point"] as? String)
  let launch = try #require(server["mcp_config"] as? [String: Any])
  // Run through the shell, the launcher starts even where unpacking loses its
  // executable bit.
  #expect(launch["command"] as? String == "/bin/bash")
  #expect(launch["args"] as? [String] == ["${__dirname}/\(entryPoint)"])
  let launcher = try String(contentsOf: directory.appendingPathComponent(entryPoint), encoding: .utf8)
  let bundled = MCPHelperProbe.helperURL(bundleURL: URL(fileURLWithPath: "/Applications/Lorvex.app"))
  #expect(launcher.contains(String(bundled.path.dropFirst("/Applications/Lorvex.app/".count))))
}
