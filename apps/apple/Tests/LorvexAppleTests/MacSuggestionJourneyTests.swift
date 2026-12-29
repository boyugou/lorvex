import AppKit
import LorvexCore
import SwiftUI
import Testing
@testable import LorvexApple

@MainActor
struct MacSuggestionJourneyTests {
  private func sample() async throws -> AppStore {
    let core = try makeInMemoryCore()
    _ = try await core.proposeTaskForMcp(
      draft: .init(
        title: "Prepare the weekly studio brief", estimatedMinutes: 25,
        dueDate: LorvexDateFormatters.utcMidnight(ofDayKey: "2038-01-06"),
        recurrence: .init(freq: .weekly, byDay: ["WE"])),
      checklist: ["Choose three highlights", "Include a link to the prototype"],
      reason: "A short brief on Wednesday gives everyone time to read it before the studio meeting.",
      reference: "sample-brief")
    _ = try await core.proposeTaskForMcp(
      draft: .init(title: "Collect the print samples"),
      reason: "The printer confirmed the proofs are ready for pickup.", reference: "sample-proofs")
    let store = AppStore(core: core)
    await store.refresh()
    #expect(store.today.suggestions.count == 2)
    return store
  }

  @Test("A narrow suggestion moves the first task below its label instead of hiding it")
  func suggestionPreview() async throws {
    let store = try await sample()
    let card = try #require(store.today.suggestions.first { $0.proposal?.draft.recurrence != nil })
    let preview = LorvexSuggestionPreview(
      label: "Assistant suggestions", count: 2, first: card, deadlineLabel: "Update Due Date")
    func size(_ width: CGFloat) throws -> CGSize {
      let renderer = ImageRenderer(content: preview)
      renderer.proposedSize = .init(width: width, height: nil)
      return try #require(renderer.nsImage).size
    }
    let narrow = try size(230)
    let wide = try size(720)
    #expect(narrow.width <= 230)
    #expect(narrow.height > wide.height)
  }

  @Test("Dismissing a batch preserves a newer suggestion and never applies a deadline")
  func dismissExactVersions() async throws {
    let core = try makeInMemoryCore()
    let task = try await core.createTask(title: "File the studio report", notes: "")
    _ = try await core.proposeDeadlineForMcp(
      taskID: task.id, expected: nil, proposed: "2038-01-06",
      reason: "Office closes early", reference: "report")
    let receipt = try await core.proposeTaskForMcp(
      draft: .init(title: "Reserve the room"),
      reason: "Workshop on Wednesday", reference: "room")
    let token = try #require(receipt)
    _ = try await core.proposeTaskForMcp(
      draft: .init(title: "Check the seating chart"),
      reason: "The headcount changed", reference: "seating")
    let store = AppStore(core: core)
    await store.refresh()
    let original = store.today.suggestions
    try #require(original.count == 3)
    let old = try #require(original.first { $0.title == "Reserve the room" })
    _ = try await core.proposeTaskForMcp(
      draft: .init(title: old.title, estimatedMinutes: 30),
      reason: "The date changed", reference: "room", replacing: token)
    let ids = Set(original.map(\.id))
    #expect(await store.dismissTaskSuggestions(ids: ids))
    let current = try #require(store.today.suggestions.first)
    #expect(current.reviewID == old.reviewID && current.id != old.id)
    #expect(current.proposal?.draft.estimatedMinutes == 30)
    #expect(store.today.suggestions.count == 1)
    #expect(await store.dismissTaskSuggestions(ids: ids))
    let saved = try await core.loadToday()
    #expect(saved.suggestions == [current])
    let unchanged = try await core.loadTask(id: task.id)
    #expect(unchanged.dueDate == nil)
  }

