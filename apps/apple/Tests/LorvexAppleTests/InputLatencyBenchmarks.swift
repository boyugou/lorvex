import Foundation
import LorvexCore
import LorvexSync
import Testing

@testable import LorvexApple
@testable import LorvexCore

/// What a keystroke costs in the fields that read a line as it is typed, what
/// a search costs, how long a read waits while another part of the app works on
/// the store, and what applying a first sync costs. The figures cover the app's
/// own work, not SwiftUI's.
///
/// Runs only with `LORVEX_BENCH=1`:
/// `LORVEX_BENCH=1 script/verify_swift.sh --filter InputLatencyBenchmarks`.
@Suite(.enabled(if: ProcessInfo.processInfo.environment["LORVEX_BENCH"] == "1"), .serialized)
@MainActor
struct InputLatencyBenchmarks {
  static let every = [
    "en", "zh-Hans", "ja", "ko", "fr", "pt", "es", "it", "ru", "uk", "pl", "ar", "fa", "mr", "hi", "bn", "te", "ta",
    "ur", "he", "de", "nl", "ro", "ms", "id", "vi", "tr", "th", "el",
  ]

  @Test("Reading a line as it is typed")
  func parse() {
    let lists = (0..<12).map { LorvexCaptureParser.ListOption(id: "\($0)", name: "List \($0)") }
    let english = "Call the caterer about the menu tomorrow at 3pm for 30 minutes #work !1"
    let chinese = "明天下午3点和设计团队开会30分钟讨论新版本的首页 #工作 !1"
    let long = String(repeating: "Read the notes about the venue and the guest list before Friday ", count: 15)
    for (name, languages, line) in [
      ("en/71", ["en"], english), ("en/960", ["en"], long),
      ("zh/36", ["zh-Hans", "en"], chinese), ("de+en/71", ["de", "en"], english),
      ("he+en/71", ["he", "en"], english), ("five/71", ["fr", "es", "de", "it", "en"], english),
      ("every/71", Self.every, english), ("every/960", Self.every, long),
    ] {
      func read(_ text: String) {
        _ = LorvexCaptureParser.parse(text, lists: lists, today: "2026-12-22", languages: languages)
      }
      print("[BENCH] parse.cold \(name): \(Self.format(time { read(line) })) ms")
      let keystrokes = (1...min(line.count, 120)).map { count in
        let text = line.count > 120 ? String(line.dropLast(120 - count)) : String(line.prefix(count))
        return Self.median((0..<3).map { _ in time { read(text) } })
      }
      print(
        "[BENCH] parse.keystroke \(name): median \(Self.format(Self.median(keystrokes))) ms,"
          + " worst \(Self.format(keystrokes.max() ?? 0)) ms")
    }
  }

  @Test("Searching and the palette on a heavy store")
  func search() async throws {
    try await Self.withStore { core, _ in
      let store = AppStore(core: core)
      await store.refresh()
      for query in ["r", "re", "report", "report 12", "quarterly report", "zzz", "报", "报告", "报告会"] {
        var tasks: [Double] = []
        var events: [Double] = []
        for _ in 0..<5 {
          tasks.append(
            try await timeAsync {
              _ = try await core.searchTasks(query: query, status: "all", limit: 20, offset: 0)
            })
          events.append(
            try await timeAsync { _ = try await core.searchCalendarEvents(query: query, from: nil, to: nil, limit: 50) }
          )
        }
        print(
          "[BENCH] search \"\(query)\": tasks \(Self.format(Self.median(tasks))) ms,"
            + " events \(Self.format(Self.median(events))) ms")
      }
      let found = try await core.searchTasks(query: "report", status: "all", limit: 20, offset: 0).tasks
      let line = "Call the caterer about the menu tomorrow at 3pm"
      let build = (0..<9).map { _ in
        time {
          _ = CommandPaletteResults.groups(
            query: line, tasks: found, lists: store.orderedLists + store.orderedArchivedLists,
            habits: store.orderedHabits, events: [], todayKey: store.logicalTodayDateString, now: Date(),
            timeZone: store.logicalTimeZone, capturePreview: { store.quickAddPreview($0) })
        }
      }
      print("[BENCH] palette.groups: \(Self.format(Self.median(build))) ms")
    }
  }

  @Test("Reading Today while the store is busy")
  func contention() async throws {
    try await Self.withStore { core, path in
      let quiet = try await readTimes(core) { try await Task.sleep(for: .milliseconds(400)) }
      report("quiet", quiet)
      try await core.setDailyBackupsEnabled(true)
      report(
        "daily backup",
        try await readTimes(core) {
          _ = try await core.writeDailyBackupIfDue(day: "2026-12-22", appVersion: nil, now: Date())
        })
      report(
        "retention sweep",
        try await readTimes(core) {
          try core.runLocalRetentionMaintenance(includeActiveOutboxCap: false)
        })
      let peerPath = path + ".peer.sqlite"
      let peer = SwiftLorvexCoreService(databasePath: peerPath)
      for index in 0..<1_500 {
        _ = try await peer.createTask(TaskCreateDraft(title: "Peer task \(index)", notes: "From the other device"))
      }
      var envelopes: [SyncEnvelope] = []
      var after: Int64?
      while true {
        let page = try peer.pendingOutbound(afterOutboxId: after)
        guard let last = page.last else { break }
        envelopes += page.map(\.envelope)
        after = last.outboxId
      }
      print("[BENCH] envelopes: \(envelopes.count)")
      for size in [envelopes.count / 4, envelopes.count / 2] {
        let batch = Array(envelopes.prefix(size))
        envelopes.removeFirst(size)
        report(
          "sync apply of \(size)",
          try await readTimes(core) {
            _ = try core.applyInbound(batch, undecodable: 0)
          })
      }
    }
  }

