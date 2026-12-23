import Foundation
import GRDB
import LorvexDomain

/// Suggested times for one day: the day's tasks laid into its free working
/// time, around calendar events.
///
/// The assistant's `propose_daily_schedule` and the apps' Suggest Times both
/// read their suggestion from here, so they cannot drift. Calendar events come
/// from ``CalendarTimelineQueries/getDayBlockingRanges(_:date:anchorTimezone:accessMode:)``
/// and are returned for display with their provenance, while their occupancy
/// is merged separately for placement and available-minute accounting.
/// Timezone and DST routing stay in the timeline reader's projection. Nothing
/// is stored: a caller that accepts the suggestion saves the slots as the
/// tasks' times.
public enum DayScheduleProposal {
  // MARK: - DTOs

  public struct WorkingHours: Sendable, Equatable {
    public var start: TimeOfDay
    public var end: TimeOfDay
  }

  public struct Task: Sendable, Equatable {
    public var id: String
    public var title: String
    public var status: String
    public var dueDate: LorvexDate?
    public var plannedDate: LorvexDate?
    public var priority: Int64?
    public var listId: String
    public var estimatedMinutes: Int64?
    /// The task's saved time on its planned day, in minutes since midnight.
    public var plannedTime: Range<Int64>?
  }

  /// A task and the time the suggestion gives it, in minutes since midnight.
  public struct Slot: Sendable, Equatable {
    public var task: Task
    public var start: Int64
    public var end: Int64
  }

  /// Where a calendar event the suggestion worked around comes from: a synced
  /// Lorvex event (with its id) or an event of a calendar on this device.
  public enum EventSource: String, Sendable, Equatable {
    case canonical
    case provider
  }

  /// A calendar event inside the working window, in minutes since midnight,
  /// with the title the access mode allows.
  public struct Event: Sendable, Equatable {
    public var start: Int64
    public var end: Int64
    public var title: String
    public var calendarEventId: String?
    public var source: EventSource
  }

  public struct Layout: Sendable, Equatable {
    public var slots: [Slot]
    public var unscheduled: [Task]
  }

  public struct Proposal: Sendable, Equatable {
    public var date: LorvexDate
    public var workingHours: WorkingHours
    /// Working minutes left free by the events and the hours kept free, from
    /// the suggestion's start.
    public var totalMinutesAvailable: Int64
    /// The longest uninterrupted part of ``totalMinutesAvailable``, before any
    /// task takes its time: a task that needs more has no place on this day.
    public var longestFreeMinutes: Int64
    /// The placed tasks, in start order.
    public var slots: [Slot]
    /// The events inside the working window, in start order.
    public var events: [Event]
    /// The tasks that did not fit, in the day's order.
    public var unscheduled: [Task]
    /// For a day after today, the unfinished tasks of the days before it, in
    /// the order Today will show them. Each is on that day's list too unless it
    /// is finished or moved first, and none of them is placed here.
    public var carriedOver: [Task] = []
    /// Optional native preview using the very same tasks, clock and events.
    public var keepingTimes: Layout? = nil
  }

  /// Minutes a task without an estimate or a saved time takes.
  public static let defaultTaskMinutes: Int64 = 30

  /// The gap left after each placed task when the whole gap fits before the
  /// free time the task was placed in ends (the next event or the end of
  /// working hours).
  static let breakMinutes: Int64 = 10

  /// The midnight that ends the day.
  private static let dayEnd: Int64 = 1440

  // MARK: - Time helpers

  /// Render a typed `TimeOfDay` as the integer minute offset from midnight
  /// (0..=1440). Drops seconds.
  static func timeOfDayToMinutes(_ value: TimeOfDay) -> Int64 {
    Int64(value.minutesOfDay)
  }