  @Test("An edited weekly offer leads to its own task and leaves the other offer alone")
  func editedOffer() async throws {
    let store = try await sample()
    store.selection = .today
    let card = try #require(store.today.suggestions.first { $0.proposal?.draft.recurrence != nil })
    var proposal = try #require(card.proposal)
    proposal.draft.title = "Send the weekly studio notes"
    proposal.draft.estimatedMinutes = 40
    let initial = store.selectedTaskID
    let result = await store.resolveTaskSuggestion(id: card.id, decision: .edited(proposal))
    guard case .added(let task) = result else {
      Issue.record("Missing the committed task")
      return
    }
    #expect(task.title == proposal.draft.title)
    #expect(task.recurrence != nil)
    #expect(store.selectedTaskID == initial)
    #expect(!store.today.tasks.contains { $0.id == task.id })
    let saved = try await store.core.loadTask(id: task.id)
    #expect(saved.title == proposal.draft.title)
    #expect(saved.estimatedMinutes == 40)
    #expect(saved.plannedTime == nil)
    #expect(saved.checklistItems.count == 2)
    let other = try #require(store.today.suggestions.first)
    #expect(other.reviewID != card.reviewID)
    guard case .resolved = await store.resolveTaskSuggestion(id: other.id, decision: .dismiss) else {
      Issue.record("Dismissal should finish without announcing a new task")
      return
    }
    #expect(store.today.suggestions.isEmpty)
    guard case .stale = await store.resolveTaskSuggestion(id: card.id, decision: .accept) else {
      Issue.record("A repeated decision should not announce another save")
      return
    }
  }

  @Test("A deadline suggestion updates an existing task without producing an add receipt")
  func deadline() async throws {
    let core = try makeInMemoryCore()
    let task = try await core.createTask(title: "Reserve the studio", notes: "")
    _ = try await core.proposeDeadlineForMcp(
      taskID: task.id, expected: nil, proposed: "2038-01-08",
      reason: "Bookings close on Friday.", reference: "studio")
    let store = AppStore(core: core)
    await store.refresh()
    let card = try #require(store.today.suggestions.first)
    guard case .resolved = await store.resolveTaskSuggestion(id: card.id, decision: .applyDeadline) else {
      Issue.record("A deadline change should not look like a new task")
      return
    }
    let saved = try await core.loadTask(id: task.id)
    #expect(saved.dueDate == LorvexDateFormatters.utcMidnight(ofDayKey: "2038-01-08"))
  }