  @Test("Applying a first sync")
  func firstSync() async throws {
    let directory = FileManager.default.temporaryDirectory
      .appendingPathComponent("lorvex-apply-bench-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let peer = SwiftLorvexCoreService(databasePath: directory.appendingPathComponent("peer.sqlite").path)
    for index in 0..<3_000 {
      _ = try await peer.createTask(
        TaskCreateDraft(
          title: "Peer task \(index)", notes: "From the other device", tags: index % 5 == 0 ? ["tag\(index % 9)"] : nil)
      )
    }
    var envelopes: [SyncEnvelope] = []
    var after: Int64?
    while true {
      let page = try peer.pendingOutbound(afterOutboxId: after)
      guard let last = page.last else { break }
      envelopes += page.map(\.envelope)
      after = last.outboxId
    }
    let core = SwiftLorvexCoreService(databasePath: directory.appendingPathComponent("db.sqlite").path)
    var times: [Double] = []
    let size = 200
    for start in stride(from: 0, to: envelopes.count, by: size) {
      let batch = Array(envelopes[start..<min(start + size, envelopes.count)])
      times.append(time { _ = try? core.applyInbound(batch, undecodable: 0) })
    }
    print(
      "[BENCH] apply \(envelopes.count) in batches of \(size): total \(Self.format(times.reduce(0, +))) ms,"
        + " first \(Self.format(times[0])) ms, median \(Self.format(Self.median(times))) ms,"
        + " worst \(Self.format(times.max() ?? 0)) ms")
  }

  private func report(_ name: String, _ result: (work: Double, reads: [Double])) {
    print(
      "[BENCH] read during \(name) (\(Self.format(result.work)) ms): median \(Self.format(Self.median(result.reads))) ms,"
        + " worst \(Self.format(result.reads.max() ?? 0)) ms, \(result.reads.count) reads")
  }

  private func readTimes(
    _ core: SwiftLorvexCoreService, during work: @Sendable @escaping () async throws -> Void
  ) async throws -> (work: Double, reads: [Double]) {
    let job = Task.detached {
      let clock = ContinuousClock()
      let start = clock.now
      try await work()
      return Self.milliseconds(start.duration(to: clock.now))
    }
    let done = Flag()
    let watcher = Task.detached {
      _ = try? await job.value
      await done.set()
    }
    var reads: [Double] = []
    while await !done.value {
      reads.append(try await timeAsync { _ = try await core.loadToday() })
      try await Task.sleep(for: .milliseconds(5))
    }
    await watcher.value
    return (try await job.value, reads)
  }

  private actor Flag {
    var value = false
    func set() { value = true }
  }

  private static func withStore(_ body: (SwiftLorvexCoreService, String) async throws -> Void) async throws {
    let directory = FileManager.default.temporaryDirectory
      .appendingPathComponent("lorvex-input-bench-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let path = directory.appendingPathComponent("db.sqlite").path
    let core = SwiftLorvexCoreService(databasePath: path)
    try await core.setDailyBackupsEnabled(false)
    var lists: [LorvexList.ID] = []
    for index in 0..<12 { lists.append(try await core.createList(name: "List \(index)", description: nil).id) }
    let words = ["report", "venue", "budget", "报告", "interview", "quarterly", "contract", "review", "design", "travel"]
    for index in 0..<4_000 {
      let title = "\(words[index % 10].capitalized) \(words[(index / 10) % 10]) \(index)"
      let task = try await core.createTask(
        TaskCreateDraft(
          title: title, notes: index % 3 == 0 ? "Notes on the \(words[index % 7]) and what is left to decide." : "",
          listID: lists[index % 12], tags: index % 5 == 0 ? ["tag\(index % 9)"] : nil))
      if index % 5 != 0 { _ = try await core.completeTask(id: task.id) }
    }
    for index in 0..<500 {
      _ = try await core.createCalendarEvent(
        title: "\(words[index % 10].capitalized) meeting \(index)",
        startDate: "2026-\(String(format: "%02d", 1 + index % 12))-\(String(format: "%02d", 1 + index % 28))",
        endDate: nil, startTime: "10:00", endTime: "10:45", allDay: false, location: nil, notes: nil, recurrence: nil,
        timezone: nil, url: nil, color: nil, eventType: nil, personName: nil, attendees: nil)
    }
    try await body(core, path)
  }

  private func time(_ body: () -> Void) -> Double {
    let clock = ContinuousClock()
    let start = clock.now
    body()
    return Self.milliseconds(start.duration(to: clock.now))
  }

  private func timeAsync(_ body: () async throws -> Void) async rethrows -> Double {
    let clock = ContinuousClock()
    let start = clock.now
    try await body()
    return Self.milliseconds(start.duration(to: clock.now))
  }

  nonisolated private static func milliseconds(_ duration: Duration) -> Double {
    Double(duration.components.seconds) * 1_000 + Double(duration.components.attoseconds) / 1e15
  }

  private static func median(_ values: [Double]) -> Double {
    let sorted = values.sorted()
    return sorted.isEmpty ? 0 : sorted[sorted.count / 2]
  }

  private static func format(_ ms: Double) -> String { String(format: "%.2f", ms) }
}