  /// The union of the events and the hours to keep free, in start order. It has
  /// no provenance and only the task packer reads it, so overlapping canonical
  /// and provider events are never collapsed into one fabricated event.
  private static func mergedOccupancy(_ ranges: [Range<Int64>]) -> [Range<Int64>] {
    var merged: [Range<Int64>] = []
    merged.reserveCapacity(ranges.count)
    for range in ranges.sorted(by: { $0.lowerBound < $1.lowerBound }) {
      if let last = merged.last, range.lowerBound <= last.upperBound {
        merged[merged.count - 1] = last.lowerBound..<max(last.upperBound, range.upperBound)
      } else {
        merged.append(range)
      }
    }
    return merged
  }

  private static func eventPrecedes(_ lhs: Event, _ rhs: Event) -> Bool {
    if lhs.start != rhs.start { return lhs.start < rhs.start }
    if lhs.end != rhs.end { return lhs.end > rhs.end }
    if lhs.source != rhs.source { return lhs.source.rawValue < rhs.source.rawValue }
    return (lhs.calendarEventId ?? lhs.title) < (rhs.calendarEventId ?? rhs.title)
  }

  // MARK: - Orchestrator

  /// The candidates are the day's tasks. When `date` is `today` they are the
  /// Today list exactly as ``TaskRepo/Read/getTodayPoolTasks(_:today:)``
  /// returns it, which carries unfinished work from earlier days. For any other
  /// day they are the open tasks planned for or (with no planned date) due on
  /// that day (``TaskRepo/Read/getTasksOnDay(_:day:)``), so a suggestion for a
  /// later day is not filled with today's work. What that day's Today list
  /// would hold besides them comes back as ``Proposal/carriedOver``. `today` is the product's
  /// current day as `YYYY-MM-DD`, read in `anchorTimezone` from the clock the
  /// caller takes `notBefore` from. Today's list comes started tasks first,
  /// then canonical order. In that order, each task takes
  /// the start of the earliest free time long enough to hold it, so a short
  /// task can use a gap before an event that a longer task ahead of it did not
  /// fit, while a task earlier in the order always chooses first. A task takes
  /// its estimate, else the length of its saved time, else
  /// ``defaultTaskMinutes``, and a short break follows each placed task when it
  /// fits. A task that waits on others of the day comes after them: they choose
  /// their time before it, and when one of them does not fit it does not either.
  /// A started task leads all the same. A day with no open tasks comes back with no placements and no
  /// unscheduled tasks, still listing its events.
  ///
  /// `workingHoursStart`/`workingHoursEnd` (HH:MM) override the stored
  /// working-hours preference for this suggestion only; each side falls back
  /// to the preference independently. `includeCalendarEvents: false` skips the
  /// day's blocking ranges, suggesting as if the calendar were empty.
  /// `keepFree` holds times of the day, in minutes since midnight, that take no
  /// task and do not count as available: the lunch hour, or the way home.
  /// `taskWindows` gives the part of the day a task belongs in, by its identifier.
  /// A task that has to end by some time chooses before those that do not, the
  /// earliest such time first. One that has no room in its part of the day is
  /// unscheduled. Every task named must be one this suggestion places.
  ///
  /// `notBefore` is the earliest time of day work may be placed, which a
  /// caller suggesting the rest of today sets to the current time. Tasks pack
  /// from the later of it and the working-hours start. Events that end by then
  /// are left out; an event already under way keeps its real start while only
  /// its remaining minutes count as occupied. A task whose saved time on
  /// `date` is under way at `notBefore` keeps that time, and the other tasks
  /// are placed after it. Every other saved time is replaced by the suggestion.
  /// Work with the assistant keeps its saved block and is never proposed or
  /// deferred. With no working time left, personal tasks come back unscheduled.
  public static func propose(
    _ db: Database,
    date: String,
    today: String,
    anchorTimezone: String,
    accessMode: CalendarAiAccessMode,
    workingHoursStart: String? = nil,
    workingHoursEnd: String? = nil,
    includeCalendarEvents: Bool = true,
    keepFree: [Range<Int64>] = [],
    taskWindows: [String: Range<Int64>] = [:],
    notBefore: TimeOfDay? = nil,
    compareKeepingTimes: Bool = false
  ) throws -> Proposal {
    let parsedDate: LorvexDate
    switch LorvexDate.parse(date) {
    case .success(let value): parsedDate = value
    case .failure:
      throw StoreError.validation("invalid schedule date: \(date)")
    }

    let workingHours = try workingHours(db, start: workingHoursStart, end: workingHoursEnd)
    let startMinutes = timeOfDayToMinutes(workingHours.start)
    let endMinutes = timeOfDayToMinutes(workingHours.end)
    // The part of the working window tasks may still use.
    let windowStart = min(
      max(startMinutes, notBefore.map(timeOfDayToMinutes) ?? startMinutes), endMinutes)
    let hasWindow = windowStart < endMinutes

    // A day with nothing to place still returns its events and working
    // window, so a caller sees the calendar it would plan around.
    let day = parsedDate.asString
    let rows =
      day == today
      ? try TaskRepo.Read.getTodayPoolTasks(db, today: day)
      : try TaskRepo.Read.getTasksOnDay(db, day: day)
    var carriedOver: [TaskRow] = []
    if day != today {
      let planned = Set(rows.map(\.core.id))
      carriedOver = try TaskRepo.Read.getTodayPoolTasks(db, today: day).filter { !planned.contains($0.core.id) }
    }
    // Only plan work the person holds. Keep an assistant's explicit time
    // in the result, even outside working hours, since saving the full day
    // replaces its times. Never import an earlier day's reservation.
    let handoffs = try TaskDelegationRepo.delegations(db, assignee: TaskDelegationAssignee.assistant)
    var tasks: [Task] = []
    var reservations: [Slot] = []
    for row in rows {
      let task = Task(row: row)
      if handoffs[task.id]?.state != .assistant {
        tasks.append(task)
      } else if task.plannedDate?.asString == day, let time = task.plannedTime, !time.isEmpty {
        reservations.append(Slot(task: task, start: time.lowerBound, end: time.upperBound))
      }
    }

    if let stranger = taskWindows.keys.sorted().first(where: { id in !tasks.contains { $0.id == id } }) {
      throw StoreError.validation(
        "task_windows names '\(stranger)', which is not a task to place on \(day): it must be open, on that day, "
          + "and not with the assistant")
    }

    let waitsOn = try TaskRepo.Read.dependencies(db, among: rows.map(\.core.id))

    let blocking =
      includeCalendarEvents
      ? try CalendarTimelineQueries.getDayBlockingRanges(
        db, date: date, anchorTimezone: anchorTimezone, accessMode: accessMode)
      : []

    var events: [Event] = []
    events.reserveCapacity(blocking.count)
    for range in blocking where hasWindow {
      if range.endMinutes <= windowStart || range.startMinutes >= endMinutes {
        continue
      }
      events.append(
        Event(
          start: max(range.startMinutes, startMinutes),
          end: min(range.endMinutes, endMinutes),
          title: range.title,
          calendarEventId: range.canonicalEventId,
          source: range.source == .canonical ? .canonical : .provider))
    }
    events.sort(by: eventPrecedes)
    // What is under way occupies only what is left of it.
    let window = windowStart..<max(windowStart, endMinutes)
    let occupancy = mergedOccupancy(
      (events.map { $0.start..<$0.end } + keepFree).map { $0.clamped(to: window) }.filter { !$0.isEmpty })
    let occupiedMinutes = occupancy.reduce(Int64(0)) { $0 + Int64($1.count) }

    func isWithinWindow(_ task: Task, _ start: Int64, _ end: Int64) -> Bool {
      taskWindows[task.id].map { $0.lowerBound <= start && end <= $0.upperBound } ?? true
    }

    // The saved time the user is working through right now stays put, unless the task was asked for at
    // another time.
    var underWay: (task: Task, start: Int64, end: Int64)?
    if let notBefore, hasWindow {
      let now = timeOfDayToMinutes(notBefore)
      let running = tasks.filter { task in
        task.plannedDate?.asString == parsedDate.asString
          && task.plannedTime.map { $0.contains(now) } ?? false
      }
      if let task = running.min(by: { $0.plannedTime!.lowerBound < $1.plannedTime!.lowerBound }),
        let time = task.plannedTime
      {
        let start = max(time.lowerBound, startMinutes)
        let end = min(time.upperBound, endMinutes)
        if end > windowStart, isWithinWindow(task, windowStart, end) { underWay = (task, start, end) }
      }
    }

    let free = FreeTime(from: windowStart, until: endMinutes, occupied: occupancy)
    let flexible = pack(
      tasks, waitingOn: waitsOn, within: taskWindows, around: reservations, underWay: underWay, freeTime: free)
    var keepingTimes: Layout?
    if compareKeepingTimes {
      // Keep ongoing and upcoming blocks intact, even outside working hours.
      // A missed block or a slot from another day is only a duration hint.
      var fixed = reservations
      var unplanned: [Task] = []
      for task in tasks {
        if task.plannedDate?.asString == day, let time = task.plannedTime, !time.isEmpty,
          time.upperBound > (notBefore.map(timeOfDayToMinutes) ?? 0),
          isWithinWindow(task, max(time.lowerBound, windowStart), time.upperBound)
        {
          fixed.append(Slot(task: task, start: time.lowerBound, end: time.upperBound))
        } else {
          unplanned.append(task)
        }
      }
      if !unplanned.isEmpty, fixed.count > reservations.count {
        // What a kept time waits on chooses first, to end before it if it can.
        let awaited = fixed.reduce(into: Set<String>()) { $0.formUnion(waitsOn[$1.task.id] ?? []) }
        let ordered = unplanned.filter { awaited.contains($0.id) } + unplanned.filter { !awaited.contains($0.id) }
        var preserved = pack(
          ordered, waitingOn: waitsOn, within: taskWindows, around: fixed, underWay: nil, freeTime: free)
        preserved.unscheduled = unplanned.filter(preserved.unscheduled.contains)
        if preserved != flexible { keepingTimes = preserved }
      }
    }

    return Proposal(
      date: parsedDate,
      workingHours: workingHours,
      totalMinutesAvailable: endMinutes - windowStart - occupiedMinutes,
      longestFreeMinutes: free.longestStretch,
      slots: flexible.slots, events: events, unscheduled: flexible.unscheduled,
      carriedOver: carriedOver.map(Task.init(row:)).filter { handoffs[$0.id]?.state != .assistant },
      keepingTimes: keepingTimes)
  }

