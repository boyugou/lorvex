import Foundation
import LorvexCore

/// A single actionable row in the command palette. The view switches on the
/// case to perform the action against `AppStore`; the action is never captured
/// here so result building stays a pure, testable transformation.
enum CommandPaletteResult: Identifiable, Equatable {
  /// Switch the sidebar to a workspace destination.
  case navigate(SidebarSelection)
  /// Select an existing task and jump to it in the Tasks workspace.
  ///
  /// `subtitle` is the dimmed line under the title
  /// (``CommandPaletteResults/taskSubtitle(_:listNames:now:timeZone:)``);
  /// `nil` when the task has nothing worth surfacing. `isDone` marks a
  /// completed or cancelled task, whose row leads with a check instead of an
  /// empty circle. `excerpt` quotes where the query matched when the title does
  /// not show it (``LorvexTask/searchMatch(for:visibleTagCount:)``); the row
  /// shows no tags, so a tag match is quoted too.
  case openTask(
    id: LorvexTask.ID, title: String, subtitle: String?, isDone: Bool = false,
    excerpt: LorvexTaskSearchMatch? = nil)
  /// Open a list in the Tasks workspace, as its sidebar row does. `icon` and
  /// `colorHex` are the list's own, so the row wears the sidebar's icon.
  case openList(id: LorvexList.ID, name: String, icon: String?, colorHex: String?)
  /// Open a habit in the Habits workspace with its detail in the inspector.
  /// `icon` and `colorHex` are the habit's own, so the row wears its symbol and
  /// color; `cue` is the habit's "when" line, the dimmed line under the name,
  /// `nil` when it has none.
  case openHabit(id: LorvexHabit.ID, name: String, icon: String?, colorHex: String?, cue: String?)
  /// Open a calendar event on the day it starts in the Calendar workspace, with
  /// its detail in the inspector. `subtitle` is the dimmed line under the title
  /// (``CommandPaletteResults/eventSubtitle(_:todayKey:)``): the day and the time.
  case openEvent(event: CalendarTimelineEvent, subtitle: String)
  /// Capture a new task from the current query text. `line` is the typed text
  /// the capture reads; `preview` is what the capture will create from it (the
  /// title left once its details are read out, and the details as words), empty
  /// when the line is a plain title.
  case createTask(line: String, preview: LorvexCapturePreview)
  case createOriginalTitle(String)
  /// Run a global app command (refresh, new task window, …).
  case action(AppCommand)

  var id: String {
    switch self {
    case .navigate(let selection): "navigate.\(selection.rawValue)"
    case .openTask(let id, _, _, _, _): "task.\(id)"
    case .openList(let id, _, _, _): "list.\(id)"
    case .openHabit(let id, _, _, _, _): "habit.\(id)"
    case .openEvent(let event, _): "event.\(event.id)"
    case .createTask: "create"
    case .createOriginalTitle: "createOriginalTitle"
    case .action(let command): "action.\(command.id)"
    }
  }

  /// Localized row title shown in the palette UI, resolved at the view boundary.
  var localizedTitle: String {
    switch self {
    case .navigate(let selection):
      return String(
        format: String(
          localized: "command_palette.result.go_to",
          defaultValue: "Go to %@",
          table: "Localizable",
          bundle: LorvexL10n.bundle
        ),
        String(localized: selection.macOSLocalizedTitle))
    case .openTask(_, let title, _, _, _):
      return title
    case .openList(_, let name, _, _):
      return name
    case .openHabit(_, let name, _, _, _):
      return name
    case .openEvent(let event, _):
      return event.title
    case .createTask(let line, let preview):
      return String(
        format: String(
          localized: "command_palette.result.create_task",
          defaultValue: "Create task “%@”",
          table: "Localizable",
          bundle: LorvexL10n.bundle
        ),
        preview.words.isEmpty ? LorvexCaptureParser.singleLine(line) : preview.title)
    case .createOriginalTitle:
      return LorvexCaptureTitleToggle.title
    case .action(let command):
      return command.title
    }
  }

