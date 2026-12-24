import LorvexCore
import Observation
import SwiftUI

/// The state behind the ⌘K palette: the typed line, the rows it finds, and the
/// row Return runs.
///
/// The rows for a line appear all at once, when the search for it answers, so
/// the panel changes size at most once for a keystroke. While a search is still
/// on its way after ``lateSearch``, the earlier line's rows that match stay up.
/// Return waits for the search, since its answer decides which row leads.
@MainActor
@Observable
final class CommandPaletteModel {
  /// The rows shown, and the line they answer.
  struct Shown: Equatable {
    var line = ""
    var groups: [CommandPaletteGroup] = []
    var rows: [CommandPaletteResult] = []

    /// The New Task rows while matches lead. They stay in view under the list
    /// instead of scrolling with it.
    var pinned: CommandPaletteGroup? {
      guard groups.count > 1, let last = groups.last, last.isNewTask else { return nil }
      return last
    }
    var listed: ArraySlice<CommandPaletteGroup> { pinned == nil ? groups[...] : groups.dropLast() }
    /// Whether the listed rows are past the limit at the least they can take.
    var overflows: Bool {
      listed.lazy.flatMap(\.results).reduce(0) {
        $0 + ($1.hasDetail ? CommandPaletteMetrics.detailRowMinHeight : CommandPaletteMetrics.rowMinHeight)
      } > CommandPaletteMetrics.listLimit
    }
  }

  var query: String {
    didSet {
      guard query != oldValue else { return }
      search()
    }
  }
  private(set) var shown = Shown()
  private(set) var highlightedIndex = 0
  /// Raised by each keyboard move, so the list scrolls to the highlighted row
  /// for the keyboard alone and never under a moving pointer.
  private(set) var keyboardMoves = 0
  /// A failed search surfaces inside the palette. The shared error alert lives
  /// on the main window behind this sheet and cannot present over it.
  private(set) var searchError: String?
  /// Only show progress when the provisional rows appear. Normal searches
  /// finish before this and leave the magnifying glass in place.
  private(set) var showsProgress = false
  @ObservationIgnored private var finished = false

  @ObservationIgnored var close: @MainActor () -> Void = {}
  @ObservationIgnored var openWindow: @MainActor (LorvexWindowID) -> Void = { _ in }

  /// How many matching events the palette reads. It lists the first few from
  /// today on (``CommandPaletteResults/eventResultLimit``), so the read has to
  /// reach past the past events that match as well.
  private static let eventSearchLimit = 50
  private static let lateSearch = Duration.milliseconds(120)

  private let store: AppStore
  private let core: any LorvexCoreServicing
  @ObservationIgnored private var tasks: [LorvexTask] = []
  @ObservationIgnored private var events: [CalendarTimelineEvent] = []
  @ObservationIgnored private(set) var searching: Task<Void, Never>?
  @ObservationIgnored private var runsWhenFound = false
  @ObservationIgnored private var pointer: CGPoint?