  private static func pack(
    _ tasks: [Task], waitingOn waitsOn: [String: Set<String>], within windows: [String: Range<Int64>],
    around reservations: [Slot], underWay: (task: Task, start: Int64, end: Int64)?, freeTime: FreeTime
  ) -> Layout {
    var free = freeTime
    for slot in reservations {
      free.take(slot.task, from: slot.start, until: slot.end, addBreak: false)
    }
    if let underWay {
      free.take(underWay.task, from: underWay.start, until: underWay.end)
    }
    var ends = Dictionary(free.slots.map { ($0.task.id, $0.end) }, uniquingKeysWith: max)
    var visited = Set(underWay.map { [$0.task.id] } ?? [])
    var unscheduled = Set<String>()

    func place(_ task: Task) {
      guard visited.insert(task.id).inserted else { return }
      let blockers = task.status == StatusName.inProgress ? [] : waitsOn[task.id] ?? []
      if !blockers.isEmpty {
        for blocker in tasks where blockers.contains(blocker.id) { place(blocker) }
      }
      let duration: Int64 = {
        if let estimate = task.estimatedMinutes, estimate > 0 { return estimate }
        if let time = task.plannedTime, !time.isEmpty { return time.upperBound - time.lowerBound }
        return defaultTaskMinutes
      }()
      let window = windows[task.id] ?? 0..<dayEnd
      let floor = max(window.lowerBound, blockers.compactMap { ends[$0] }.max() ?? 0)
      if blockers.isDisjoint(with: unscheduled),
        let start = free.earliestStart(holding: duration, from: floor, until: window.upperBound)
      {
        free.take(task, from: start, until: start + duration)
        ends[task.id] = start + duration
      } else {
        unscheduled.insert(task.id)
      }
    }
    func latestEnd(_ task: Task) -> Int64 { windows[task.id]?.upperBound ?? dayEnd }
    let pressing = tasks.enumerated().filter { latestEnd($0.element) < dayEnd }
      .sorted { (latestEnd($0.element), $0.offset) < (latestEnd($1.element), $1.offset) }
    pressing.forEach { place($0.element) }
    tasks.forEach(place)

    return Layout(
      slots: free.slots.sorted { $0.start < $1.start },
      unscheduled: tasks.filter { unscheduled.contains($0.id) })
  }