  /// SF Symbol shown beside the row.
  var systemImage: String {
    switch self {
    case .navigate(let selection): selection.systemImage
    case .openTask(_, _, _, let isDone, _): isDone ? "checkmark.circle" : "circle"
    case .openList: "folder"
    case .openHabit: "repeat.circle"
    case .openEvent: "calendar"
    case .createTask: "plus.circle"
    case .createOriginalTitle: "textformat"
    case .action(let command): command.systemImage
    }
  }
}

/// A titled group of command-palette results (Navigation, Tasks, …).
struct CommandPaletteGroup: Identifiable, Equatable {
  let title: String
  let results: [CommandPaletteResult]
  var id: String { title }

  var localizedTitle: String {
    switch title {
    case "New Task":
      String(
        localized: "app.commands.new_task",
        defaultValue: "New Task",
        table: "Localizable",
        bundle: LorvexL10n.bundle
      )
    case "Navigation":
      String(
        localized: "command_palette.group.navigation",
        defaultValue: "Navigation",
        table: "Localizable",
        bundle: LorvexL10n.bundle
      )
    case "Lists":
      String(
        localized: "command_palette.group.lists", defaultValue: "Lists", table: "Localizable", bundle: LorvexL10n.bundle
      )
    case "Tasks":
      String(
        localized: "command_palette.group.tasks", defaultValue: "Tasks", table: "Localizable", bundle: LorvexL10n.bundle
      )
    case "Habits":
      String(localized: SidebarSelection.habits.macOSLocalizedTitle)
    case "Events":
      String(
        localized: "command_palette.group.events", defaultValue: "Events", table: "Localizable",
        bundle: LorvexL10n.bundle)
    case "Actions":
      String(
        localized: "command_palette.group.actions", defaultValue: "Actions", table: "Localizable",
        bundle: LorvexL10n.bundle)
    default:
      title
    }
  }
}

/// Pure result-building for the command palette. Given the typed query, the
/// current task pool, and the lists, produces the grouped, ordered result list
/// the palette renders. No view, store, or actor state — every input is passed
/// in so the transformation is unit-testable in isolation.
enum CommandPaletteResults {
  /// Maximum number of task matches surfaced, keeping the palette scannable.
  static let taskResultLimit = 8

  /// Maximum number of habit matches surfaced.
  static let habitResultLimit = 3

  /// Maximum number of event matches surfaced. The Calendar's own search lists
  /// the rest.
  static let eventResultLimit = 5

