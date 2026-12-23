#if os(macOS)
  import AppKit
  import Darwin
  import LorvexCore
  import SwiftUI
  import Testing

  @testable import LorvexApple

  /// The main thread's work for one keystroke in the command palette, from the
  /// inserted character to the rows it finds, over the layout-stress content and
  /// 1,500 more tasks. Text goes in through the field's own editor, so the
  /// figure covers the search, the rows and their layout. It counts processor
  /// time, which other work on the Mac does not lengthen the way it lengthens
  /// the clock.
  ///
  /// Runs only with `LORVEX_BENCH=1`:
  /// `LORVEX_BENCH=1 script/verify_swift.sh --filter CommandPaletteTypingBenchmarks`.
  @Suite(.enabled(if: ProcessInfo.processInfo.environment["LORVEX_BENCH"] == "1"), .serialized)
  @MainActor
  struct CommandPaletteTypingBenchmarks {
    @Test("Typing in the palette on a heavy store")
    func typing() async throws {
      let core = try makeInMemoryCore()
      let store = AppStore(core: core, widgetSnapshotPublisher: NoopWidgetSnapshotPublisher())
      await LorvexStressSeed.apply(
        to: core, today: store.logicalTodayDateString, timezone: TimeZone.current.identifier)
      let words = ["report", "venue", "budget", "interview", "quarterly", "contract", "review", "design"]
      for index in 0..<1_500 {
        _ = try await core.createTask(
          TaskCreateDraft(
            title: "\(words[index % 8].capitalized) \(words[(index / 8) % 8]) \(index)",
            notes: index % 3 == 0 ? "Notes on the \(words[index % 7]) and what is left to decide." : ""))
      }
      await store.refresh()
      for line in ["quarterly report", "the", "Call the caterer tomorrow 3pm", "zzzz"] {
        try await type(line, in: store)
      }
    }

    private func type(_ line: String, in store: AppStore) async throws {
      let host = NSHostingView(rootView: CommandPaletteView(store: store))
      let panel = PaletteTestPanel(
        contentRect: NSRect(x: 0, y: 0, width: 640, height: 480),
        styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
      panel.contentView = host
      defer { panel.contentView = nil }
      host.layoutSubtreeIfNeeded()
      let field = try #require(paletteField(host))
      for _ in 0..<100 where field.currentEditor() == nil {
        try await Task.sleep(for: .milliseconds(10))
      }
      let editor = try #require(field.currentEditor() as? NSTextView)
      try await Task.sleep(for: .milliseconds(300))
      var costs: [Double] = []
      for character in line {
        let start = Self.processorTime()
        editor.insertText(String(character), replacementRange: NSRange(location: NSNotFound, length: 0))
        host.layoutSubtreeIfNeeded()
        for _ in 0..<12 {
          try await Task.sleep(for: .milliseconds(10))
          host.layoutSubtreeIfNeeded()
          CATransaction.flush()
        }
        costs.append(Self.processorTime() - start)
      }
      let sorted = costs.sorted()
      print(
        "[BENCH] palette.typing \"\(line)\": first \(Self.format(costs[0])) ms,"
          + " median \(Self.format(sorted[sorted.count / 2])) ms, worst \(Self.format(sorted[sorted.count - 1])) ms")
    }

    private static func processorTime() -> Double {
      Double(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)) / 1e6
    }

    private static func format(_ ms: Double) -> String { String(format: "%.2f", ms) }
  }

  /// A key window for a palette that is never put on screen.
  @MainActor
  final class PaletteTestPanel: NSPanel {
    override var isKeyWindow: Bool { true }
    override var canBecomeKey: Bool { true }
  }

  @MainActor
  func paletteField(_ view: NSView) -> NSTextField? {
    if let field = view as? NSTextField, field.isEditable { return field }
    for child in view.subviews {
      if let found = paletteField(child) { return found }
    }
    return nil
  }
#endif