  // MARK: - Free time

  /// The working time still free for tasks: disjoint ranges in minutes since
  /// midnight, in start order. A task takes the start of the earliest range
  /// long enough to hold it, and the time it takes, with the break after it,
  /// comes out of that range.
  private struct FreeTime {
    private var ranges: [Range<Int64>]
    private(set) var slots: [Slot] = []

    /// The window `[start, end)` less `occupied`, which is merged and in start
    /// order.
    init(from start: Int64, until end: Int64, occupied: [Range<Int64>]) {
      var ranges: [Range<Int64>] = []
      var cursor = start
      for range in occupied where range.upperBound > cursor {
        if range.lowerBound > cursor { ranges.append(cursor..<min(range.lowerBound, end)) }
        cursor = range.upperBound
      }
      if cursor < end { ranges.append(cursor..<end) }
      self.ranges = ranges.filter { !$0.isEmpty }
    }

    var longestStretch: Int64 { ranges.map { $0.upperBound - $0.lowerBound }.max() ?? 0 }

    /// The earliest start, not before `floor`, of `duration` free minutes that end by `ceiling`.
    func earliestStart(holding duration: Int64, from floor: Int64, until ceiling: Int64) -> Int64? {
      ranges.lazy.map { (start: max($0.lowerBound, floor), end: min($0.upperBound, ceiling)) }
        .first { $0.end - $0.start >= duration }?.start
    }