  /// Builds grouped results for `rawQuery` against `tasks`, `lists`, `habits`,
  /// and `events`. `lists` may include archived lists: they name the tasks they
  /// hold, but only active lists are offered as places to open. `habits` are
  /// the active habits; a habit matches by name or cue. `events` are
  /// the calendar events the query found; the palette lists up to
  /// ``eventResultLimit`` of them, those from `todayKey` on first, earliest
  /// first, then earlier ones, most recent first, as the Calendar's search
  /// does. `now` dates the task rows' relative due labels.
  ///
  /// - Empty query: shows every navigation destination plus the global actions,
  ///   so the palette doubles as a launcher with nothing typed.
  /// - Non-empty query: navigation destinations and lists whose name contains
  ///   the query, up to ``taskResultLimit`` tasks matching via
  ///   `LorvexTask.matchesSearch`, up to ``habitResultLimit`` habits, up to
  ///   ``eventResultLimit`` calendar events, matching global actions, and a
  ///   "New Task" group that captures the query as a task.
  ///
  /// The first row is what Return does, so it follows the query's intent. A
  /// query that begins a destination's or a list's name, or one of its words,
  /// is a jump, and those groups lead; any other query leads with capture.
  /// Task, habit, and event matches never lead, so capturing a title an
  /// existing task or habit shares still creates the new task. A task's due day is counted from the day
  /// `now` falls on in `timeZone`, the product time zone. `capturePreview`
  /// reads the query as a capture line, so the "New Task" row names the task
  /// the line will create and the details it carries.
  static func groups(
    query rawQuery: String,
    tasks: [LorvexTask],
    lists: [LorvexList] = [],
    habits: [LorvexHabit] = [],
    events: [CalendarTimelineEvent] = [],
    todayKey: String = LorvexDateFormatters.ymdUTC.string(from: Date()),
    now: Date = Date(),
    timeZone: TimeZone = .current,
    destinations: [SidebarSelection] = SidebarSelection.mainNavigationItems,
    actions: [AppCommand] = AppCommand.allCases,
    capturePreview: (String) -> LorvexCapturePreview = { _ in .empty }
  ) -> [CommandPaletteGroup] {
    let query = rawQuery.trimmingCharacters(in: .whitespacesAndNewlines)
    let matchedDestinations =
      query.isEmpty
      ? destinations
      : destinations.filter { names(of: $0).contains { $0.containsSearchTerm(query) } }
    let matchedLists =
      query.isEmpty
      ? []
      : lists.filter { !$0.isArchived && $0.displayName.containsSearchTerm(query) }

    var jumps: [CommandPaletteGroup] = []
    if !matchedDestinations.isEmpty {
      jumps.append(
        CommandPaletteGroup(title: "Navigation", results: matchedDestinations.map { .navigate($0) }))
    }
    if !matchedLists.isEmpty {
      jumps.append(
        CommandPaletteGroup(
          title: "Lists",
          results: matchedLists.map {
            .openList(id: $0.id, name: $0.displayName, icon: $0.icon, colorHex: $0.color)
          }))
    }

    var groups: [CommandPaletteGroup] = []
    if query.isEmpty {
      groups = jumps
    } else {
      let preview = capturePreview(query)
      var choices: [CommandPaletteResult] = [.createTask(line: query, preview: preview)]
      if !preview.words.isEmpty { choices.append(.createOriginalTitle(query)) }
      let capture = CommandPaletteGroup(title: "New Task", results: choices)
      let isJump =
        matchedDestinations.contains { names(of: $0).contains { beginsNameOrWord($0, query: query) } }
        || matchedLists.contains { beginsNameOrWord($0.displayName, query: query) }
      groups = isJump ? jumps + [capture] : [capture] + jumps

      let listNames = Dictionary(
        lists.map { ($0.id, $0.displayName) }, uniquingKeysWith: { first, _ in first })
      let taskResults =
        tasks
        .filter { $0.matchesSearch(query) }
        .prefix(taskResultLimit)
        .map {
          CommandPaletteResult.openTask(
            id: $0.id, title: $0.title, subtitle: taskSubtitle($0, listNames: listNames, now: now, timeZone: timeZone),
            isDone: $0.status.isResolved, excerpt: $0.searchMatch(for: query))
        }
      if !taskResults.isEmpty {
        groups.append(CommandPaletteGroup(title: "Tasks", results: Array(taskResults)))
      }

      let habitResults =
        habits
        .filter {
          $0.name.containsSearchTerm(query) || ($0.cue?.containsSearchTerm(query) ?? false)
        }
        .prefix(habitResultLimit)
        .map {
          CommandPaletteResult.openHabit(
            id: $0.id, name: $0.name, icon: $0.icon, colorHex: $0.color,
            cue: $0.cue.flatMap { $0.isEmpty ? nil : $0 })
        }
      if !habitResults.isEmpty {
        groups.append(CommandPaletteGroup(title: "Habits", results: Array(habitResults)))
      }

      let eventResults =
        CalendarSearchDay.days(for: events, todayKey: todayKey)
        .flatMap(\.events)
        .prefix(eventResultLimit)
        .map {
          CommandPaletteResult.openEvent(
            event: $0, subtitle: eventSubtitle($0, todayKey: todayKey))
        }
      if !eventResults.isEmpty {
        groups.append(CommandPaletteGroup(title: "Events", results: Array(eventResults)))
      }
    }

    let actionResults =
      query.isEmpty
      ? actions.map { CommandPaletteResult.action($0) }
      : actions
        .filter { $0.title.containsSearchTerm(query) }
        .map { CommandPaletteResult.action($0) }
    if !actionResults.isEmpty {
      groups.append(CommandPaletteGroup(title: "Actions", results: actionResults))
    }

    return groups
  }

