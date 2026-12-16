import Foundation

/// An action on Today's lead task. A future time stays in the schedule. Only
/// work the person started or planned for the current time comes to the top.
public struct TodayWorkCue: Equatable, Sendable {
  public enum Action: Equatable, Sendable {
    case start
    case resume
    /// A result is waiting. Opening it must never implicitly start the task.
    case reviewReply
    case reviewConflict(event: String)

    public var systemImage: String {
      switch self {
      case .start, .resume: "play.fill"
      case .reviewReply: "text.bubble"
      case .reviewConflict: "calendar"
      }
    }
  }

  public struct UpcomingEvent: Equatable, Sendable {
    public let id: CalendarTimelineEvent.ID
    public let title: String
    public let minutesAway: Int
  }

  public let taskID: LorvexTask.ID
  public let action: Action
  public let upcoming: UpcomingEvent?

  /// Match the order in the editor, even when a sync delivered rows out of order.
  public static func nextStep(in task: LorvexTask) -> TaskChecklistItem? {
    task.checklistItems.lazy.filter { $0.completedAt == nil }.min { $0.position < $1.position }
  }

  /// A tap belongs to a specific step and version. A refresh may have already
  /// advanced the checklist, changed its instructions, or handed off the task.
  public func allowsStepChange(_ step: TaskChecklistItem, in task: LorvexTask) -> Bool {
    guard action == .resume, taskID == step.taskID, task.id == taskID,
      task.status == .inProgress, task.checklistItems.contains(step) else { return false }
    return step.completedAt != nil || Self.nextStep(in: task) == step
  }

  public var bringsTaskToTop: Bool {
    switch action {
    case .start, .resume, .reviewReply: true
    case .reviewConflict: false
    }
  }

  /// The agenda and widgets can still show an assistant's reserved time.
  /// Only the personal action skips it, preserving the order of all other work.
  public static func resolve(
    page: LorvexCalmToday, blocked: Set<LorvexTask.ID>,
    events: [CalendarTimelineEvent], day: String, nowMinutes: Int?, now: Date? = nil
  ) -> Self? {
    var candidate = page.lead
    if candidate?.task.delegation?.state == .assistant {
      let available = page.items.filter { $0.task.delegation?.state != .assistant }
      candidate = TodayLead.lead(
        in: available, nowMinutes: nowMinutes, time: \.time,
        isStarted: { $0.task.status == .inProgress }).map { available[$0.index] }
    }
    return resolve(lead: candidate, blocked: blocked, events: events, day: day, nowMinutes: nowMinutes, now: now)
  }

  /// Select by the action's id. The clock's lead can be a different task.
  public func featuredItem(in page: LorvexCalmToday) -> LorvexCalmToday.Item? {
    guard bringsTaskToTop else { return nil }
    return page.items.first { $0.id == taskID }
  }

  public static func resolve(
    lead: LorvexCalmToday.Item?, blocked: Set<LorvexTask.ID>,
    events: [CalendarTimelineEvent], day: String, nowMinutes: Int?, now: Date? = nil
  ) -> Self? {
    guard let lead, let nowMinutes, lead.task.status.isActionable,
      lead.task.delegation?.state != .assistant else { return nil }
    let clock = CalendarAgendaClock(day: day, events: events)
    // Known instants distinguish the two readings of an autumn clock. A
    // caller supplying only a civil clock uses its first reading.
    let position = clock.dayStart != nil ? now.map(clock.position(instant:)) : nil
    let current = position ?? clock.position(minute: nowMinutes)
    let block = lead.time.flatMap { time -> Range<Double>? in
      let start = clock.position(minute: time.lowerBound)
      let end = clock.position(minute: time.upperBound)
      return start < end ? start..<end : nil
    }
    let isStarted = lead.task.status == .inProgress
    let isCurrent = block?.contains(current) == true
    let isFuture = block.map { $0.lowerBound > current } ?? false
    guard isStarted || isCurrent || isFuture else { return nil }

    var occupied = false
    var next: (start: Double, event: CalendarTimelineEvent)?
    var conflict: (start: Double, title: String)?
    for event in events where event.occurrenceState != .cancelled && !event.allDay && event.occurs(on: day) {
      guard let interval = clock.eventInterval(event, on: day) else { continue }
      let (start, end) = interval
      if start > current, next.map({ start < $0.start }) ?? true {
        next = (start, event)
      }
      guard end > current, end > start else { continue }
      if start <= current { occupied = true }
      if let block, max(current, block.lowerBound, start) < min(block.upperBound, end),
        conflict.map({ start < $0.start }) ?? true {
        conflict = (start, event.title)
      }
    }

    if let conflict, occupied || (!isStarted && isFuture) {
      return Self(taskID: lead.id, action: .reviewConflict(event: conflict.title), upcoming: nil)
    }
    guard !occupied, isStarted || isCurrent else { return nil }
    let hasReply = lead.task.delegation?.state == .returned
    guard hasReply || isStarted || !blocked.contains(lead.id) else { return nil }
    let upcoming = next.map { UpcomingEvent(id: $0.event.id, title: $0.event.title, minutesAway: Int(ceil($0.start - current))) }
    let action: Action = hasReply ? .reviewReply : (isStarted ? .resume : .start)
    return Self(taskID: lead.id, action: action, upcoming: upcoming)
  }
}

extension CalendarAgendaClock {
  /// Elapsed coordinates on the agenda. A start-only event counts as the next
  /// appointment, but supplies no end from which to infer an occupied interval.
  fileprivate func eventInterval(_ event: CalendarTimelineEvent, on day: String) -> (Double, Double)? {
    if let projection = event.projection, dayStart != nil {
      let start = position(instant: projection.start)
      return (start, projection.end.map(position(instant:)) ?? start)
    }
    if event.dayPart(on: day) == .middleDay {
      return (position(minute: 0), position(minute: 1440))
    }
    guard let span = event.clockSpan(on: day) else { return nil }
    let start = position(minute: span.start)
    return (start, span.end.map(position(minute:)) ?? start)
  }
}