    /// Records `task` over `[start, end)` and takes that time out of every free
    /// range it overlaps. A break follows the task when the whole break fits
    /// before its range ends; otherwise the minutes left stay free, so a task
    /// that short can still use them.
    mutating func take(_ task: Task, from start: Int64, until end: Int64, addBreak: Bool = true) {
      slots.append(Slot(task: task, start: start, end: end))
      ranges = ranges.flatMap { range -> [Range<Int64>] in
        guard range.overlaps(start..<end) else { return [range] }
        var pieces: [Range<Int64>] = []
        if range.lowerBound < start { pieces.append(range.lowerBound..<start) }
        if end < range.upperBound {
          let afterBreak = end + DayScheduleProposal.breakMinutes
          let resume = addBreak && afterBreak <= range.upperBound ? afterBreak : end
          if resume < range.upperBound { pieces.append(resume..<range.upperBound) }
        }
        return pieces
      }
    }
  }

  // MARK: - Working hours

  /// The stored working hours with `start` and `end` (HH:MM) in place of
  /// either side.
  static func workingHours(_ db: Database, start: String?, end: String?) throws -> WorkingHours {
    var hours = try loadWorkingHours(db)
    if let start {
      guard case .success(let value) = TimeOfDay.parse(start) else {
        throw StoreError.validation("working_hours_start must be HH:MM, got '\(start)'")
      }
      hours = WorkingHours(start: value, end: hours.end)
    }
    if let end {
      guard case .success(let value) = TimeOfDay.parse(end) else {
        throw StoreError.validation("working_hours_end must be HH:MM, got '\(end)'")
      }
      hours = WorkingHours(start: hours.start, end: value)
    }
    guard timeOfDayToMinutes(hours.end) >= timeOfDayToMinutes(hours.start) else {
      throw StoreError.validation("working_hours.end must be after working_hours.start")
    }
    return hours
  }