  /// The names a destination answers to: its stable English title and the
  /// title the sidebar shows in the current language ("Reviews" and "Review",
  /// or "Calendar" and "日历").
  private static func names(of destination: SidebarSelection) -> [String] {
    [destination.macOSDisplayTitle, String(localized: destination.macOSLocalizedTitle)]
  }

  /// Whether `query` begins `name` or one of its words, ignoring case and
  /// diacritics: "hab" begins "Habits", and "nat" begins "Apple Native".
  static func beginsNameOrWord(_ name: String, query: String) -> Bool {
    let options: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive, .anchored]
    if name.range(of: query, options: options) != nil { return true }
    return name.split(whereSeparator: \.isWhitespace).contains {
      $0.range(of: query, options: options) != nil
    }
  }

  /// The flat, ordered list of results across every group — the sequence the
  /// up/down arrow selection moves through.
  static func flatResults(_ groups: [CommandPaletteGroup]) -> [CommandPaletteResult] {
    groups.flatMap(\.results)
  }

  /// The dimmed line under a task row: what tells two similar tasks apart. It
  /// names the list that holds the task (from `listNames`), then, for a task
  /// still to do, when it is due relative to `now` ("Due today") and its status
  /// unless it is simply open; a finished or cancelled task says so instead of
  /// when it was due. `nil` when none of these applies.
  static func taskSubtitle(
    _ task: LorvexTask, listNames: [LorvexList.ID: String] = [:], now: Date = Date(),
    timeZone: TimeZone = .current
  ) -> String? {
    var parts: [String] = []
    if let listID = task.listID, let name = listNames[listID] {
      parts.append(name)
    }
    switch task.status {
    case .completed, .cancelled:
      parts.append(task.status.localizedName)
    case .open, .inProgress, .someday:
      if let plan = LorvexTaskRowPlan(task, now: now, timeZone: timeZone) {
        parts.append(plan.work)
        if let deadline = plan.deadline { parts.append(deadline) }
      } else if let due = task.cachedDueRelativeLabel(now: now, timeZone: timeZone) {
        parts.append(
          String(
            format: String(
              localized: "command_palette.task.due", defaultValue: "Due %@", table: "Localizable",
              bundle: LorvexL10n.bundle),
            due))
      }
      if task.status != .open {
        parts.append(task.status.localizedName)
      }
    }
    return parts.isEmpty ? nil : parts.joined(separator: " · ")
  }

  /// The dimmed line under an event row: the day it starts ("Today", else
  /// "Mon, Sep 21") and its time ("9:00 – 9:30 AM", or "All day"). The day comes
  /// first because a repeating event is one row on its first day and an
  /// event title alone does not say which of two similar events this is.
  /// `todayKey` is the logical today as `yyyy-MM-dd`.
  static func eventSubtitle(_ event: CalendarTimelineEvent, todayKey: String) -> String {
    let day =
      event.startDate == todayKey
      ? String(
        localized: "calendar.nav.today", defaultValue: "Today", table: "Localizable",
        bundle: LorvexL10n.bundle)
      : ReviewCalmCopy.dayLabel(event.startDate)
    let time =
      event.listTimeLabel(on: event.startDate, range: TodayCalmCopy.timeRange)
      ?? TodayCalmCopy.allDay
    return "\(day) · \(time)"
  }

  /// The case-insensitive ranges in `text` where `rawQuery` matches, in order and
  /// non-overlapping. Used to bold the matched substring in a result row. An
  /// empty or whitespace-only query, or no match, yields an empty array.
  ///
  /// Pure and deterministic so the row's highlight is unit-testable without a
  /// view: the caller maps these `Range<String.Index>` onto styled text runs.
  static func matchRanges(of rawQuery: String, in text: String) -> [Range<String.Index>] {
    let query = rawQuery.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !query.isEmpty else { return [] }
    var ranges: [Range<String.Index>] = []
    var searchStart = text.startIndex
    while searchStart < text.endIndex,
      let range = text.range(
        of: query, options: .caseInsensitive, range: searchStart..<text.endIndex)
    {
      ranges.append(range)
      searchStart = range.upperBound
    }
    return ranges
  }
}
