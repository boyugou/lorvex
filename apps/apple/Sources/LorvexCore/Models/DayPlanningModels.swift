import Foundation

/// One task's time on a day, as saved or suggested: minutes since midnight in
/// the configured timezone, running forward within the day and ending at most
/// at 1440, midnight at the day's end.
public struct LorvexTaskTime: Equatable, Sendable {
  public var taskID: LorvexTask.ID
  public var time: Range<Int>

  public init(taskID: LorvexTask.ID, time: Range<Int>) {
    self.taskID = taskID
    self.time = time
  }
}

/// Suggested times for one day's tasks: the tasks laid into the free working
/// time, around the day's calendar events, in Today's order. On today the
/// suggestion starts at the current time. A task whose time is under way keeps
/// it, a task without an estimate takes 30 minutes, and work whose time passed
/// unfinished is placed again. Nothing is stored until the user accepts
/// (``times``).
public struct DayTimesProposal: Equatable, Sendable {
  /// A task and the time the suggestion gives it.
  public struct Placement: Identifiable, Equatable, Sendable {
    public var task: LorvexTask
    public var time: Range<Int>
    public var id: LorvexTask.ID { task.id }

    public init(task: LorvexTask, time: Range<Int>) {
      self.task = task
      self.time = time
    }
  }

  /// A calendar event the suggestion worked around, described as far as the
  /// calendar access setting for assistants allows.
  public struct Event: Equatable, Sendable {
    /// Where the event comes from.
    public enum Source: String, Equatable, Sendable {
      /// A Lorvex calendar event, synced with the user's data.
      case canonical
      /// An event of a calendar on this device.
      case provider
    }

    /// The part of the event inside the working window, in minutes since
    /// midnight.
    public var time: Range<Int>
    /// The event's title, or nil for a device calendar event when the access
    /// setting shares only busy time.
    public var title: String?
    /// The Lorvex event's id; nil for a device calendar event.
    public var eventID: String?
    public var source: Source

    public init(time: Range<Int>, title: String?, eventID: String?, source: Source) {
      self.time = time
      self.title = title
      self.eventID = eventID
      self.source = source
    }
  }

  /// The day, `yyyy-MM-dd`.
  public var date: String
  /// The working window the suggestion filled, in minutes since midnight.
  public var workingHours: Range<Int>
  /// Working minutes left free by the day's events, from the suggestion's
  /// start.
  public var availableMinutes: Int
  /// The longest uninterrupted part of ``availableMinutes``, before any task
  /// takes its time.
  public var longestFreeMinutes: Int
  /// The placed tasks, in start order.
  public var placements: [Placement]
  /// The events the suggestion worked around, in start order.
  public var events: [Event]
  /// The tasks that did not fit, in Today's order.
  public var unscheduled: [LorvexTask]
  /// For a day after today, how many unfinished tasks of earlier days will be
  /// on that day's list too unless they are finished or moved first, and the
  /// first of them in Today's order. None of them is placed.
  public var carriedOverCount = 0
  public var carriedOver: [LorvexTask] = []
  static let carriedOverLimit = 10
  public var eventKitCache: EventKitCacheCoverage

  public init(
    date: String, workingHours: Range<Int>, availableMinutes: Int, longestFreeMinutes: Int = 0,
    placements: [Placement], events: [Event] = [], unscheduled: [LorvexTask] = [],
    eventKitCache: EventKitCacheCoverage = .init(status: .unavailable)
  ) {
    self.date = date
    self.workingHours = workingHours
    self.availableMinutes = availableMinutes
    self.longestFreeMinutes = longestFreeMinutes
    self.placements = placements
    self.events = events
    self.unscheduled = unscheduled
    self.eventKitCache = eventKitCache
  }

  struct Layout: Equatable, Sendable {
    var placements: [Placement]
    var unscheduled: [LorvexTask]
  }

  var alternative: Layout?
  public private(set) var keepsScheduledTimes = false
  public var canCompareKeepingTimes: Bool { alternative != nil }

  /// Swap drafts from one snapshot. Neither draft changes the stored day.
  /// System intents and the assistant continue to receive the flexible plan.
  public mutating func keepScheduledTimes(_ keep: Bool) {
    guard keepsScheduledTimes != keep, let next = alternative else { return }
    alternative = Layout(placements: placements, unscheduled: unscheduled)
    placements = next.placements
    unscheduled = next.unscheduled
    keepsScheduledTimes = keep
  }

