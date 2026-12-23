import Foundation
import GRDB
import LorvexDomain
import LorvexStore
import Testing

@testable import LorvexCore

/// The MetricKit crash/hang observability path: the pure diagnostic→`error_logs`
/// mapping, and the read surfaces that render the appended rows on both the
/// on-disk core and the in-memory fake.
@Suite("MetricKit diagnostics")
struct MetricKitDiagnosticsTests {

  // MARK: - Diagnostic → error_logs mapping

  @Test("crash maps to error / metrickit.crash with an exception+signal summary")
  func crashMapping() {
    let record = MetricKitDiagnosticMapper.record(
      for: MetricKitDiagnosticFields(
        kind: .crash, exceptionType: 1, exceptionCode: 0, signal: 11,
        terminationReason: "Namespace SIGNAL", details: #"{"k":"v"}"#))

    #expect(record.source == "metrickit.crash")
    #expect(record.level == "error")
    #expect(
      record.message
        == "App crash: Namespace SIGNAL (exceptionType=1, exceptionCode=0, signal=11)")
    #expect(record.details == #"{"k":"v"}"#)
  }

  @Test("crash with no fields still maps to a stable summary")
  func crashMappingBare() {
    let record = MetricKitDiagnosticMapper.record(for: MetricKitDiagnosticFields(kind: .crash))
    #expect(record.source == "metrickit.crash")
    #expect(record.level == "error")
    #expect(record.message == "App crash")
    #expect(record.details == nil)
  }

  @Test("hang maps to error / metrickit.hang with a duration summary")
  func hangMapping() {
    let record = MetricKitDiagnosticMapper.record(
      for: MetricKitDiagnosticFields(kind: .hang, hangDurationSeconds: 3.4))
    #expect(record.source == "metrickit.hang")
    #expect(record.level == "error")
    #expect(record.message == "App hang for 3.4s")
  }

  @Test("CPU exception maps to warn / metrickit.cpu_exception")
  func cpuMapping() {
    let record = MetricKitDiagnosticMapper.record(
      for: MetricKitDiagnosticFields(kind: .cpuException, cpuTimeSeconds: 21.7))
    #expect(record.source == "metrickit.cpu_exception")
    #expect(record.level == "warn")
    #expect(record.message == "CPU exception: 21.7s of CPU time")
  }

  @Test("disk-write exception maps to warn / metrickit.disk_write with a byte label")
  func diskMapping() {
    let record = MetricKitDiagnosticMapper.record(
      for: MetricKitDiagnosticFields(kind: .diskWriteException, diskWritesBytes: 2_500_000))
    #expect(record.source == "metrickit.disk_write")
    #expect(record.level == "warn")
    #expect(record.message == "Excessive disk writes: 2.5 MB")
  }

  // MARK: - Report digest

  /// One frame of a call stack tree, holding the next ones.
  private func frame(_ binary: String, _ offset: Int, samples: Int = 1, _ sub: String = "") -> String {
    """
    {"binaryUUID":"\(binary)-ID","offsetIntoBinaryTextSegment":\(offset),"sampleCount":\(samples),
    "subFrames":[\(sub)],"binaryName":"\(binary)","address":1}
    """
  }

  @Test("a crash's details name the build and hold only the thread that failed")
  func digestKeepsTheBlamedThread() throws {
    let blamed = frame("libsystem_kernel.dylib", 1, frame("LorvexApple", 110_324, frame("SwiftUI", 9)))
    let tree = """
      {"callStackPerThread":true,"callStacks":[
      {"threadAttributed":false,"callStackRootFrames":[\(frame("libsystem_kernel.dylib", 7))]},
      {"threadAttributed":true,"callStackRootFrames":[\(blamed)]}]}
      """
    let digest = try #require(
      MetricKitReportDigest(
        callStackTree: Data(tree.utf8), appVersion: "1.0.7", build: "243", os: "macOS 27.2 (26C50)",
        exception: "NSInvalidArgumentException: %@"))
    #expect(digest.frames == ["libsystem_kernel.dylib+1", "LorvexApple+110324", "SwiftUI+9"])
    #expect(digest.images == ["LorvexApple": "LorvexApple-ID"])
    #expect(digest.omittedFrames == nil)
    let logged = Diagnostics.redactDiagnosticText(try #require(digest.json))
    #expect(
      try JSONDecoder().decode(MetricKitReportDigest.self, from: Data(logged.utf8)) == digest,
      "the log's redaction leaves it whole")
  }

