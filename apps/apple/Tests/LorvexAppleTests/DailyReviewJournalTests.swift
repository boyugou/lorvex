import AppKit
import LorvexCore
import SwiftUI
import Testing

@testable import LorvexApple

@MainActor
struct DailyReviewJournalTests {
  private func note(in view: NSView, prompt: String = ReviewCalmCopy.notePrompt) -> NSTextView? {
    if let editor = view as? NSTextView,
      editor.accessibilityPlaceholderValue() == prompt
    {
      return editor
    }
    for child in view.subviews {
      if let editor = note(in: child, prompt: prompt) { return editor }
    }
    return nil
  }

  @Test("Typing, autosave and opening more prompts keep the journal line in place", arguments: [690, 980])
  func writingPosition(width: Int) async throws {
    let store = AppStore(core: try makeInMemoryCore(), widgetSnapshotPublisher: NoopWidgetSnapshotPublisher())
    await store.refresh()
    let host = NSHostingView(rootView: DailyReviewForm(store: store, date: store.selectedReviewDate))
    let window = NSWindow(
      contentRect: NSRect(x: -20000, y: -20000, width: CGFloat(width), height: 636),
      styleMask: [.borderless], backing: .buffered, defer: false)
    window.contentView = host
    defer { window.contentView = nil }
    host.layoutSubtreeIfNeeded()
    let editor = try #require(note(in: host))
    let original = editor.convert(editor.bounds, to: host)
    #expect(editor.textContainer?.lineFragmentPadding == 0)
    func checkPosition() {
      host.layoutSubtreeIfNeeded()
      #expect(note(in: host) === editor)
      let current = editor.convert(editor.bounds, to: host)
      #expect(abs(current.minX - original.minX) < 1)
      #expect(abs(current.minY - original.minY) < 1)
      #expect(abs(current.width - original.width) < 1)
    }

    editor.insertText("A quiet morning.", replacementRange: NSRange(location: 0, length: 0))
    checkPosition()
    await store.flushDailyReviewDraftIfNeeded()
    checkPosition()
    store.dailyReviewBlockersDraft = "Waiting for a sketch."
    // macOS 15 hands a change to the views in the next turn of the run loop.
    for _ in 0..<100 where note(in: host, prompt: ReviewCalmCopy.blockersPrompt) == nil {
      try await Task.sleep(for: .milliseconds(20))
      host.layoutSubtreeIfNeeded()
    }
    checkPosition()
    #expect(note(in: host, prompt: ReviewCalmCopy.blockersPrompt) != nil)
    #expect(note(in: host, prompt: ReviewCalmCopy.winsPrompt) == nil)
    #expect(note(in: host, prompt: ReviewCalmCopy.learningsPrompt) == nil)
    store.dailyReviewWinsDraft = "A good start."
    store.dailyReviewLearningsDraft = "Keep the morning free."
    checkPosition()
  }

  @Test(
    "A prompt opens ready to type and folding it preserves the entry",
    .enabled(if: ProcessInfo.processInfo.environment["LORVEX_JOURNAL_CLICKS"] == "1"),
    arguments: [380, 760])
  func optionalPromptPress(height: Int) async throws {
    let core = try makeInMemoryCore()
    let store = AppStore(core: core, widgetSnapshotPublisher: NoopWidgetSnapshotPublisher())
    await store.refresh()
    let day = store.selectedReviewDate
    let host = NSHostingView(
      rootView: DailyReviewForm(store: store, date: day)
        .environment(\.layoutDirection, .leftToRight))
    let panel = NSPanel(
      contentRect: NSRect(x: -20000, y: -20000, width: 970, height: CGFloat(height)),
      styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    panel.contentView = host
    defer { panel.orderOut(nil); panel.contentView = nil }
    try #require(!NSScreen.screens.contains { $0.frame.intersects(panel.frame) })
    panel.orderBack(nil)
    try await Task.sleep(for: .milliseconds(240))
    let summary = try #require(note(in: host))
    let initial = summary.convert(summary.bounds, to: host)
    func click() async throws {
      // The first prompt's leading glyph moves up when the new field
      // scrolls into view. Its location is independent of label length.
      let area = summary.convert(summary.bounds, to: host)
      let point = host.convert(NSPoint(x: area.minX + 15, y: area.maxY + 43), to: nil)
      for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
        let event = try #require(
          NSEvent.mouseEvent(
            with: type, location: point, modifierFlags: [],
            timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: panel.windowNumber, context: nil,
            eventNumber: 1, clickCount: 1, pressure: 1))
        panel.sendEvent(event)
      }
      try await Task.sleep(for: .milliseconds(160))
    }
    try await click()
    let field = try #require(note(in: host, prompt: ReviewCalmCopy.winsPrompt))
    #expect(panel.firstResponder === field)
    #expect(field.convert(field.bounds, to: host).maxY <= host.bounds.maxY + 1)
    if height == 760 {
      #expect(summary.convert(summary.bounds, to: host) == initial)
    }
    #expect(note(in: host, prompt: ReviewCalmCopy.blockersPrompt) == nil)
    let line = "画完了第一张草图 ✍️"
    field.insertText(line, replacementRange: NSRange(location: 0, length: 0))
    try await click()
    #expect(note(in: host, prompt: ReviewCalmCopy.winsPrompt) == nil)
    await store.flushDailyReviewDraftIfNeeded()
    #expect(try await core.loadDailyReview(date: day)?.wins == line)
    try await click()
    let reopened = try #require(note(in: host, prompt: ReviewCalmCopy.winsPrompt))
    #expect(panel.firstResponder === reopened)
    #expect(reopened.string == line)
    #expect(reopened.selectedRange() == NSRange(location: line.utf16.count, length: 0))

