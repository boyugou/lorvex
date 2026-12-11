import Foundation
import LorvexDomain

/// Day-clipped, lane-assigned representation of a timed event for one day
/// column. `startMin`/`endMin` are minutes-from-midnight within that column.
public struct CalendarGridTimedBlock: Identifiable, Equatable, Sendable {
  public let event: CalendarTimelineEvent
  public let startMin: Int
  public let endMin: Int
  /// The minute the block is drawn to: `endMin`, or a later minute when the
  /// block is shorter than the grid's minimum height and nothing starts within
  /// that window below it. Geometry only; the times the block reports and its
  /// gestures act on are `startMin`/`endMin`.
  public let drawnEndMin: Int
  public let lane: Int
  public let laneCount: Int
  /// Stable per-piece identity (event id + day key + clock-piece index when
  /// split at an offset change). Every piece still opens the same event.
  public let id: String
  /// Which part of the event this block draws: all of it, or the first or
  /// last day of an event shorter than a day that runs past midnight. An event
  /// of a day or more has no timed blocks, so no block draws a middle day.
  public let part: CalendarEventDayPart
  /// Present when the block needs an offset to distinguish its clock. The
  /// minute interval is just this piece; the event retains its true endpoints.
  public let clockSegment: CalendarWallClockSegment?

  public var canEditOnGrid: Bool {
    event.editable && !event.allDay && !event.supportsScopedMutation && !event.isMultiDay
      && !event.crossesClockChange
  }

  public init(
    event: CalendarTimelineEvent,
    startMin: Int,
    endMin: Int,
    drawnEndMin: Int? = nil,
    lane: Int,
    laneCount: Int,
    id: String,
    part: CalendarEventDayPart = .whole,
    clockSegment: CalendarWallClockSegment? = nil
  ) {
    self.event = event
    self.startMin = startMin
    self.endMin = endMin
    self.drawnEndMin = drawnEndMin ?? endMin
    self.lane = lane
    self.laneCount = laneCount
    self.id = id
    self.part = part
    self.clockSegment = clockSegment
  }
}

/// A timed task placed on the time axis of one day column: the task, its time
/// on that day in minutes from midnight, and the overlap lane it shares with
/// the day's timed events.
public struct CalendarGridTaskBlock: Identifiable, Equatable, Sendable {
  public let task: LorvexTask
  public let startMin: Int
  public let endMin: Int
  /// The minute the block is drawn to: `endMin`, or a later minute when the
  /// block is shorter than the grid's minimum height and nothing starts within
  /// that window below it. Geometry only; the times the block reports and its
  /// gestures act on are `startMin`/`endMin`.
  public let drawnEndMin: Int
  public let lane: Int
  public let laneCount: Int
  /// Stable per-column identity (task id + day key).
  public let id: String

  public init(
    task: LorvexTask,
    startMin: Int,
    endMin: Int,
    drawnEndMin: Int? = nil,
    lane: Int,
    laneCount: Int,
    id: String
  ) {
    self.task = task
    self.startMin = startMin
    self.endMin = endMin
    self.drawnEndMin = drawnEndMin ?? endMin
    self.lane = lane
    self.laneCount = laneCount
    self.id = id
  }

  public var minutes: Int { endMin - startMin }

  /// True once the task is completed: the block stays on the grid as the day's
  /// record but no longer counts as load.
  public var isDone: Bool { task.status == .completed }
}

/// All positioned + all-day content for a single visible day column.
public struct CalendarGridDay: Identifiable, Equatable, Sendable {
  public let date: Date
  /// `yyyy-MM-dd` key matching `CalendarTimelineEvent.startDate`.
  public let dayKey: String
  public let timedBlocks: [CalendarGridTimedBlock]
  /// The all-day strip's events, by title: the all-day events on this day and
  /// the timed events of 24 hours or more that take time on it.
  public let allDayEvents: [CalendarTimelineEvent]
  /// Tasks planned (or, unplanned, due) on this day without a time on it; the
  /// all-day strip draws them as pills.
  public let scheduledTasks: [LorvexTask]
  /// The day's timed tasks, in the same lanes as `timedBlocks`.
  public let taskBlocks: [CalendarGridTaskBlock]
  public var id: String { dayKey }

  public init(
    date: Date,
    dayKey: String,
    timedBlocks: [CalendarGridTimedBlock],
    allDayEvents: [CalendarTimelineEvent],
    scheduledTasks: [LorvexTask],
    taskBlocks: [CalendarGridTaskBlock] = []
  ) {
    self.date = date
    self.dayKey = dayKey
    self.timedBlocks = timedBlocks
    self.allDayEvents = allDayEvents
    self.scheduledTasks = scheduledTasks
    self.taskBlocks = taskBlocks
  }

  /// True when nothing sits on the time axis or in the all-day strip.
  public var isEmpty: Bool {
    timedBlocks.isEmpty && taskBlocks.isEmpty && allDayEvents.isEmpty && scheduledTasks.isEmpty
  }

  /// The first minute a block starts on this day, events and tasks alike. The
  /// last day of an event that began the day before is drawn from midnight but
  /// does not start there, so it does not count: an overnight event would
  /// otherwise make every day it ends on start at 00:00.
  public var earliestBlockStart: Int? {
    (timedBlocks.filter { $0.part != .lastDay }.map(\.startMin) + taskBlocks.map(\.startMin)).min()
  }
}