  private var line: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }

  /// `query` opens the palette already filtered, once ``start()`` runs.
  init(store: AppStore, query: String = "") {
    self.store = store
    self.core = store.core
    self.query = query
    if line.isEmpty { show("") }
  }

  func start() {
    if shown.rows.isEmpty { search() }
  }

  // MARK: - Finding

  /// Reads the tasks and events for the line on every keystroke: two indexed
  /// queries are quick enough that the palette needs no typing pause. A newer
  /// keystroke cancels this run without awaiting it, so a cancelled run drops
  /// its reply rather than replace the newer line's rows.
  private func search() {
    guard !finished else { return }
    stopSearch()
    let line = line
    guard !line.isEmpty else {
      tasks = []
      events = []
      searchError = nil
      show(line)
      return
    }
    // The app can toggle the sheet off before SwiftUI delivers onDisappear.
    let wasPresented = store.showCommandPalette
    searching = Task {
      let late = Task {
        try? await Task.sleep(for: Self.lateSearch)
        // A read that is under way ignores its cancellation, so a line typed
        // over can still be waiting here.
        guard !Task.isCancelled, !finished, line == self.line else { return }
        showsProgress = true
        // The rows check the tasks against the line themselves.
        events = events.filter { LorvexCatalogSearch.matches(line, fields: [$0.title, $0.location, $0.notes]) }
        show(line)
      }
      defer { late.cancel() }
      do {
        async let foundTasks = core.searchTasks(
          query: line, status: "all", limit: CommandPaletteResults.taskResultLimit, offset: 0)
        async let foundEvents = core.searchCalendarEvents(
          query: line, from: nil, to: nil, limit: Self.eventSearchLimit)
        let (found, days) = try await (foundTasks, foundEvents)
        guard !Task.isCancelled else { return }
        tasks = found.tasks
        events = days
        searchError = nil
      } catch {
        guard !Task.isCancelled else { return }
        let message = await store.userFacingBannerMessage(
          for: error, source: "macos.ui.command_palette.search_failed")
        guard !Task.isCancelled else { return }
        tasks = []
        events = []
        searchError = message
        // What the line would have found is unknown, so nothing runs unseen.
        runsWhenFound = false
      }
      searching = nil
      showsProgress = false
      show(line)
      if wasPresented && !store.showCommandPalette {
        finish()
      } else if runsWhenFound {
        runHighlighted()
      }
    }
  }

  private func show(_ line: String) {
    let groups = CommandPaletteResults.groups(
      query: line, tasks: tasks, lists: store.orderedLists + store.orderedArchivedLists,
      habits: store.orderedHabits, events: events, todayKey: store.logicalTodayDateString,
      now: LorvexPreviewClock.now(in: .current), timeZone: store.logicalTimeZone,
      capturePreview: { store.quickAddPreview($0) })
    let next = Shown(line: line, groups: groups, rows: CommandPaletteResults.flatResults(groups))
    // A late search answers a line whose first rows are already up. Keep the
    // row the person moved to; an untouched highlight stays on the first row.
    let moved = shown.line == line && highlightedIndex > 0 ? highlighted?.id : nil
    let index = moved.flatMap { id in next.rows.firstIndex { $0.id == id } } ?? 0
    if highlightedIndex != index { highlightedIndex = index }
    if shown != next { shown = next }
  }

  private func stopSearch() {
    searching?.cancel()
    searching = nil
    runsWhenFound = false
    showsProgress = false
  }

  /// A sheet can also disappear via the app's Command-K toggle. Retire
  /// the pending Return even when the palette didn't initiate dismissal.
  func finish() {
    finished = true
    stopSearch()
  }

  func cancel() {
    guard !finished else { return }
    finish()
    close()
  }

  // MARK: - Choosing

  /// Whether the rows shown are the search's own answer to the typed line.
  var isSettled: Bool { searching == nil && shown.line == line }

  var highlightedID: CommandPaletteResult.ID? { highlighted?.id }

  private var highlighted: CommandPaletteResult? {
    shown.rows.indices.contains(highlightedIndex) ? shown.rows[highlightedIndex] : nil
  }

  /// Moves the highlight one row on or back, around the ends: one step up from
  /// the first match is New Task.
  func moveHighlight(_ delta: Int) {
    let count = shown.rows.count
    guard count > 0 else { return }
    highlightedIndex = (highlightedIndex + delta + count) % count
    keyboardMoves += 1
    if let highlighted { AccessibilityNotification.Announcement(highlighted.localizedTitle).post() }
  }

  /// Moves the highlight to the row under a pointer that moved. Rows also slide
  /// under a pointer at rest, as results change or the list scrolls, and those
  /// must not take the highlight away from the row Return is about to run.
  func pointer(at point: CGPoint, over index: Int) {
    defer { pointer = point }
    guard let pointer, pointer != point, highlightedIndex != index else { return }
    highlightedIndex = index
  }

  func runHighlighted() {
    guard searching == nil else {
      runsWhenFound = true
      return
    }
    if let highlighted { run(highlighted) }
  }

  /// Command-Return captures without awaiting task or event matches.
  func createTask() {
    run(.createTask(line: line, preview: .empty))
  }

  /// A row can still show the previous keystroke. Both capture actions
  /// take their text from the field at the instant of the choice.
  func run(_ result: CommandPaletteResult) {
    guard !finished else { return }
    let line = line
    switch result {
    case .createTask, .createOriginalTitle:
      guard !line.isEmpty else { return }
    default: break
    }

    // A click or Command-Return supersedes a Return awaiting its search.
    // Finish before dispatch, including before the sheet animates away.
    finish()
    switch result {
    case .navigate(let selection):
      store.navigateToWorkspace(selection)
    case .openWindow(let window):
      openWindow(window)
    case .openTask(let task, _, _, _, _):
      if let load = store.applyRouteNavigation(.task(task.id)) {
        Task { await load() }
      }
    case .openList(let id, _, _, _):
      Task { await store.openTaskListScopeAfterReading(id) }
    case .openHabit(let id, _, _, _, _):
      store.applyRouteNavigation(.habit(id))
    case .openEvent(let event, _):
      store.showEventInCalendar(event, onDayKey: event.startDate)
    case .createOriginalTitle:
      Task { await store.captureLine(line, keepOriginalTitle: true) }
    case .createTask:
      Task { await store.captureLine(line) }
    case .action(let command):
      command.perform(in: store)
    }
    close()
  }
}