  private func click(_ point: CGPoint, in panel: NSPanel) throws {
    for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
      let event = try #require(
        NSEvent.mouseEvent(
          with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
          windowNumber: panel.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1))
      panel.sendEvent(event)
    }
  }

  @Test(.enabled(if: ProcessInfo.processInfo.environment["LORVEX_REVIEW_CAPTURES"] != nil))
  func undoLastDismissal() async throws {
    let store = try await sample()
    let card = try #require(store.today.suggestions.first { $0.proposal?.draft.recurrence == nil })
    let other = try #require(store.today.suggestions.first { $0.id != card.id })
    _ = await store.resolveTaskSuggestion(id: other.id, decision: .dismiss)
    let session = SuggestionReviewSession()
    session.begin()
    let host = NSHostingView(rootView: DelayedReview(store: store, session: session))
    let panel = SuggestionTestPanel(
      contentRect: NSRect(origin: CGPoint(x: -19000, y: -19000), size: host.fittingSize),
      styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    panel.contentView = host
    panel.orderBack(nil)
    defer { panel.orderOut(nil); panel.contentView = nil }

    // As in acceptFromReview, drive the rendered panel directly. No system
    // accessibility permission or global pointer input is required.
    func settle() async throws -> CGFloat {
      try await Task.sleep(for: .milliseconds(240))
      panel.setContentSize(host.fittingSize)
      host.layoutSubtreeIfNeeded()
      return host.bounds.height
    }
    func press(trailing: CGFloat, top: CGFloat) throws {
      let x = host.userInterfaceLayoutDirection == .rightToLeft ? trailing : host.bounds.width - trailing
      try click(CGPoint(x: x, y: host.bounds.height - top), in: panel)
    }
    let expanded = try await settle()
    try press(trailing: 155, top: 92)
    let marked = try await settle()
    try #require(marked < expanded - 20)
    try press(trailing: 78, top: 85)
    #expect(abs(try await settle() - expanded) <= 1)
    try press(trailing: 155, top: 92)
    try #require(abs(try await settle() - marked) <= 1)
    try press(trailing: 172, top: 28)
    #expect(abs(try await settle() - expanded) <= 1)
    try press(trailing: 155, top: 92)
    try #require(abs(try await settle() - marked) <= 1)
    let before = try await store.core.loadToday()
    #expect(before.suggestions == [card])
    try press(trailing: 78, top: 28)
    for _ in 0..<80 {
      if store.today.suggestions.isEmpty { break }
      try await Task.sleep(for: .milliseconds(20))
    }
    #expect(store.today.suggestions.isEmpty)
    let after = try await store.core.loadToday()
    #expect(after.suggestions.isEmpty)
    #expect(session.added.isEmpty)
  }

  @Test(.enabled(if: ProcessInfo.processInfo.environment["LORVEX_REVIEW_CAPTURES"] != nil))
  func acceptFromReview() async throws {
    let store = try await sample()
    let card = try #require(store.today.suggestions.first { $0.proposal?.draft.recurrence == nil })
    let other = try #require(store.today.suggestions.first { $0.id != card.id })
    _ = await store.resolveTaskSuggestion(id: other.id, decision: .dismiss)
    try #require(store.today.suggestions.count == 1)
    let session = SuggestionReviewSession()
    session.begin()
    let host = NSHostingView(rootView: DelayedReview(store: store, session: session))
    let panel = SuggestionTestPanel(
      contentRect: NSRect(origin: CGPoint(x: -19000, y: -19000), size: host.fittingSize),
      styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    panel.contentView = host
    panel.orderBack(nil)
    defer { panel.orderOut(nil); panel.contentView = nil }
    try await Task.sleep(for: .milliseconds(280))
    let start = host.fittingSize
    #expect(start.height < 280)
    // Hit Add at the trailing edge of the first row, using the
    // offscreen window's own coordinates. No global input or AX access.
    let x = host.userInterfaceLayoutDirection == .rightToLeft ? 72.0 : start.width - 72
    try click(CGPoint(x: x, y: start.height - 91), in: panel)
    for _ in 0..<100 {
      if store.today.suggestions.isEmpty { break }
      try await Task.sleep(for: .milliseconds(20))
    }
    try #require(store.today.suggestions.isEmpty)
    try await Task.sleep(for: .milliseconds(320))
    #expect(session.added.isEmpty)
    #expect(abs(start.height - host.fittingSize.height) <= 1)
    for _ in 0..<100 {
      if !session.added.isEmpty { break }
      try await Task.sleep(for: .milliseconds(20))
    }
    #expect(session.added.map(\.title) == [card.title])
  }

  @Test(.enabled(if: ProcessInfo.processInfo.environment["LORVEX_REVIEW_CAPTURES"] != nil))
  func openFromWorkspace() async throws {
    let store = try await sample()
    store.selection = .tasks
    let session = SuggestionReviewSession()
    session.begin()
    for card in store.today.suggestions {
      let result = await store.resolveTaskSuggestion(id: card.id, decision: .accept)
      guard case .added(let task) = result else {
        Issue.record("Missing receipt")
        return
      }
      session.record(task)
    }
    session.presented = false
    let task = try #require(session.added.first)
    #expect(session.added.count == 2)
    _ = try await store.core.updateTask(
      id: task.id, title: "Updated after review", notes: "",
      priority: .p2, estimatedMinutes: nil, plannedDate: nil, tags: [], dependsOn: [])
    let host = NSHostingView(rootView: TaskSuggestionsEntry(store: store, session: session).frame(width: 420))
    let panel = SuggestionTestPanel(
      contentRect: NSRect(x: -19000, y: -19000, width: 420, height: 72),
      styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    panel.contentView = host
    panel.orderBack(nil)
    defer { panel.orderOut(nil); panel.contentView = nil }
    try await Task.sleep(for: .milliseconds(300))
    let point = host.convert(CGPoint(x: host.bounds.midX, y: host.bounds.midY), to: nil)
    try click(point, in: panel)
    for _ in 0..<80 {
      if store.selectedTaskID == task.id { break }
      try await Task.sleep(for: .milliseconds(20))
    }
    #expect(store.selectedTask?.id == task.id)
    #expect(store.selectedTask?.title == "Updated after review")
    #expect(store.isMainInspectorOpen)
    #expect(store.selection == .tasks)
    #expect(session.added.isEmpty)
  }

  @Test(.enabled(if: ProcessInfo.processInfo.environment["LORVEX_REVIEW_CAPTURES"] != nil))
  func review() async throws {
    let store = try await sample()
    let session = SuggestionReviewSession()
    let view = TaskSuggestionsReview(
      cards: store.today.suggestions, lists: store.orderedLists,
      day: store.today.logicalDay, timezone: store.today.timezone, session: session,
      commitDismissals: store.dismissTaskSuggestions, resolve: store.resolveTaskSuggestion)
    try await capture(view.suggestionSheetSize(), name: "offers")
    for count in 1...2 {
      let marked = TaskSuggestionsReview(
        cards: store.today.suggestions, lists: store.orderedLists,
        day: store.today.logicalDay, timezone: store.today.timezone, session: session,
        commitDismissals: store.dismissTaskSuggestions, resolve: store.resolveTaskSuggestion,
        marked: Set(store.today.suggestions.prefix(count).map(\.id)))
      try await capture(marked.suggestionSheetSize(), name: "marked-\(count)")
    }
    let card = try #require(store.today.suggestions.first { $0.proposal?.draft.recurrence != nil })
    let proposal = try #require(card.proposal)
    let edit = SuggestionDraftEdit(version: card.id, original: proposal, value: proposal)
    let editor = TaskSuggestionsReview(
      cards: store.today.suggestions, lists: store.orderedLists,
      day: store.today.logicalDay, timezone: store.today.timezone, session: session,
      commitDismissals: store.dismissTaskSuggestions, resolve: store.resolveTaskSuggestion, edits: [card.reviewID: edit]
    )
    try await capture(editor.suggestionSheetSize(), name: "editor")
    var moved = proposal
    moved.draft.plannedDate = moved.draft.dueDate
    moved.draft.plannedTime = 900..<925
    moved.draft.estimatedMinutes = 40
    moved.reminders = [try #require(TaskReminderDateTime.instant(from: "2025-01-08T13:45:00Z"))]
    let changed = SuggestionDraftEdit(version: card.id, original: proposal, value: moved)
    let reminder = TaskSuggestionsReview(
      cards: [card], lists: store.orderedLists,
      day: store.today.logicalDay, timezone: "UTC", session: session,
      commitDismissals: store.dismissTaskSuggestions, resolve: store.resolveTaskSuggestion,
      edits: [card.reviewID: changed])
    try await capture(reminder.suggestionSheetSize(), name: "reminder")
    let task = try await store.core.createTask(title: "Book the studio", notes: "")
    session.record(task)
    try await capture(view.suggestionSheetSize(), name: "accepted")
    session.record(
      try await store.core.createTask(
        title: "Pick up the hand-bound prototypes and deliver them to the studio", notes: ""))
    let receipt = SuggestionReceipt(
      tasks: session.added, lists: store.orderedLists, open: { _ in }, close: session.clear)
    try await capture(receipt.frame(width: 310).padding(12), name: "compact")
  }

  private func capture(_ view: some View, name: String) async throws {
    let path = try #require(ProcessInfo.processInfo.environment["LORVEX_REVIEW_CAPTURES"])
    let directory = URL(fileURLWithPath: path, isDirectory: true)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    for dark in [false, true] {
      let content = view.background(Color(nsColor: .windowBackgroundColor))
        .environment(\.colorScheme, dark ? .dark : .light)
      let host = NSHostingView(rootView: content)
      #expect(host.fittingSize.height <= 521)
      if name == "offers" { #expect(host.fittingSize.height < 500) }
      if name == "editor" { #expect(host.fittingSize.height >= 515) }
      let panel = NSPanel(
        contentRect: NSRect(origin: CGPoint(x: -19000, y: -19000), size: host.fittingSize),
        styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
      panel.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
      panel.contentView = host
      panel.orderBack(nil)
      defer { panel.orderOut(nil); panel.contentView = nil }
      try await Task.sleep(for: .milliseconds(220))
      host.layoutSubtreeIfNeeded()
      let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
      host.cacheDisplay(in: host.bounds, to: bitmap)
      let data = try #require(bitmap.representation(using: .png, properties: [:]))
      try data.write(to: directory.appendingPathComponent(name + (dark ? "-dark.png" : "-light.png")))
    }
  }
}

@MainActor
private final class SuggestionTestPanel: NSPanel {
  override var isKeyWindow: Bool { true }
  override var canBecomeKey: Bool { true }
}

private struct DelayedReview: View {
  let store: AppStore
  let session: SuggestionReviewSession

  var body: some View {
    TaskSuggestionsReview(
      cards: store.today.suggestions, lists: store.orderedLists,
      day: store.today.logicalDay, timezone: store.today.timezone, session: session,
      commitDismissals: store.dismissTaskSuggestions
    ) { id, decision in
      let outcome = await store.resolveTaskSuggestion(id: id, decision: decision)
      try? await Task.sleep(for: .milliseconds(700))
      return outcome
    }
    .suggestionSheetSize()
  }
}
