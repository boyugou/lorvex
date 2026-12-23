import Foundation
import LorvexCore
import LorvexDomain
import SwiftUI

/// A single actionable row in the command palette. The view switches on the
/// case to perform the action against `AppStore`; the action is never captured
/// here so result building stays a pure, testable transformation.
enum CommandPaletteResult: Identifiable, Equatable {
  /// Switch the sidebar to a workspace destination.
  case navigate(SidebarSelection)
  /// Select an existing task and jump to it in the Tasks workspace.
  ///
  /// `facts` are the quiet line under the title
  /// (``CommandPaletteResults/taskFacts(_:now:timeZone:)``), `subtitle` says
  /// them and the list in words for VoiceOver
  /// (``CommandPaletteResults/taskSubtitle(_:listNames:now:timeZone:)``), and
  /// `list` is the list that holds the task, named at the end of the row.
  /// `excerpt` quotes where the query matched when the title does not show it
  /// (``LorvexTask/searchMatch(for:visibleTagCount:)``); the row shows no tags,
  /// so a tag match is quoted too.
  case openTask(
    LorvexTask, facts: [CommandPaletteTaskFact] = [], subtitle: String? = nil, list: TaskRowListLabel? = nil,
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
    case .openTask(let task, _, _, _, _): "task.\(task.id)"
    case .openList(let id, _, _, _): "list.\(id)"
    case .openHabit(let id, _, _, _, _): "habit.\(id)"
    case .openEvent(let event, _): "event.\(event.id)"
    case .createTask: "create"
    case .createOriginalTitle: "createOriginalTitle"
    case .action(let command): "action.\(command.id)"
    }
  }

  /// The row's full name, resolved at the view boundary: what VoiceOver reads
  /// and, except for a destination, whose row shows its bare name, what the row
  /// shows.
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
    case .openTask(let task, _, _, _, _):
      return task.title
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

  /// Whether the row has a line under its title.
  var hasDetail: Bool {
    switch self {
    case .openTask(_, let facts, _, _, let excerpt): !facts.isEmpty || excerpt != nil
    case .openHabit(_, _, _, _, let cue): cue != nil
    case .createTask(_, let preview): !preview.words.isEmpty
    case .openEvent, .createOriginalTitle: true
    case .navigate, .openList, .action: false
    }
  }

  /// SF Symbol shown beside the row.
  var systemImage: String {
    switch self {
    case .navigate(let selection): selection.systemImage
    case .openTask(let task, _, _, _, _): task.status.isResolved ? "checkmark.circle" : "circle"
    case .openList: "folder"
    case .openHabit: "repeat.circle"
    case .openEvent: "calendar"
    case .createTask: "plus.circle"
    case .createOriginalTitle: "textformat"
    case .action(let command): command.systemImage
    }
  }
}

/// One fact on the quiet line under a task row's title: a symbol, its words, and
/// how much they ask for.
struct CommandPaletteTaskFact: Equatable {
  enum Tone: Equatable { case quiet, accent, dueSoon, overdue }

  /// `nil` when the words say it alone.
  var symbol: String? = nil
  let text: String
  var tone = Tone.quiet
}

/// A titled group of command-palette results (Navigation, Tasks, …).
struct CommandPaletteGroup: Identifiable, Equatable {
  /// The title of the group that writes the line down as a task.
  static let newTaskTitle = "New Task"

  let title: String
  let results: [CommandPaletteResult]
  var id: String { title }
  var isNewTask: Bool { title == Self.newTaskTitle }

