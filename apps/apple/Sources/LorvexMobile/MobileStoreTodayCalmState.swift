import Foundation
import LorvexCore

extension MobileStore {
  private var todayAgenda: CalendarTimelineSnapshot? {
    let day = logicalTodayString
    if let own = separateTodayTimeline, own.from == day, own.to == day {
      return own.groupingDuplicates(calendarDuplicateGrouping)
    }
    guard let window = calendarTimeline, window.from <= day, day <= window.to else { return nil }
    return window
  }

  /// Today's calendar events, the day's fixed commitments, filtered out of the
  /// loaded timeline window. Empty when the timeline has not loaded or the day
  /// is clear.
  var todayScheduleEvents: [CalendarTimelineEvent] {
    todayAgenda?.eventsOccurring(on: logicalTodayString) ?? []
  }

  /// Today on the clock for the schedule: the day's calendar events and its
  /// timed tasks in one reading order, with a "now" row among them. Finished
  /// tasks keep their times, so the day reads as it ran.
  ///
  /// Suggested times are left out: a suggestion is a draft the user is still
  /// deciding on, so it keeps its own reviewable rows.
  var todaySchedule: [LorvexTodayTimelineItem] {
    todaySchedule(at: now())
  }

  func todaySchedule(at tick: Date) -> [LorvexTodayTimelineItem] {
    let tasks = snapshot.today.tasks.filter(\.status.isActionable) + doneTodayTasks
    return LorvexTodayTimeline.build(
      day: logicalTodayString,
      events: todayScheduleEvents,
      tasks: tasks,
      times: tasks.times(on: logicalTodayString),
      nowMinutes: todayMinutes(at: tick), now: todayInstant(at: tick))
  }

  /// Minutes since midnight in the product day's own timezone, or `nil` when the
  /// loaded snapshot is not for the current day, where a clock position would
  /// be meaningless.
  var nowMinutesInProductDay: Int? {
    todayMinutes(at: now())
  }

  func todayMinutes(at tick: Date) -> Int? {
    LorvexProductDayClock.nowMinutes(on: logicalTodayString, in: logicalTimeZone, at: tick)
  }

  /// The instant Today compares events with: `tick`, or `tick`'s day at the
  /// pinned minute when a preview run pins the clock
  /// (``LorvexPreviewClock``), so it names the same moment as
  /// ``todayMinutes(at:)`` and the now row sits where the pinned time falls.
  func todayInstant(at tick: Date) -> Date {
    LorvexPreviewClock.now(in: LorvexDateFormatters.gregorianCalendar(timeZone: logicalTimeZone), tick: tick)
  }

  /// The working window in minutes since midnight, or nil until the
  /// preference loads or when it does not run forward.
  var workdayWindow: Range<Int>? {
    guard let start = workdayStartMinutes, let end = workdayEndMinutes, end > start else {
      return nil
    }
    return start..<end
  }

  /// The Today page for the current clock: the day's list with its lead, the
  /// facts line, and the overbooked decision (``LorvexCalmToday``).
  /// Recomputed on every read, so a view inside a per-minute `TimelineView`
  /// advances a running time without a reload.
  var calmToday: LorvexCalmToday {
    calmToday(at: now())
  }

  func calmToday(at tick: Date) -> LorvexCalmToday {
    LorvexCalmToday.build(
      tasks: snapshot.today.tasks,
      events: todayScheduleEvents,
      doneToday: doneTodayCount,
      nowMinutes: todayMinutes(at: tick),
      logicalDay: logicalTodayString,
      workingHours: workdayWindow, now: todayInstant(at: tick))
  }

  func todayWorkCue(for page: LorvexCalmToday, at tick: Date) -> TodayWorkCue? {
    guard let agenda = todayAgenda, !agenda.truncated else { return nil }
    return TodayWorkCue.resolve(
      page: page, blocked: snapshot.blockedTaskIDs,
      events: agenda.eventsOccurring(on: logicalTodayString), day: logicalTodayString,
      nowMinutes: todayMinutes(at: tick), now: todayInstant(at: tick))
  }