  /// Once a person has made a separate decision about tomorrow, switching
  /// drafts would silently put moved or explicitly excluded tasks back.
  public mutating func resolveRemainder() {
    alternative = nil
    unscheduled = []
  }

  /// The times saved when the user accepts.
  public var times: [LorvexTaskTime] {
    placements.map { LorvexTaskTime(taskID: $0.task.id, time: $0.time) }
  }

  /// The preview distinguishes a new block from a saved block and an edit.
  /// An assistant reservation is context, never an instruction to move it.
  public enum Change: Equatable, Sendable {
    case added
    case unchanged
    case moved(from: Range<Int>)
  }

  public func change(for placement: Placement) -> Change {
    guard placement.task.delegation?.state != .assistant else { return .unchanged }
    guard let time = placement.task.time(on: date) else { return .added }
    return time == placement.time ? .unchanged : .moved(from: time)
  }

  /// The existing times acceptance will remove if the tasks still match.
  /// A proposal with no personal placements cannot be accepted.
  public var losingTimes: [LorvexTask] {
    guard hasSuggestedTimes else { return [] }
    return unscheduled.filter {
      $0.status.isActionable && $0.delegation?.state != .assistant && $0.time(on: date) != nil
    }
  }

  /// A fixed assistant reservation alone gives the person nothing to accept.
  public var hasSuggestedTimes: Bool {
    placements.contains { placement in
      placement.task.delegation?.state != .assistant
        && (!keepsScheduledTimes || change(for: placement) != .unchanged)
    }
  }

  public var placesNothing: Bool { !hasSuggestedTimes && !unscheduled.isEmpty }

  /// Show only times that accepting this draft could still change.
  public func suggestedTime(for task: LorvexTask, on day: String) -> Range<Int>? {
    guard date == day, let placement = placements.first(where: { $0.id == task.id }),
      change(for: placement) != .unchanged, matches(placement.task, task)
    else { return nil }
    return placement.time
  }

  private func matches(_ task: LorvexTask, _ current: LorvexTask) -> Bool {
    current.status.isActionable
      && current.delegation?.state != .assistant && current.delegation?.state == task.delegation?.state
      && current.status == task.status && current.plannedDate == task.plannedDate
      && current.plannedTime == task.plannedTime && current.availableFrom == task.availableFrom
      && current.dueDate == task.dueDate && current.estimatedMinutes == task.estimatedMinutes
  }

  /// Proposals carry the tasks read in the same transaction as the
  /// suggested slots. Compare scheduling inputs, so a later change to
  /// notes or tags doesn't invalidate a slot.
  func unchangedTasks(in today: TodaySnapshot) -> Set<LorvexTask.ID> {
    guard today.logicalDay == date else { return [] }
    let live = Dictionary(today.tasks.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    return Set(
      (placements.map(\.task) + unscheduled).compactMap { task in
        guard let current = live[task.id], matches(task, current) else { return nil }
        return task.id
      })
  }

  /// The times to store when the suggestion is accepted, for the day as it
  /// stands at that moment.
  ///
  /// A suggestion is drawn against the day as it stood when it was asked for,
  /// and accepting it replaces the day's times. A time set after that (in a
  /// task's editor, by a drag, by the assistant) would be overwritten, or
  /// removed when the suggestion does not list the task. So a task whose time
  /// differs from the one it had when the suggestion was drawn keeps what it
  /// has now, whether that is another time or none, and a task that has since
  /// left the day's unfinished work (finished, moved to another day) is left
  /// out rather than pulled back.
  ///
  /// `timedWhenSuggested` and `timedNow` hold the times of the day's
  /// unfinished tasks then and now; `unfinishedToday` is the unfinished tasks
  /// on the day now.
  public func timesToStore(
    timedWhenSuggested: [LorvexTask.ID: Range<Int>],
    timedNow: [LorvexTask.ID: Range<Int>],
    unfinishedToday: Set<LorvexTask.ID>
  ) -> [LorvexTaskTime] {
    var result: [LorvexTaskTime] = []
    var suggested = Set<LorvexTask.ID>()
    for entry in times {
      suggested.insert(entry.taskID)
      guard unfinishedToday.contains(entry.taskID) else { continue }
      if timedWhenSuggested[entry.taskID] == timedNow[entry.taskID] {
        result.append(entry)
      } else if let time = timedNow[entry.taskID] {
        result.append(LorvexTaskTime(taskID: entry.taskID, time: time))
      }
    }
    // A task the suggestion did not place that has been given a time since.
    for (taskID, time) in timedNow.sorted(by: { $0.key < $1.key })
    where !suggested.contains(taskID) && unfinishedToday.contains(taskID)
      && timedWhenSuggested[taskID] != time
    {
      result.append(LorvexTaskTime(taskID: taskID, time: time))
    }
    return result
  }
}

extension LorvexDayPlanningServicing {
  /// The times of `date`'s unfinished tasks, by task: what a suggestion is
  /// drawn against, and what accepting it is reconciled with
  /// (``DayTimesProposal/timesToStore(timedWhenSuggested:timedNow:unfinishedToday:)``).
  public func unfinishedTaskTimes(on date: String) async throws -> [LorvexTask.ID: Range<Int>] {
    var times: [LorvexTask.ID: Range<Int>] = [:]
    for task in try await loadTimedTasks(from: date, through: date)
    where task.status.isActionable {
      if let time = task.time(on: date) { times[task.id] = time }
    }
    return times
  }
}

/// Freeze the personal blocks the person saw when they chose Clear Times.
/// A time added or edited while the confirmation is open stays put.
public struct DayTimesClear: Sendable {
  public let date: String
  public let times: [LorvexTask.ID: Range<Int>]