  var localizedTitle: String {
    switch title {
    case Self.newTaskTitle:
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

  /// Maximum number of list matches surfaced.
  static let listResultLimit = 5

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
  /// does. `tasks` keep their order, the search's own: work still to do first.
  ///
  /// An empty query shows every navigation destination and the global actions,
  /// so the palette doubles as a launcher with nothing typed.
  ///
  /// A typed query lists, in this order, the places (destinations and lists)
  /// whose name, or a word of it, the query begins, the tasks, habits, and
  /// events it finds, the places that hold it only inside a word, the actions,
  /// and a "New Task" group that captures the query as a task. The first row is
  /// what Return does: when the line reads as a new task
  /// (``CommandPaletteIntent``), the "New Task" group moves to the top.
  ///
  /// A finished task with exactly the typed title is listed and does not count
  /// as found, so writing down "Buy milk" again is still Return.
  ///
  /// `now` dates the task rows' facts, counted from the day `now` falls on in
  /// `timeZone`, the product time zone. `capturePreview` reads the query as a
  /// capture line, so the "New Task" row names the task the line will create
  /// and the details it carries.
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
    guard !query.isEmpty else {
      return [
        group("Navigation", destinations.map { .navigate($0) }),
        group("Actions", actions.map { .action($0) }),
      ].compactMap { $0 }
    }

    let foundDestinations = destinations.filter { names(of: $0).contains { $0.containsSearchTerm(query) } }
    let foundLists = lists.filter { !$0.isArchived && $0.displayName.containsSearchTerm(query) }
    let foundTasks = tasks.filter { $0.matchesSearch(query) }.prefix(taskResultLimit)
    let foundHabits = habits.filter {
      $0.name.containsSearchTerm(query) || ($0.cue?.containsSearchTerm(query) ?? false)
    }.prefix(habitResultLimit)
    let foundEvents = CalendarSearchDay.days(for: events, todayKey: todayKey).flatMap(\.events).prefix(eventResultLimit)
    let foundActions = actions.filter { $0.title.containsSearchTerm(query) }

    let begunLists = foundLists.filter { beginsNameOrWord($0.displayName, query: query) }
    let otherLists = foundLists.filter { !beginsNameOrWord($0.displayName, query: query) }
    let places = [
      group("Navigation", foundDestinations.map { .navigate($0) }),
      group(
        "Lists",
        (begunLists + otherLists).prefix(listResultLimit).map {
          .openList(id: $0.id, name: $0.displayName, icon: $0.icon, colorHex: $0.color)
        }),
    ]
    let placesLead =
      !begunLists.isEmpty
      || foundDestinations.contains { names(of: $0).contains { beginsNameOrWord($0, query: query) } }

    let listNames = Dictionary(lists.map { ($0.id, $0.displayName) }, uniquingKeysWith: { first, _ in first })
    let labels = Dictionary(
      lists.map {
        ($0.id, TaskRowListLabel(name: $0.displayName, icon: $0.icon, tint: Color(lorvexHex: $0.color) ?? .secondary))
      }, uniquingKeysWith: { first, _ in first })
    let work = [
      group(
        "Tasks",
        foundTasks.map {
          .openTask(
            $0, facts: taskFacts($0, now: now, timeZone: timeZone),
            subtitle: taskSubtitle($0, listNames: listNames, now: now, timeZone: timeZone),
            list: $0.listID.flatMap { labels[$0] }, excerpt: $0.searchMatch(for: query))
        }),
      group(
        "Habits",
        foundHabits.map {
          .openHabit(
            id: $0.id, name: $0.name, icon: $0.icon, colorHex: $0.color,
            cue: $0.cue.flatMap { $0.isEmpty ? nil : $0 })
        }),
      group("Events", foundEvents.map { .openEvent(event: $0, subtitle: eventSubtitle($0, todayKey: todayKey)) }),
    ]
    let matches =
      (placesLead ? places + work : work + places) + [group("Actions", foundActions.map { .action($0) })]

    let preview = capturePreview(query)
    var capture: [CommandPaletteResult] = [.createTask(line: query, preview: preview)]
    if !preview.words.isEmpty { capture.append(.createOriginalTitle(query)) }
    let newTask = [group(CommandPaletteGroup.newTaskTitle, capture)]

    let typedTitle = SearchFold.fold(query)
    var titles = foundDestinations.flatMap(names(of:)) + foundLists.map(\.displayName)
    titles += foundTasks.filter { !($0.status.isResolved && SearchFold.fold($0.title) == typedTitle) }.map(\.title)
    titles += foundHabits.map(\.name) + foundEvents.map(\.title) + foundActions.map(\.title)
    let intent = CommandPaletteIntent(line: query, readsDetails: !preview.words.isEmpty, found: titles)
    return (intent == .create ? newTask + matches : matches + newTask).compactMap { $0 }
  }

  /// A group of `results`, or `nil` when there are none to title.
  private static func group(_ title: String, _ results: [CommandPaletteResult]) -> CommandPaletteGroup? {
    results.isEmpty ? nil : CommandPaletteGroup(title: title, results: results)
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

  /// The quiet line under a task row's title, in the order and with the symbols
  /// every task row uses: started, the assistant's hand-off, the planned day
  /// (the calendar) with its time, then the deadline (the flag). Only the
  /// deadline takes a warning color. A task that is finished or set aside says
  /// so in a word, since the palette mixes it with open work.
  static func taskFacts(
    _ task: LorvexTask, now: Date = Date(), timeZone: TimeZone = .current
  ) -> [CommandPaletteTaskFact] {
    guard !task.status.isResolved else { return [CommandPaletteTaskFact(text: task.status.localizedName)] }
    let today = LorvexDateFormatters.ymdUTC.string(
      from: PlannedDayBridge.storageDate(forLocalInstant: now, timeZone: timeZone))
    var facts: [CommandPaletteTaskFact] = []
    if task.status == .inProgress {
      facts.append(CommandPaletteTaskFact(symbol: "play.fill", text: task.status.localizedName, tone: .accent))
    }
    if let marker = LorvexTaskDelegationMarker(task: task) {
      facts.append(
        CommandPaletteTaskFact(
          symbol: LorvexTaskDelegationMarker.systemImage, text: TaskDisplayText.delegation(marker),
          tone: marker.asksForAttention ? .accent : .quiet))
    }
    if let planned = task.plannedDate {
      let day = LorvexDayPhrase.phrase(for: planned, logicalDay: today, position: .leading)
      let time = task.plannedTime.map {
        lorvexClockRangeLabel(startMinutes: $0.lowerBound, endMinutes: $0.upperBound)
      }
      facts.append(
        CommandPaletteTaskFact(symbol: "calendar", text: [day, time].compactMap { $0 }.joined(separator: " · ")))
    }
    if let due = task.dueDate {
      let isOverdue = task.isOverdue(now: now, timeZone: timeZone)
      let isSoon = task.isDueSoon(now: now, timeZone: timeZone)
      facts.append(
        CommandPaletteTaskFact(
          symbol: isOverdue ? "flag.fill" : "flag",
          text: LorvexTaskRowPlan.dueLabel(LorvexDayPhrase.phrase(for: due, logicalDay: today, position: .inline)),
          tone: isOverdue ? .overdue : isSoon ? .dueSoon : .quiet))
    }
    if task.status == .someday { facts.append(CommandPaletteTaskFact(text: task.status.localizedName)) }
    return facts
  }

  /// What VoiceOver reads after a task row's title: what tells two similar tasks
  /// apart, in words where the row shows symbols (``taskFacts(_:now:timeZone:)``). It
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
}
