import LorvexCore
import SwiftUI

/// A connected run of occupied minutes. Only the phone's narrow seven-day
/// grid replaces the individual lanes. Day and Agenda retain every entry.
struct MobileCalendarWeekOverlap: Identifiable {
  enum Entry: Identifiable {
    case event(CalendarGridTimedBlock)
    case task(CalendarGridTaskBlock)

    var id: String {
      switch self {
      case .event(let block): block.id
      case .task(let block): block.id
      }
    }

    var start: Int {
      switch self {
      case .event(let block): block.startMin
      case .task(let block): block.startMin
      }
    }

    var end: Int {
      switch self {
      case .event(let block): block.endMin
      case .task(let block): block.endMin
      }
    }

    var drawnEnd: Int {
      switch self {
      case .event(let block): block.drawnEndMin
      case .task(let block): block.drawnEndMin
      }
    }

    var title: String {
      switch self {
      case .event(let block): block.event.title
      case .task(let block): block.task.title
      }
    }
  }

  let date: Date
  let dayKey: String
  let start: Int
  private(set) var end: Int
  private(set) var drawnEnd: Int
  private(set) var entries: [Entry]

  var id: String { "\(dayKey).\(start)" }

  private var precedingGap = 0
  private var followingGap = 0

  /// Enlarge the target of a brief conflict without lengthening its drawing
  /// or covering another item. Neighbouring groups each get half the gap.
  func hitPadding(hourHeight: CGFloat) -> (top: CGFloat, bottom: CGFloat) {
    let required = max(0, 44 - CGFloat(drawnEnd - start) * hourHeight / 60)
    let above = CGFloat(precedingGap) * hourHeight / 120
    let below = CGFloat(followingGap) * hourHeight / 120
    let top = min(above, max(required / 2, required - below))
    return (top, min(below, required - top))
  }

  /// Include singles in the scan to find the free space on either side.
  /// Use actual minutes for membership, never the minimum drawing height.
  static func groups(in day: CalendarGridDay) -> [Self] {
    let blocks = day.timedBlocks.map(Entry.event) + day.taskBlocks.map(Entry.task)
    var groups: [Self] = []
    for entry in ordered(blocks) {
      if let last = groups.indices.last, entry.start < groups[last].end {
        groups[last].end = max(groups[last].end, entry.end)
        // A nested meeting never extends the occupied interval for its own label.
        groups[last].drawnEnd = max(groups[last].drawnEnd, entry.end)
        groups[last].entries.append(entry)
      } else {
        groups.append(
          Self(
            date: day.date, dayKey: day.dayKey, start: entry.start, end: entry.end,
            drawnEnd: entry.drawnEnd, entries: [entry]))
      }
    }
    for index in groups.indices where groups[index].entries.count > 1 {
      let previous = index == 0 ? 0 : groups[index - 1].drawnEnd
      let next = index + 1 == groups.count ? 1440 : groups[index + 1].start
      groups[index].precedingGap = max(0, groups[index].start - previous)
      groups[index].followingGap = max(0, next - groups[index].drawnEnd)
    }
    return groups.filter { $0.entries.count > 1 }
  }

  private static func ordered(_ entries: [Entry]) -> [Entry] {
    entries.sorted {
      if $0.start != $1.start { return $0.start < $1.start }
      if $0.end != $1.end { return $0.end < $1.end }
      return $0.id < $1.id
    }
  }

  /// Follow completion and sync while the sheet is open. A remaining
  /// entry still belongs in the list if its neighbour was just deleted.
  func current(in day: CalendarGridDay) -> [Entry] {
    let ids = Set(entries.map(\.id))
    let current = day.timedBlocks.map(Entry.event) + day.taskBlocks.map(Entry.task)
    return Self.ordered(current.filter { ids.contains($0.id) && $0.start < end && $0.end > start })
  }

  static var title: String {
    String(
      localized: "calendar.week.overlap", defaultValue: "Overlapping plans",
      table: "Localizable", bundle: MobileL10n.bundle)
  }

  func label(calendar: Calendar) -> String {
    let tasks = entries.filter { if case .task = $0 { true } else { false } }.count
    let counts = MobileCalendarCounts.label(events: entries.count - tasks, tasks: tasks)
    let time = lorvexClockRangeLabel(startMinutes: start, endMinutes: end)
    return MobileCalendarBlockLabel.appendingDay(
      [Self.title, counts, time].joined(separator: ", "), of: date, calendar: calendar)
  }
}

/// Reuse the grid's arrays on a quiet day, when the page is too wide
/// to need grouping, or when a caller cannot present the chooser.
struct MobileCalendarWeekLayout {
  let events: [CalendarGridTimedBlock]
  let tasks: [CalendarGridTaskBlock]
  let overlaps: [MobileCalendarWeekOverlap]

  init(day: CalendarGridDay, dayCount: Int, width: CGFloat, canOpen: Bool) {
    guard canOpen, dayCount == 7, width > 0, width < LorvexDesign.CalendarMetrics.compactLaneWidth,
      day.timedBlocks.contains(where: { $0.laneCount > 1 }) || day.taskBlocks.contains(where: { $0.laneCount > 1 })
    else {
      events = day.timedBlocks
      tasks = day.taskBlocks
      overlaps = []
      return
    }
    events = day.timedBlocks.filter { $0.laneCount == 1 }
    tasks = day.taskBlocks.filter { $0.laneCount == 1 }
    overlaps = MobileCalendarWeekOverlap.groups(in: day)
  }
}