  static func loadWorkingHours(_ db: Database) throws -> WorkingHours {
    let raw = try String.fetchOne(
      db, sql: "SELECT value FROM preferences WHERE key = ?1",
      arguments: [PreferenceKeys.prefWorkingHours])

    guard let raw else {
      let start = parseRequired(Defaults.workingHoursStart)
      let end = parseRequired(Defaults.workingHoursEnd)
      return WorkingHours(start: start, end: end)
    }

    // Two accepted shapes, mirroring how preferences store the value: the JSON
    // object `{"start":"HH:MM","end":"HH:MM"}` (written by the settings UI) and
    // the hyphen string `"HH:MM-HH:MM"` (the seeded/default form, stored
    // verbatim by `complete_setup` / `set_preference` as a JSON string literal).
    // The object form is tried first; a parsed JSON *string* falls back to the
    // hyphen-window form before throwing.
    //
    // The hyphen-string fallback is intentional because the default/stored
    // value is the hyphen string. When neither form parses, this throws
    // `working_hours preference must be a JSON object with string start/end`.
    let parsed = JSONValue.parse(raw)
    if case .object(let obj)? = parsed,
      case .string(let startStr)? = obj["start"],
      case .string(let endStr)? = obj["end"]
    {
      return try makeWorkingHours(startStr, endStr)
    }
    if case .string(let inner)? = parsed, let (startStr, endStr) = parseHyphenWindow(inner) {
      return try makeWorkingHours(startStr, endStr)
    }
    throw StoreError.validation(
      "working_hours preference must be a JSON object with string start/end")
  }

  /// Split a `"HH:MM-HH:MM"` working-hours window into its two halves, or `nil`
  /// when the value is not exactly one hyphen-separated pair. Time-of-day
  /// validity is left to ``makeWorkingHours(_:_:)``.
  private static func parseHyphenWindow(_ raw: String) -> (String, String)? {
    let parts = raw.split(separator: "-", omittingEmptySubsequences: false)
    guard parts.count == 2 else { return nil }
    return (String(parts[0]), String(parts[1]))
  }

  /// Validate a start/end pair (each `HH:MM`, end at or after start) into a
  /// ``WorkingHours``. Shared by the object and hyphen-string read paths.
  private static func makeWorkingHours(_ startStr: String, _ endStr: String) throws -> WorkingHours {
    let start: TimeOfDay
    switch TimeOfDay.parse(startStr) {
    case .success(let value): start = value
    case .failure:
      throw StoreError.validation("working_hours.start must be HH:MM, got '\(startStr)'")
    }
    let end: TimeOfDay
    switch TimeOfDay.parse(endStr) {
    case .success(let value): end = value
    case .failure:
      throw StoreError.validation("working_hours.end must be HH:MM, got '\(endStr)'")
    }
    if timeOfDayToMinutes(end) < timeOfDayToMinutes(start) {
      throw StoreError.validation("working_hours.end must be after working_hours.start")
    }
    return WorkingHours(start: start, end: end)
  }

  private static func parseRequired(_ raw: String) -> TimeOfDay {
    switch TimeOfDay.parse(raw) {
    case .success(let value): return value
    case .failure:
      preconditionFailure("default working hours constant must parse as HH:MM")
    }
  }
}

extension DayScheduleProposal.Task {
  init(row: TaskRow) {
    self.init(
      id: row.core.id,
      title: row.core.title,
      status: row.core.status,
      dueDate: row.scheduling.dueDate,
      plannedDate: row.scheduling.plannedDate,
      priority: row.core.priority,
      listId: row.core.listId,
      estimatedMinutes: row.scheduling.estimatedMinutes,
      plannedTime: row.scheduling.plannedTime)
  }
}
