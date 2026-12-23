// Times how long the Mac app takes from its start to its first window on screen.
//
// Usage: measure_mac_launch <launches> <Lorvex.app> [<Lorvex.app> ...]
//
// For a machine whose Lorvex data may be deleted, such as a hosted runner: every app
// starts with an empty store, because an older version cannot open a newer one's. It
// refuses to run anywhere but on a runner GitHub hosts.
// `.github/workflows/mac-release-runtime.yml` runs it over published versions.
import AppKit

let arguments = CommandLine.arguments.dropFirst()
guard let count = arguments.first.flatMap({ Int($0) }), arguments.count > 1,
  ProcessInfo.processInfo.environment["RUNNER_ENVIRONMENT"] == "github-hosted"
else {
  FileHandle.standardError.write(
    Data("usage, on a hosted runner: measure_mac_launch <launches> <app>...\n".utf8))
  exit(2)
}

func deleteData() {
  let library = FileManager.default.homeDirectoryForCurrentUser.appending(path: "Library")
  for folder in ["Containers", "Group Containers"] {
    let parent = library.appending(path: folder)
    let names = (try? FileManager.default.contentsOfDirectory(atPath: parent.path)) ?? []
    for name in names where name.lowercased().contains("lorvex") {
      let store = parent.appending(path: name)
      // The system keeps a container's own folder; what is inside can go.
      let children = (try? FileManager.default.contentsOfDirectory(atPath: store.path)) ?? []
      for child in children { try? FileManager.default.removeItem(at: store.appending(path: child)) }
    }
  }
}

func hasWindow(_ process: Int32) -> Bool {
  let windows =
    CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
  return windows.contains { window in
    guard window[kCGWindowOwnerPID as String] as? Int32 == process,
      window[kCGWindowLayer as String] as? Int == 0,
      let bounds = window[kCGWindowBounds as String] as? [String: Double]
    else { return false }
    return (bounds["Width"] ?? 0) > 300 && (bounds["Height"] ?? 0) > 200
  }
}

/// Milliseconds to the first window, or nil when none came within a minute.
func launch(_ app: URL) throws -> Double? {
  let info = NSDictionary(contentsOf: app.appending(path: "Contents/Info.plist"))
  let name = info?["CFBundleExecutable"] as? String ?? ""
  let process = Process()
  process.executableURL = app.appending(path: "Contents/MacOS/\(name)")
  process.standardOutput = FileHandle.nullDevice
  process.standardError = FileHandle.nullDevice
  let start = ContinuousClock.now
  try process.run()
  var elapsed: Double?
  while start.duration(to: .now) < .seconds(60), process.isRunning {
    if hasWindow(process.processIdentifier) {
      elapsed = start.duration(to: .now) / .milliseconds(1)
      break
    }
    usleep(4_000)
  }
  // The work after the first window belongs to this launch, not to the next one.
  sleep(4)
  process.terminate()
  let asked = ContinuousClock.now
  while process.isRunning, asked.duration(to: .now) < .seconds(10) { usleep(50_000) }
  if process.isRunning { kill(process.processIdentifier, SIGKILL) }
  sleep(1)
  return elapsed
}

for path in arguments.dropFirst() {
  let app = URL(filePath: path)
  let info = NSDictionary(contentsOf: app.appending(path: "Contents/Info.plist"))
  let version = info?["CFBundleShortVersionString"] as? String ?? "?"
  let build = info?["CFBundleVersion"] as? String ?? "?"
  deleteData()
  let times = try (0...count).map { _ in try launch(app) }
  let later = times.dropFirst().compactMap { $0 }.sorted()
  let text = times.map { $0.map { String(Int($0)) } ?? "none" }.joined(separator: " ")
  let median = later.isEmpty ? "none" : String(Int(later[later.count / 2]))
  print("\(version)+\(build)  median \(median) ms  first launch, then the rest: \(text)")
  fflush(stdout)
}