    // The editor grows with its text. The surrounding page owns the scroll.
    panel.firstResponder?.insertText(String(repeating: "\nAnother line.", count: 35))
    try await Task.sleep(for: .milliseconds(180))
    panel.firstResponder?.insertText("\nOne more.")
    try await Task.sleep(for: .milliseconds(180))
    let atEnd = reopened.convert(reopened.bounds, to: host)
    #expect(atEnd.maxY <= host.bounds.maxY + 1)

    let middle = (reopened.string as NSString).length - 60
    try #require(middle > 0)
    reopened.setSelectedRange(NSRange(location: middle, length: 0))
    panel.firstResponder?.insertText("An earlier thought.\n")
    try await Task.sleep(for: .milliseconds(180))
    #expect(abs(reopened.convert(reopened.bounds, to: host).minY - atEnd.minY) < 1)
  }

  @Test("Leaving a day while undoing an in-flight autosave keeps the cleared text")
  func leavingDuringAutosavePreservesUndo() async throws {
    let core = StubCoreService(preview: try makeInMemoryCore())
    let store = AppStore(core: core)
    await store.refresh()
    let day = store.selectedReviewDate
    let yesterday = try #require(LorvexDateFormatters.ymdUTCAddingDays(day, days: -1))
    let gate = ReviewGate()
    core.upsertDailyReviewGate = { await gate.hold() }
    store.dailyReviewBlockersDraft = "Waiting on the drawings."
    let autosave = Task { await store.saveDailyReviewDraft() }
    await gate.waitUntilHeld()
    core.upsertDailyReviewGate = nil
    store.dailyReviewBlockersDraft = ""
    #expect(store.hasPendingAutosaveDraftForTermination)

    let navigation = Task { await store.selectReviewDay(yesterday) }
    try await Task.sleep(for: .milliseconds(50))
    await gate.release()
    _ = await autosave.value
    #expect(await navigation.value)
    #expect(try await core.loadDailyReview(date: day)?.blockers == nil)
    #expect(try await core.loadDailyReview(date: yesterday) == nil)
    #expect(!store.hasPendingAutosaveDraftForTermination)
  }

  @Test("A refresh during a journal write preserves an undo and adopts untouched fields")
  func refreshDuringUndo() async throws {
    let core = StubCoreService(preview: try makeInMemoryCore())
    let store = AppStore(core: core)
    await store.refresh()
    let day = store.selectedReviewDate
    let gate = ReviewGate()
    core.upsertDailyReviewGate = { await gate.hold() }
    store.dailyReviewBlockersDraft = "Waiting"
    let saving = Task { await store.saveDailyReviewDraft() }
    await gate.waitUntilHeld()
    core.upsertDailyReviewGate = nil
    store.dailyReviewBlockersDraft = ""
    _ = try await core.preview.importDailyReview(
      date: day, summary: "", mood: nil,
      energyLevel: nil, wins: "Sent the draft", blockers: "Waiting", learnings: nil)
    await store.refresh()
    #expect(store.dailyReviewBlockersDraft.isEmpty)
    #expect(store.dailyReviewWinsDraft == "Sent the draft")
    _ = try await core.preview.importDailyReview(
      date: day, summary: "", mood: nil,
      energyLevel: nil, wins: "Got feedback", blockers: "Waiting", learnings: nil)
    await store.refresh()
    #expect(store.dailyReviewBlockersDraft.isEmpty)
    #expect(store.dailyReviewWinsDraft == "Got feedback")
    await gate.release()
    _ = await saving.value
    #expect(await store.flushPendingAutosaveDraftsForTermination())
    let saved = try #require(try await core.loadDailyReview(date: day))
    #expect(saved.blockers == nil)
    #expect(saved.wins == "Got feedback")
  }

  @Test("Clearing the last optional prompt keeps its editor available to type the replacement")
  func replacingOnlyBlocker() async throws {
    let core = try makeInMemoryCore()
    let store = AppStore(core: core)
    await store.refresh()
    let day = store.selectedReviewDate
    store.dailyReviewBlockersDraft = "First draft"
    let host = NSHostingView(rootView: DailyReviewForm(store: store, date: day))
    let window = NSWindow(
      contentRect: NSRect(x: -20000, y: -20000, width: 900, height: 780),
      styleMask: [.borderless], backing: .buffered, defer: false)
    window.contentView = host
    defer { window.contentView = nil }
    host.layoutSubtreeIfNeeded()
    let editor = try #require(note(in: host, prompt: ReviewCalmCopy.blockersPrompt))
    await store.flushDailyReviewDraftIfNeeded()
    editor.insertText("", replacementRange: NSRange(location: 0, length: (editor.string as NSString).length))
    await store.flushDailyReviewDraftIfNeeded()
    host.layoutSubtreeIfNeeded()
    #expect(note(in: host, prompt: ReviewCalmCopy.blockersPrompt) === editor)
    editor.insertText("等设计稿", replacementRange: NSRange(location: 0, length: 0))
    await store.flushDailyReviewDraftIfNeeded()
    #expect(try await core.loadDailyReview(date: day)?.blockers == "等设计稿")
  }

  @Test("Typing while another date loads stays on the visible date")
  func daySwitchKeepsInFlightEdits() async throws {
    let core = StubCoreService(preview: try makeInMemoryCore())
    let store = AppStore(core: core)
    await store.refresh()
    let today = store.selectedReviewDate
    let yesterday = try #require(LorvexDateFormatters.ymdUTCAddingDays(today, days: -1))
    let gate = ReviewGate()
    core.loadDailyReviewGate = { await gate.hold() }
    let navigation = Task { await store.selectReviewDay(yesterday) }
    await gate.waitUntilHeld()
    #expect(store.selectedReviewDate == today)
    store.dailyReviewSummaryDraft = "Before leaving today"
    core.loadDailyReviewGate = nil
    await gate.release()
    #expect(await navigation.value)

    #expect(store.selectedReviewDate == yesterday)
    #expect(store.dailyReviewSummaryDraft.isEmpty)
    #expect(try await core.loadDailyReview(date: today)?.summary == "Before leaving today")
    #expect(try await core.loadDailyReview(date: yesterday) == nil)
  }

  @Test("Repeated back commands count every day and preserve the visible draft during a slow read")
  func dayStepsUseLatestRequest() async throws {
    let core = StubCoreService(preview: try makeInMemoryCore())
    let store = AppStore(core: core)
    await store.refresh()
    let today = store.selectedReviewDate
    let target = try #require(LorvexDateFormatters.ymdUTCAddingDays(today, days: -2))
    let gate = ReviewGate()
    core.loadDailyReviewGate = { await gate.hold() }
    let first = Task { await store.stepReviewDay(by: -1) }
    await gate.waitUntilHeld()
    #expect(!ReviewsNavigationState(store: store, mode: .daily).isViewingCurrent)
    #expect(store.selectedReviewDate == today)
    store.dailyReviewSummaryDraft = "Finish this thought."
    core.loadDailyReviewGate = nil
    await store.stepReviewDay(by: -1)
    await gate.release()
    await first.value
    #expect(store.selectedReviewDate == target)
    #expect(try await core.loadDailyReview(date: today)?.summary == "Finish this thought.")
    await store.stepReviewDay(by: 3)
    #expect(store.selectedReviewDate == today)
  }

  @Test("Review shortcuts use the product day and name the previous period in the current locale")
  func datePickerUsesReviewPeriods() async throws {
    let core = try makeInMemoryCore()
    _ = try await core.setPreference(key: "timezone", value: "Pacific/Kiritimati")
    let store = AppStore(core: core)
    await store.refresh()
    let day = store.logicalTodayDateString
    for (mode, days, english, chinese) in [(ReviewMode.daily, -1, "Yesterday", "昨天"), (.weekly, -7, "Last week", "上周")]
    {
      let history = try #require(ReviewsNavigationState(store: store, mode: mode).history)
      #expect(LorvexDateFormatters.ymdUTC.string(from: history.through) == day)
      let previous = try #require(history.previousDate)
      #expect(
        LorvexDateFormatters.ymdUTC.string(from: previous) == LorvexDateFormatters.ymdUTCAddingDays(day, days: days))
      let firstOfMonth = try #require(LorvexDateFormatters.ymdUTC.date(from: "2028-03-01"))
      #expect(
        history.weekStart(endingOn: firstOfMonth).map { LorvexDateFormatters.ymdUTC.string(from: $0) }
          == (mode == .weekly ? "2028-02-24" : nil))
      #expect(history.previousLabel(locale: Locale(identifier: "en_US")) == english)
      #expect(history.previousLabel(locale: Locale(identifier: "zh_CN")) == chinese)
    }
  }

  @Test("The Review calendar marks written or rated days within its visible dates and logical today")
  func calendarFindsSparseEntries() async throws {
    let core = try makeInMemoryCore()
    let format = LorvexDateFormatters.ymdUTC
    let through = try #require(format.date(from: "2024-03-07"))
    let first = try #require(format.date(from: "2024-02-28"))
    let last = try #require(format.date(from: "2024-03-09"))
    for (day, mood, learning) in [
      ("2024-02-27", 1, nil), ("2024-02-28", nil, "Ask earlier"), ("2024-02-29", 2, nil),
      ("2024-03-01", nil, "Clear this"), ("2024-03-07", 5, nil), ("2024-03-08", 4, nil),
    ] as [(String, Int?, String?)] {
      _ = try await core.importDailyReview(
        date: day, summary: "", mood: mood, energyLevel: nil,
        wins: nil, blockers: nil, learnings: learning)
    }
    _ = try await core.importDailyReview(
      date: "2024-03-01", summary: "", mood: nil, energyLevel: nil,
      wins: nil, blockers: nil, learnings: nil)
    for mode in [ReviewMode.daily, .weekly] {
      let history = ReviewDateHistory(through: through, mode: mode)
      let dates = try await history.recordedDays(in: first...last, from: core)
      #expect(Set(dates.map(format.string(from:))) == ["2024-02-28", "2024-02-29", "2024-03-07"])
      #expect(try await history.recordedDays(in: last...last, from: core).isEmpty)
    }
  }

  @Test("A dated link opens the actual entry while the main Review window is searching")
  func datedLinkRevealsJournalEntry() async throws {
    let core = try makeInMemoryCore()
    let store = AppStore(core: core)
    await store.refresh()
    let date = try #require(LorvexDateFormatters.ymdUTCAddingDays(store.logicalTodayDateString, days: -1))
    _ = try await core.importDailyReview(
      date: date, summary: "Book club notes", mood: nil,
      energyLevel: nil, wins: nil, blockers: nil, learnings: nil)
    store.selection = .reviews
    store.mainReviewMode = .weekly
    store.searchText = "reading"
    let host = NSHostingView(rootView: WorkspaceView(store: store))
    let window = NSWindow(
      contentRect: NSRect(x: -20000, y: -20000, width: 1060, height: 570),
      styleMask: [.borderless], backing: .buffered, defer: false)
    window.contentView = host
    defer { window.contentView = nil }
    host.layoutSubtreeIfNeeded()
    #expect(note(in: host) == nil)

    let url = try #require(URL(string: "lorvex://review/\(date)"))
    await store.openDeepLink(url)
    host.layoutSubtreeIfNeeded()
    #expect(store.selectedReviewDate == date)
    #expect(store.searchText.isEmpty)
    #expect(store.mainReviewMode == .daily)
    #expect(note(in: host) == nil)
    #expect(store.dailyReview?.summary == "Book club notes")

    let blank = try #require(LorvexDateFormatters.ymdUTCAddingDays(date, days: -1))
    await store.selectReviewDay(blank)
    host.layoutSubtreeIfNeeded()
    let writer = try #require(note(in: host))
    writer.insertText("First note on this day.", replacementRange: NSRange(location: 0, length: 0))
    await store.flushDailyReviewDraftIfNeeded()
    host.layoutSubtreeIfNeeded()
    #expect(try await core.loadDailyReview(date: blank)?.summary == "First note on this day.")
    #expect(note(in: host) === writer, "Autosave must keep the writer open.")
    await store.selectReviewDay(date)
    host.layoutSubtreeIfNeeded()
    await store.selectReviewDay(blank)
    host.layoutSubtreeIfNeeded()
    #expect(note(in: host) == nil, "Reopening the saved day shows its text for reading.")
  }

  @Test("The first words on a blank day keep the writer open after they save")
  func firstWordsKeepWriting() async throws {
    let store = AppStore(core: try makeInMemoryCore())
    await store.refresh()
    let host = NSHostingView(rootView: DailyReviewForm(store: store, date: store.selectedReviewDate))
    let window = NSWindow(
      contentRect: NSRect(x: -20000, y: -20000, width: 820, height: 700),
      styleMask: [.borderless], backing: .buffered, defer: false)
    window.contentView = host
    defer { window.contentView = nil }
    host.layoutSubtreeIfNeeded()
    let writer = try #require(note(in: host))
    // The page has been on screen for a moment before anyone writes on it.
    try await Task.sleep(for: .milliseconds(120))
    writer.insertText("First note.", replacementRange: NSRange(location: 0, length: 0))
    await store.flushDailyReviewDraftIfNeeded()
    #expect(store.dailyReview?.summary == "First note.")
    host.layoutSubtreeIfNeeded()
    #expect(note(in: host) === writer)
  }

  @Test("A dated journal is readable while its task history is still loading")
  func revealBeforeDaySummary() async throws {
    let core = StubCoreService(preview: try makeInMemoryCore())
    let store = AppStore(core: core)
    await store.refresh()
    let today = store.logicalTodayDateString
    let date = try #require(LorvexDateFormatters.ymdUTCAddingDays(today, days: -1))
    _ = try await core.preview.importDailyReview(
      date: date, summary: "Journal ready", mood: nil,
      energyLevel: nil, wins: nil, blockers: nil, learnings: nil)
    store.selection = .reviews
    store.mainReviewMode = .weekly
    let gate = ReviewGate()
    core.daySummaryReadGate = { day in if day == date { await gate.hold() } }
    let url = try #require(URL(string: "lorvex://review/\(date)"))
    let opening = Task { await store.openDeepLink(url) }
    await gate.waitUntilHeld()
    #expect(store.mainReviewMode == .daily)
    #expect(store.dailyReviewSummaryDraft == "Journal ready")
    #expect(store.dayReviewEvidence?.date != date)

    store.dailyReviewSummaryDraft = "Edited while loading"
    await gate.release()
    await opening.value
    #expect(store.dayReviewEvidence?.date == date)
    #expect(store.dailyReviewSummaryDraft == "Edited while loading")
  }

  @Test(
    "A quiet day keeps the writer in its column and shows a saved rating when it arrives",
    arguments: [820, 1100])
  func emptyDayAndLateRating(width: Int) async throws {
    let core = try makeInMemoryCore()
    let store = AppStore(core: core)
    await store.refresh()
    let day = store.selectedReviewDate
    let host = NSHostingView(rootView: DailyReviewForm(store: store, date: day))
    let window = NSWindow(
      contentRect: NSRect(x: -20000, y: -20000, width: CGFloat(width), height: 700),
      styleMask: [.borderless], backing: .buffered, defer: false)
    window.contentView = host
    defer { window.contentView = nil }
    host.layoutSubtreeIfNeeded()
    let editor = try #require(note(in: host))
    let scroll = try #require(editor.enclosingScrollView)
    let frame = host.convert(scroll.bounds, from: scroll)
    #expect(frame.width < 660)
    // The writer's card starts on the page's text column in either layout.
    #expect(abs(frame.minX - ReviewPageLayout.leading - LorvexDesign.Spacing.l) < 12)
    if width != 820 {
      // Even on a quiet day, tomorrow's agenda occupies the right column.
      // The first frame must already leave space for it.
      #expect(frame.width > 540)
      #expect(host.bounds.maxX - frame.maxX > 338)
    }

    let rating = try await core.importDailyReview(
      date: day, summary: "", mood: 4,
      energyLevel: nil, wins: nil, blockers: nil, learnings: nil)
    store.adoptLoadedDailyReview(rating, readFor: day)
    host.layoutSubtreeIfNeeded()
    #expect(note(in: host) == nil)
    #expect(store.dailyReviewMood == 4)
  }

  private struct CaptureButtonAction: PrimitiveButtonStyle {
    let appeared: (@escaping () -> Void) -> Void

    func makeBody(configuration: Configuration) -> some View {
      configuration.label.onAppear { appeared { configuration.trigger() } }
    }
  }

  @Test("Edit resumes typing at the end of a saved journal field", arguments: [true, false])
  func resumeSavedEntry(hasSummary: Bool) async throws {
    let core = try makeInMemoryCore()
    let store = AppStore(core: core)
    await store.refresh()
    let day = store.selectedReviewDate
    let original = "复盘 📚"
    let saved = try await core.importDailyReview(
      date: day, summary: hasSummary ? original : "",
      mood: nil, energyLevel: nil, wins: nil, blockers: hasSummary ? nil : original, learnings: nil)
    store.adoptLoadedDailyReview(saved, readFor: day)
    // Edit is the only button on a saved day with no tasks, events or habits.
    var actions: [() -> Void] = []
    let host = NSHostingView(
      rootView: DailyReviewForm(store: store, date: day)
        .buttonStyle(CaptureButtonAction { actions.append($0) }))
    let window = NSWindow(
      contentRect: NSRect(x: -20000, y: -20000, width: 900, height: 780),
      styleMask: [.titled], backing: .buffered, defer: false)
    window.contentView = host
    defer { window.contentView = nil }
    host.layoutSubtreeIfNeeded()
    try #require(actions.count == 1)
    actions[0]()
    let prompt = hasSummary ? ReviewCalmCopy.notePrompt : ReviewCalmCopy.blockersPrompt
    for _ in 0..<30 {
      host.layoutSubtreeIfNeeded()
      if let editor = note(in: host, prompt: prompt), window.firstResponder === editor { break }
      try await Task.sleep(for: .milliseconds(10))
    }
    let editor = try #require(note(in: host, prompt: prompt))
    try #require(window.firstResponder === editor)
    #expect(editor.selectedRange() == NSRange(location: original.utf16.count, length: 0))
    window.firstResponder?.insertText(" 继续")
    await store.flushDailyReviewDraftIfNeeded()
    let updated = try #require(try await core.loadDailyReview(date: day))
    #expect((hasSummary ? updated.summary : updated.blockers) == original + " 继续")
  }

  @Test("Placing the caret protects the journal editor before the first keystroke")
  func focusBeforeTypingKeepsTheEditor() async throws {
    let core = try makeInMemoryCore()
    let store = AppStore(core: core)
    await store.refresh()
    let day = store.selectedReviewDate
    var hasFocus = false
    let host = NSHostingView(
      rootView: DailyReviewForm(
        store: store, date: day,
        onEditorFocusChange: { hasFocus = $0 }))
    let window = NSWindow(
      contentRect: NSRect(x: -20000, y: -20000, width: 900, height: 700),
      styleMask: [.titled], backing: .buffered, defer: false)
    window.contentView = host
    defer { window.contentView = nil }
    host.layoutSubtreeIfNeeded()
    let editor = try #require(note(in: host))
    #expect(window.makeFirstResponder(editor))
    for _ in 0..<20 where !hasFocus { try await Task.sleep(for: .milliseconds(10)) }
    #expect(hasFocus, "The toolbar must leave Command-arrow keys with the text view.")

    let rating = try await core.importDailyReview(
      date: day, summary: "", mood: 4,
      energyLevel: nil, wins: nil, blockers: nil, learnings: nil)
    store.adoptLoadedDailyReview(rating, readFor: day)
    host.layoutSubtreeIfNeeded()
    #expect(note(in: host) === editor)
    #expect(window.firstResponder === editor)
    #expect(store.dailyReviewMood == 4)
    #expect(window.makeFirstResponder(nil))
    for _ in 0..<20 where hasFocus { try await Task.sleep(for: .milliseconds(10)) }
    #expect(!hasFocus)
  }

  @Test("The journal opens above the fold with nine habits and keeps its editor when resized")
  func reflectionOnFirstScreen() async throws {
    let core = try makeInMemoryCore()
    for index in 1...9 {
      _ = try await core.createHabit(
        name: "Habit \(index)", cue: nil, icon: nil, color: nil,
        targetCount: 1, cadence: .daily, milestoneTarget: nil)
    }
    let suite = "DailyReviewJournal.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let store = AppStore(core: core, defaults: defaults)
    await store.refresh()
    let day = store.selectedReviewDate
    let host = NSHostingView(rootView: ReviewsWorkspaceView(store: store, mode: .constant(.daily)))
    let window = NSWindow(
      contentRect: NSRect(x: -20000, y: -20000, width: 1060, height: 570),
      styleMask: [.borderless, .resizable], backing: .buffered, defer: false)
    window.contentView = host
    defer { window.contentView = nil }
    host.layoutSubtreeIfNeeded()
    let editor = try #require(note(in: host))
    editor.insertText("One thing worth remembering.", replacementRange: NSRange(location: 0, length: 0))
    #expect(store.dailyReviewSummaryDraft == editor.string)
    let selection = NSRange(location: 4, length: 5)
    editor.setSelectedRange(selection)
    let changedElsewhere = try await core.upsertDailyReviewPreservingLinks(
      date: day, summary: "", mood: nil, energyLevel: nil, wins: "Booked the studio.",
      blockers: nil, learnings: nil)
    store.adoptLoadedDailyReview(changedElsewhere, readFor: day)
    #expect(store.dailyReviewWinsDraft == "Booked the studio.")

    for width in [1060, 700, 1060] {
      window.setContentSize(NSSize(width: width, height: 570))
      host.layoutSubtreeIfNeeded()
      try await Task.sleep(for: .milliseconds(50))
      let visibleEditor = try #require(note(in: host))
      #expect(visibleEditor === editor)
      #expect(visibleEditor.selectedRange() == selection)
      let scrollView = try #require(visibleEditor.enclosingScrollView)
      let frame = host.convert(scrollView.bounds, from: scrollView)
      #expect(frame.height >= 90)
      #expect(host.bounds.contains(frame), "Reflection is fully visible at \(width)pt.")
    }

    // Leaving before the debounce expires flushes to the old date.
    let yesterday = try #require(LorvexDateFormatters.ymdUTCAddingDays(day, days: -1))
    await store.selectReviewDay(yesterday)
    let saved = try await core.loadDailyReview(date: day)
    #expect(saved?.summary == "One thing worth remembering.")
    #expect(saved?.wins == "Booked the studio.")
    #expect(store.dailyReviewSummaryDraft.isEmpty)
    #expect(try await core.loadDailyReview(date: yesterday) == nil)

    host.layoutSubtreeIfNeeded()
    #expect(note(in: host) != nil, "An unwritten day opens ready to write.")
    await store.selectReviewDay(day)
    host.layoutSubtreeIfNeeded()
    #expect(store.dailyReview?.summary == "One thing worth remembering.")
    #expect(note(in: host) == nil, "Reopening today shows the saved reflection for reading.")
  }
}

@Test("A dated entry can consist of a single field or a rating")
func journalContentIncludesSparseEntries() {
  let blank = DailyReviewEntry(
    date: "2026-09-19", summary: " \n", mood: nil, energyLevel: nil,
    wins: nil, blockers: "  ", learnings: nil, timezone: nil, updatedAt: nil,
    linkedTaskIDs: [], linkedListIDs: [])
  #expect(!blank.hasJournalContent)
  for field in [\DailyReviewEntry.wins, \.blockers, \.learnings] {
    var entry = blank
    entry[keyPath: field] = "先定议程"
    #expect(entry.hasJournalContent)
  }
  var summaryOnly = blank
  summaryOnly.summary = "One thought."
  #expect(summaryOnly.hasJournalContent)
  for field in [\DailyReviewEntry.mood, \.energyLevel] {
    var entry = blank
    entry[keyPath: field] = 3
    #expect(entry.hasJournalContent)
  }
}