  @Test("a hang's details follow the branch most samples were taken in")
  func digestFollowsTheHeaviestBranch() throws {
    let branches = frame("AppKit", 2, samples: 3) + "," + frame("LorvexCore", 5, samples: 9)
    let tree = """
      {"callStackPerThread":false,"callStacks":[{"callStackRootFrames":[\(frame("SwiftUI", 1, samples: 12, branches))]}]}
      """
    let digest = try #require(MetricKitReportDigest(callStackTree: Data(tree.utf8)))
    #expect(digest.frames == ["SwiftUI+1", "LorvexCore+5"])
  }

  @Test("the stack of an endless recursion keeps both ends and still fits a log row")
  func digestCutsTheMiddleOfALongStack() throws {
    let count = MetricKitReportDigest.firstFrames + MetricKitReportDigest.lastFrames + 400
    let nested = (0..<count).reversed().reduce("") { frame("LorvexSyncTransport", 10_000_000 + $1, $0) }
    let tree = """
      {"callStacks":[{"threadAttributed":true,"callStackRootFrames":[\(nested)]}]}
      """
    let digest = try #require(MetricKitReportDigest(callStackTree: Data(tree.utf8)))
    #expect(digest.omittedFrames == 400)
    #expect(digest.frames.first == "LorvexSyncTransport+10000000")
    #expect(digest.frames.last == "LorvexSyncTransport+\(10_000_000 + count - 1)")
    #expect(try #require(digest.json).utf8.count < 6000)
    #expect(MetricKitReportDigest(callStackTree: Data("{}".utf8)) == nil)
  }

  // MARK: - Aggregate metric → error_logs mapping

  @Test("aggregate metrics map to an info metrickit.metrics record with compact JSON")
  func metricsRecordMapping() throws {
    let summary = MetricKitMetricsSummary(
      appVersion: "1.2.3", osVersion: "iOS 18.0",
      launchTimeMs: 320, hangTimeMs: 12, peakMemoryMB: 180.5,
      cpuTimeSeconds: 42, logicalWriteKB: 1500,
      foregroundExitCount: 3, backgroundExitCount: 5)
    let record = MetricKitDiagnosticMapper.record(for: summary)

    #expect(record.source == "metrickit.metrics")
    #expect(record.source == MetricKitDiagnosticMapper.metricsSource)
    #expect(record.level == "info")
    #expect(record.message.hasPrefix("MetricKit metrics: "))
    #expect(record.message.contains("launch 320ms"))
    #expect(record.message.contains("peakMem 180.5 MB"))
    #expect(record.message.contains("fgExits 3"))

    // A metrics source is not a crash/hang diagnostic kind.
    #expect(MetricKitDiagnosticMapper.kind(forSource: record.source) == nil)

    // `details` is compact JSON that round-trips the present fields; absent
    // fields are omitted rather than serialized as null.
    let details = try #require(record.details)
    #expect(!details.contains("resumeTimeMs"))
    let decoded = try JSONDecoder().decode(
      MetricKitMetricsSummary.self, from: Data(details.utf8))
    #expect(decoded == summary)
    #expect(decoded.resumeTimeMs == nil)
  }

  @Test("a launch in a wide bucket reads differently from many slow ones")
  func launchBuckets() {
    let histogram = MetricKitDurationHistogram([
      .init(from: 600, to: 800, count: 3), .init(from: 0, to: 100_000, count: 1),
      .init(from: 200_000, to: 300_000, count: 0),
    ])
    #expect(histogram.count == 4)
    #expect(histogram.mean == 13_025)
    #expect(histogram.slowest == .init(from: 0, to: 100_000, count: 1))
    #expect(MetricKitDurationHistogram([]).mean == nil)
    #expect(MetricKitDurationHistogram([]).slowest == nil)

    let record = MetricKitDiagnosticMapper.record(
      for: MetricKitMetricsSummary(
        launchTimeMs: 13_025, launchCount: 4, slowestLaunchFromMs: 0, slowestLaunchToMs: 100_000))
    #expect(record.message.contains("launch 13025ms (4, slowest 0ms-100000ms)"))
    #expect(record.details?.contains("\"launchCount\":4") == true)
  }

  @Test("a summary with no measured metrics is flagged empty")
  func metricsSummaryEmptyClassification() {
    #expect(MetricKitMetricsSummary(appVersion: "1.0", osVersion: "iOS 18.0").hasMetrics == false)
    #expect(MetricKitMetricsSummary(peakMemoryMB: 120).hasMetrics)
  }