  func changeTodayStep(_ step: TaskChecklistItem) async -> TaskChecklistItem? {
    let tick = now()
    let page = calmToday(at: tick)
    guard selectedTab == .today, routePath.isEmpty, !taskIsMutating(step.taskID),
      let cue = todayWorkCue(for: page, at: tick), let task = cue.featuredItem(in: page)?.task,
      cue.allowsStepChange(step, in: task)
    else { return nil }
    return await toggleChecklistItem(step)
  }

  func openUpcomingTask(_ cue: TodayWorkCue) {
    let tick = now()
    guard selectedTab == .today, routePath.isEmpty,
      case .task(let id) = cue.upcoming?.destination, !taskIsMutating(id),
      let live = todayWorkCue(for: calmToday(at: tick), at: tick),
      live.taskID == cue.taskID, live.upcoming?.destination == .task(id)
    else { return }
    openTaskRouteOnCurrentStack(id)
  }

  func openTodayWork(_ cue: TodayWorkCue) async {
    let tick = now()
    guard selectedTab == .today, routePath.isEmpty, !taskIsMutating(cue.taskID),
      let live = todayWorkCue(for: calmToday(at: tick), at: tick),
      live.taskID == cue.taskID, live.action == cue.action
    else { return }
    if cue.action == .start {
      guard await startTask(cue.taskID), selectedTab == .today, routePath.isEmpty else { return }
    }
    openTaskRouteOnCurrentStack(cue.taskID)
  }

  /// True once the lists have loaded and none holds an open task: an empty
  /// Today then means an empty app, not a free day with work waiting elsewhere.
  var hasNoOpenTasks: Bool {
    guard let lists = lists?.lists else { return false }
    return lists.allSatisfy { $0.openCount == 0 }
  }

  enum EmptyDayEntry { case quiet, firstTask, plan }

  /// A free day gets a different entry point from an empty workspace.
  /// While counts are loading, neither action has enough context.
  var emptyDayEntry: EmptyDayEntry {
    guard isSetupCompleted, doneTodayTasks.isEmpty, lists != nil else { return .quiet }
    return hasNoOpenTasks ? .firstTask : .plan
  }

  /// The day strip's segments: timed meetings, and timed tasks (the one whose
  /// time contains the clock in full accent, finished ones green).
  func todayStripSegments(in schedule: [LorvexTodayTimelineItem], now: Int?) -> [LorvexDayStrip.Segment] {
    schedule.compactMap { item in
      guard let start = item.startMinutes, let end = item.endMinutes, end > start else {
        return nil
      }
      switch item.kind {
      case .event(let event):
        return event.allDay ? nil : .init(kind: .meeting, start: start, end: end)
      case .task(let task):
        let kind: LorvexDayStrip.Kind =
          task.status == .completed
          ? .done : (now.map { (start..<end).contains($0) } == true ? .current : .task)
        return .init(kind: kind, start: start, end: end)
      case .now:
        return nil
      }
    }
  }

  /// The span the day strip draws: the working hours (8:00–19:00 until they
  /// load), widened to whole hours around anything timed outside them, so no
  /// segment is cut off at the strip's ends.
  func todayStripRange(for segments: [LorvexDayStrip.Segment]) -> ClosedRange<Int> {
    let start = min(workdayWindow?.lowerBound ?? 8 * 60, segments.map(\.start).min() ?? .max)
    let end = max(workdayWindow?.upperBound ?? 19 * 60, segments.map(\.end).max() ?? 0)
    let lower = start / 60 * 60
    let upper = min((end + 59) / 60 * 60, 24 * 60)
    return lower...max(upper, lower + 60)
  }

  /// Refresh the done-today tasks and count from the canonical completed-today
  /// set, the same product-day-bounded query the widgets count. A failed read
  /// keeps the last value: the Done section is a record, not a reason to raise
  /// an error.
  func loadDoneTodayCount() async {
    guard let tasks = try? await core.loadCompletedTodayTasks() else { return }
    doneTodayCount = tasks.count
    doneTodayTasks = tasks
  }

  /// Load the working hours for Today's overbooked decision, the day strip,
  /// and the Plan week's load.
  func loadWorkdayWindow() async {
    let hours = await loadWorkingHoursPreference()
    workdayStartMinutes = lorvexMinutesSinceMidnight(hours.start)
    workdayEndMinutes = lorvexEndMinutesSinceMidnight(hours.end)
  }
}
