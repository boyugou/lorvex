import AppKit
import LorvexCore
import SwiftUI
import Testing

@testable import LorvexApple

/// The habit inspector's action row at widths narrower than its one line,
/// as a long translation of the standing makes of the inspector's narrowest
/// width: the row grows taller instead of wider. A row wider than the
/// inspector pushes the inspector's close button and every panel's right edge
/// out of view.
@MainActor
@Suite("Habit inspector action row layout")
struct HabitDetailActionsLayoutTests {
  private func renderedSize<V: View>(_ view: V, width: CGFloat) -> CGSize {
    let renderer = ImageRenderer(content: view)
    renderer.proposedSize = ProposedViewSize(width: width, height: nil)
    return renderer.nsImage?.size ?? .zero
  }

  private func row(_ habit: LorvexHabit, store: AppStore) -> some View {
    HabitDetailActions(
      store: store, habit: habit, progress: HabitPeriodProgress.current(habit: habit),
      isChoosingAppearance: .constant(false))
  }

  private func habit(isSkipped: Bool = false) -> LorvexHabit {
    LorvexHabit(
      id: "h", name: "Run", icon: nil, color: nil, cue: nil, frequencyType: "daily",
      targetCount: 1, completionsToday: 0, totalCompletions: 0, completionRate30d: 0,
      archived: false, isSkipped: isSkipped)
  }

  @Test("The rate and its counted units fit the narrow Mac inspector")
  func inspectorRate() async throws {
    let core = try makeInMemoryCore()
    let item = try await core.createHabit(
      name: "Read", cue: nil, icon: nil, color: nil, targetCount: 100, cadence: .daily)
    let today = try #require(try await core.loadToday().logicalDay)
    _ = try await core.adjustHabitCompletion(id: item.id, date: today, delta: 99)
    let stats = try await core.getHabitStats(id: item.id)
    #expect(stats.adherence30d?.credited == 99)
    #expect(stats.adherence30d?.due == 100)
    let panel = HabitProgressPanel(habit: item, stats: stats)
    for width: CGFloat in [230, 300, 400] {
      let size = renderedSize(panel, width: width)
      #expect(size.height > 0)
      #expect(size.width <= width, "the rate widened a \(width) pt inspector")
    }
  }

  @Test("A row too narrow for its one line stacks the standing over the chips instead of widening")
  func narrowRowStacks() throws {
    let store = AppStore(core: try makeInMemoryCore())
    let open = row(habit(), store: store)
    let roomy = renderedSize(open, width: 600)
    let narrow = renderedSize(open, width: 190)

    #expect(narrow.width <= 190, "the row is \(narrow.width) pt wide in 190 pt")
    #expect(narrow.height > roomy.height, "the standing moves above the chips")
  }

  @Test("A habit set aside for today stacks the same way")
  func skippedRowStacks() throws {
    let store = AppStore(core: try makeInMemoryCore())
    let skipped = row(habit(isSkipped: true), store: store)
    let roomy = renderedSize(skipped, width: 600)
    let narrow = renderedSize(skipped, width: 150)

    #expect(narrow.width <= 150, "the row is \(narrow.width) pt wide in 150 pt")
    #expect(narrow.height > roomy.height)
  }

  @Test("A check-in and its correction fit the same inspector column across habit states")
  func actionStates() throws {
    let store = AppStore(core: try makeInMemoryCore())
    var weekly = habit()
    weekly.frequencyType = "times_per_week"
    weekly.perPeriodTarget = 3
    weekly.periodMetDays = 1
    var earlier = weekly
    earlier.periodMetDays = 3
    var kept = weekly
    kept.completionsToday = 1
    var skipped = weekly
    skipped.isSkipped = true
    var partial = habit()
    partial.targetCount = 1000
    partial.completionsToday = 999
    var done = habit()
    done.completionsToday = 1
    for width: CGFloat in [190, 230, 292, 420] {
      for item in [habit(), done, weekly, kept, skipped, earlier, partial, habit(isSkipped: true)] {
        let size = renderedSize(row(item, store: store), width: width)
        #expect(size.width <= width)
        #expect(size.height >= 28)
      }
    }
    let open = renderedSize(row(habit(), store: store), width: 420)
    let withProgress = renderedSize(row(weekly, store: store), width: 420)
    #expect(withProgress.height > open.height)
  }

  private struct LiveActions: View {
    let store: AppStore
    let displayed: (Int) -> Void

    var body: some View {
      if let item = store.orderedHabits.first {
        HabitDetailActions(
          store: store, habit: item, progress: HabitPeriodProgress.current(habit: item),
          isChoosingAppearance: .constant(false)
        )
        .onChange(of: item.completionsToday) { _, count in displayed(count) }
      }
    }
  }

  @Test("The leading action checks in, and correcting it takes a different click")
  func checkInAndCorrect() async throws {
    let core = try makeInMemoryCore()
    _ = try await core.createHabit(name: "Read", cue: nil, icon: nil, color: nil, targetCount: 1, cadence: .daily)
    let feedback = RecordingFeedbackProvider()
    let store = AppStore(
      core: core, feedbackProvider: feedback, taskSearchIndexer: NoopTaskSearchIndexer(),
      widgetSnapshotPublisher: NoopWidgetSnapshotPublisher())
    await store.refresh()
    try #require(store.orderedHabits.first?.completionsToday == 0)
    let width: CGFloat = 440
    var visibleCount = 0
    let host = NSHostingView(
      rootView: LiveActions(store: store, displayed: { visibleCount = $0 }).frame(width: width, height: 36)
        .transaction { $0.disablesAnimations = true }
        .environment(\.layoutDirection, .leftToRight))
    let panel = NSPanel(
      contentRect: NSRect(x: -20000, y: -20000, width: width, height: 36),
      styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    panel.contentView = host
    panel.orderBack(nil)
    defer { panel.orderOut(nil); panel.contentView = nil }

    func click(at x: CGFloat) throws {
      host.layoutSubtreeIfNeeded()
      let point = host.convert(NSPoint(x: x, y: host.bounds.midY), to: nil)
      for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
        let event = try #require(
          NSEvent.mouseEvent(
            with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: panel.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1))
        panel.sendEvent(event)
      }
    }

    try click(at: 26)
    try #require(
      try await waitForUIState() {
        visibleCount == 1
      })
    try click(at: 26)
    // Leave room for the overflow button and the gap before it.
    try click(at: width - 56)
    #expect(
      try await waitForUIState() {
        store.orderedHabits.first?.completionsToday == 0
      })
    #expect(store.orderedHabits.first?.isSkipped == false)
    #expect(feedback.recorded == [.habitCompleted, .habitReset])
  }

}