  @Test("source strings round-trip through the reverse kind classifier")
  func sourceReverseMapping() {
    #expect(MetricKitDiagnosticMapper.kind(forSource: "metrickit.crash") == .crash)
    #expect(MetricKitDiagnosticMapper.kind(forSource: "metrickit.hang") == .hang)
    #expect(MetricKitDiagnosticMapper.kind(forSource: "metrickit.cpu_exception") == .cpuException)
    #expect(
      MetricKitDiagnosticMapper.kind(forSource: "metrickit.disk_write") == .diskWriteException)
    // Any non-MetricKit log source is not a diagnostic kind.
    #expect(MetricKitDiagnosticMapper.kind(forSource: "sync.pending_inbox") == nil)
    #expect(MetricKitDiagnosticMapper.kind(forSource: "metrickit.metrics") == nil)
  }

  // MARK: - Read surface

  @Test("appended diagnostics render newest-first on the read surface")
  func readSurfaceRendersRowsNewestFirst() async throws {
    let service = try makeService()

    let crash = MetricKitDiagnosticMapper.record(
      for: MetricKitDiagnosticFields(
        kind: .crash, signal: 11, terminationReason: "SIGSEGV", details: "{}"))
    let hang = MetricKitDiagnosticMapper.record(
      for: MetricKitDiagnosticFields(kind: .hang, hangDurationSeconds: 2.0))
    try await service.appendDiagnosticLog(
      source: crash.source, level: crash.level, message: crash.message, details: crash.details)
    try await service.appendDiagnosticLog(
      source: hang.source, level: hang.level, message: hang.message, details: hang.details)

    let page = try await service.loadRecentLogs(
      limit: 20, offset: 0, since: nil, levels: nil, sources: ["error_log"], redact: false)

    #expect(page.entries.count == 2)
    // Newest-first: the hang was appended after the crash.
    #expect(page.entries.first?.summary == hang.message)
    #expect(page.entries.first?.level == .error)
    #expect(page.entries.last?.summary == crash.message)
    #expect(page.entries.allSatisfy { $0.source == "error_log" })

    // The diagnostics snapshot the settings surface binds to sees them too.
    let snapshot = try await service.loadRuntimeDiagnostics()
    let summaries = snapshot.recentLogs.entries.map(\.summary)
    #expect(summaries.contains(crash.message))
    #expect(summaries.contains(hang.message))
  }

  @Test("empty source or message is dropped")
  func appendDropsEmptySourceOrMessage() async throws {
    let service = try makeService()
    try await service.appendDiagnosticLog(source: "  ", level: "error", message: "x", details: nil)
    try await service.appendDiagnosticLog(
      source: "metrickit.crash", level: "error", message: "   ", details: nil)

    let page = try await service.loadRecentLogs(
      limit: 20, offset: 0, since: nil, levels: nil, sources: ["error_log"], redact: false)
    #expect(page.entries.isEmpty)
  }

  // MARK: - Read surface (on-disk core)

  private func makeService() throws -> SwiftLorvexCoreService {
    let schemaURL = URL(fileURLWithPath: #filePath)
      .deletingLastPathComponent()
      .deletingLastPathComponent()
      .deletingLastPathComponent()
      .deletingLastPathComponent()
      .deletingLastPathComponent()
      .appendingPathComponent("schema/schema.sql")
    let schemaSQL = try String(contentsOf: schemaURL, encoding: .utf8)
    let store = try LorvexStore.openInMemory(
      schemaSQL: schemaSQL, migrations: try SwiftLorvexCoreService.resolveSchemaMigrations())
    return SwiftLorvexCoreService(store: store)
  }

  @Test("appendDiagnosticLog persists an error_logs row the merged feed surfaces")
  func onDiskAppendPersistsAndSurfaces() async throws {
    let service = try makeService()
    let record = MetricKitDiagnosticMapper.record(
      for: MetricKitDiagnosticFields(
        kind: .crash, exceptionType: 1, signal: 11, terminationReason: "SIGSEGV",
        details: #"{"signal":11}"#))

    try await service.appendDiagnosticLog(
      source: record.source, level: record.level, message: record.message,
      details: record.details)

    // The raw row lands in error_logs with the metrickit source preserved.
    let row = try service.read { db -> (String, String, String)? in
      guard
        let row = try Row.fetchOne(
          db, sql: "SELECT source, level, message FROM error_logs LIMIT 1")
      else { return nil }
      let source: String = row["source"]
      let level: String = row["level"]
      let message: String = row["message"]
      return (source, level, message)
    }
    let unwrapped = try #require(row)
    #expect(unwrapped.0 == "metrickit.crash")
    #expect(unwrapped.1 == "error")
    #expect(unwrapped.2.contains("App crash"))

    // The merged read path folds it into the newest-first `error_log` stream,
    // projecting the `error_logs.source` column as per-row `origin` provenance.
    let page = try await service.loadRecentLogs(
      limit: 20, offset: 0, since: nil, levels: nil, sources: ["error_log"], redact: false)
    let entry = try #require(page.entries.first)
    #expect(entry.source == "error_log")
    #expect(entry.origin == "metrickit.crash")
    #expect(entry.isMetricKitDiagnostic)
    #expect(entry.metricKitDiagnosticKind == .crash)
    #expect(entry.level == .error)
    #expect(entry.summary.contains("App crash"))
    #expect(entry.details != nil)
  }

  @Test("aggregate metrics persist a metrickit.metrics error_logs row via the crash-path seam")
  func onDiskMetricsPersistsAndSurfaces() async throws {
    let service = try makeService()
    let summary = MetricKitMetricsSummary(
      intervalStart: "2026-07-10T00:00:00Z", intervalEnd: "2026-07-11T00:00:00Z",
      appVersion: "1.2.3", osVersion: "iOS 18.0",
      launchTimeMs: 320, peakMemoryMB: 180.5, cpuTimeSeconds: 42)
    let record = MetricKitDiagnosticMapper.record(for: summary)

    // The metrics record uses the same append seam the crash path uses.
    try await service.appendDiagnosticLog(
      source: record.source, level: record.level, message: record.message,
      details: record.details)

    // The raw row lands in error_logs under the metrics source at info level.
    let row = try service.read { db -> (String, String)? in
      guard
        let row = try Row.fetchOne(db, sql: "SELECT source, level FROM error_logs LIMIT 1")
      else { return nil }
      let source: String = row["source"]
      let level: String = row["level"]
      return (source, level)
    }
    let unwrapped = try #require(row)
    #expect(unwrapped.0 == "metrickit.metrics")
    #expect(unwrapped.1 == "info")

    // The merged feed surfaces it, but a metrics summary is NOT a crash-scoped
    // diagnostic — it must not appear in the MetricKit crash feed.
    let page = try await service.loadRecentLogs(
      limit: 20, offset: 0, since: nil, levels: nil, sources: ["error_log"], redact: false)
    let entry = try #require(page.entries.first)
    #expect(entry.source == "error_log")
    #expect(entry.origin == "metrickit.metrics")
    #expect(entry.isMetricKitDiagnostic == false)
    #expect(entry.metricKitDiagnosticKind == nil)
    #expect(entry.level == .info)
    #expect(entry.summary.hasPrefix("MetricKit metrics"))
    #expect(entry.details != nil)
  }

  @Test("the crash-scoped feed excludes non-MetricKit error_log rows")
  func onDiskCrashFeedExcludesNonCrashRows() async throws {
    let service = try makeService()
    // A real MetricKit crash and an unrelated sync failure both land in
    // `error_logs`; the Settings crash feed must show only the former.
    try await service.appendDiagnosticLog(
      source: "metrickit.crash", level: "error", message: "App crash: signal=11", details: nil)
    try await service.appendDiagnosticLog(
      source: "sync.pending_inbox", level: "error", message: "Inbox drain failed", details: nil)

    let page = try await service.loadRecentLogs(
      limit: 50, offset: 0, since: nil, levels: nil, sources: ["error_log"], redact: false)

    // The unscoped error_log stream carries both rows…
    #expect(page.entries.count == 2)
    #expect(Set(page.entries.compactMap(\.origin)) == ["metrickit.crash", "sync.pending_inbox"])

    // …but the MetricKit-scoped feed keeps only the crash.
    let scoped = page.entries.filter(\.isMetricKitDiagnostic)
    #expect(scoped.map(\.origin) == ["metrickit.crash"])

    let syncRow = try #require(page.entries.first { $0.origin == "sync.pending_inbox" })
    #expect(!syncRow.isMetricKitDiagnostic)
    #expect(syncRow.metricKitDiagnosticKind == nil)
  }
}