  public init(today: TodaySnapshot, date: String) {
    self.date = date
    var times: [LorvexTask.ID: Range<Int>] = [:]
    for task in today.tasks where task.status.isActionable && task.delegation?.state != .assistant {
      if let time = task.time(on: date) { times[task.id] = time }
    }
    self.times = times
  }
}

/// Native edits have a narrower scope than a whole-day replacement by an
/// external client. An undo carries exactly the rows changed by one write.
public enum DayTimesEdit: Sendable {
  case accept(DayTimesProposal)
  case clear(DayTimesClear)
  case restore(DayTimesUndo)
}

public struct DayTimesCommit: Sendable {
  public let timedTasks: [LorvexTask]
  public let clearedTasks: [LorvexTask]
  public let undo: DayTimesUndo?
}

/// Opaque to the UI. The next inverse comes from the rows actually restored,
/// so a task skipped during undo cannot be picked up by redo.
public struct DayTimesUndo: Sendable {
  let date: String
  let before: [String: DayTimesPlan]
  let after: [String: DayTimesPlan]
}

struct DayTimesPlan: Equatable, Sendable {
  var date: String?
  var time: Range<Int>?
}

extension DayTimesProposal {
  /// The preview and the commit resolve the same set of edits. A commit
  /// always re-evaluates them against its own transaction's snapshot.
  func scheduleTargets(in today: TodaySnapshot) throws -> [LorvexTask.ID: DayTimesPlan] {
    var targets: [LorvexTask.ID: DayTimesPlan] = [:]
    let eligible = unchangedTasks(in: today)
    for placement in placements where eligible.contains(placement.id) {
      guard targets[placement.id] == nil, placement.time.lowerBound >= 0,
        placement.time.upperBound <= 1440, !placement.time.isEmpty
      else {
        throw LorvexCoreError.validation(field: "times", message: "Invalid or repeated suggested time.")
      }
      targets[placement.id] = DayTimesPlan(date: date, time: placement.time)
    }
    // A task outside the reviewed set may have been added by another
    // writer. Never use its absence from the preview as a clear command.
    for task in losingTimes where eligible.contains(task.id) {
      targets[task.id] = DayTimesPlan(date: date, time: nil)
    }
    return targets
  }

  /// Only the differences from the saved clock. Keep the task itself intact
  /// so opening a proposed block can never pass an edited task to the inspector.
  public struct Preview: Equatable, Sendable {
    public let date: String
    public let addedOrMoved: [LorvexTask.ID: Range<Int>]
    let removed: Set<LorvexTask.ID>
    let newToGrid: [LorvexTask]
  }

  public func preview(in today: TodaySnapshot) -> Preview? {
    guard hasSuggestedTimes, let targets = try? scheduleTargets(in: today) else { return nil }
    var changed: [LorvexTask.ID: Range<Int>] = [:]
    var removed: Set<LorvexTask.ID> = []
    var newToGrid: [LorvexTask] = []
    for task in today.tasks {
      guard let edit = targets[task.id] else { continue }
      let saved = task.time(on: date)
      guard saved != edit.time else { continue }
      if let time = edit.time {
        changed[task.id] = time
        if saved == nil { newToGrid.append(task) }
      } else {
        removed.insert(task.id)
      }
    }
    guard !changed.isEmpty || !removed.isEmpty else { return nil }
    return Preview(date: date, addedOrMoved: changed, removed: removed, newToGrid: newToGrid)
  }
}
