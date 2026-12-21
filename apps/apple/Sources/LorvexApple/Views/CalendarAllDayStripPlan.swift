import Foundation
import LorvexCore

/// Reserve a single continuous lane for each multi-day occurrence before
/// filling the remaining space with individual events, tasks and overflow.
struct CalendarAllDayBands {
  struct Band: Identifiable {
    let span: CalendarAllDaySpans.Span
    let row: Int
    var id: String { span.id }

    func rangeLabel(timeZone: TimeZone) -> String {
      guard let start = PlannedDayBridge.displayDate(forLogicalDay: span.event.startDate, timeZone: timeZone),
        let end = PlannedDayBridge.displayDate(forLogicalDay: span.event.lastOccupiedDay, timeZone: timeZone)
      else { return "" }
      return LorvexDateFormatters.range(from: start, to: end, template: "yMMMd", timeZone: timeZone)
    }
  }

  struct Reservation {
    fileprivate var lanes: [Int: String] = [:]
    var ids: Set<String> { Set(lanes.values) }

    // If a span starts in a lower lane and outlasts the one above it,
    // keep that lane and let single-day entries fill the space above.
    func insertingSpaces<Item>(in singles: [Item], space: Item) -> [Item] {
      guard !lanes.isEmpty else { return singles }
      var remaining = singles.makeIterator()
      let height = max(singles.count + lanes.count, (lanes.keys.max() ?? -1) + 1)
      return (0..<height).map { lanes[$0] == nil ? (remaining.next() ?? space) : space }
    }
  }

  let bands: [Band]
  let reservations: [Reservation]

  init<Day>(days: [Day], events: KeyPath<Day, [CalendarTimelineEvent]>, count: (Day) -> Int, cap: Int) {
    var reserved = Array(repeating: Reservation(), count: days.count)
    var placed: [Band] = []
    let rows = CalendarAllDaySpans.rows(eventsByDay: days.map { $0[keyPath: events] })
    for (row, spans) in rows.prefix(cap).enumerated() {
      for span in spans {
        // Leave the last lane for +N wherever a busy day needs it.
        // A span that can't fit remains available as per-day entries.
        if row == cap - 1 && span.columns.contains(where: { count(days[$0]) > cap }) { continue }
        for index in span.columns { reserved[index].lanes[row] = span.event.id }
        placed.append(Band(span: span, row: row))
      }
    }
    bands = placed
    reservations = reserved
  }
}

struct CalendarAllDayStripPlan {
  struct Column: Identifiable {
    enum Cell: Equatable {
      case space
      case event(Int)
      case task(Int)
      case overflow
    }

    let day: CalendarGridDay
    var id: String { day.id }
    let cells: [Cell]
    let hiddenEvents: [CalendarTimelineEvent]
    let hiddenTasks: [LorvexTask]
    var hasStops: Bool { cells.contains { $0 != .space } }

    init(day: CalendarGridDay, cap: Int, reservation: CalendarAllDayBands.Reservation) {
      self.day = day
      let spanned = reservation.ids
      let events = day.allDayEvents.indices.filter { !spanned.contains(day.allDayEvents[$0].id) }
      let shown = CalendarAllDayRows.shown(events: day.allDayEvents.count, tasks: day.scheduledTasks.count, cap: cap)
      let count = shown.events - spanned.count
      hiddenEvents = events.dropFirst(count).map { day.allDayEvents[$0] }
      hiddenTasks = Array(day.scheduledTasks.dropFirst(shown.tasks))
      var singles = events.prefix(count).map(Cell.event) + day.scheduledTasks.indices.prefix(shown.tasks).map(Cell.task)
      if !hiddenEvents.isEmpty || !hiddenTasks.isEmpty { singles.append(.overflow) }
      cells = reservation.insertingSpaces(in: singles, space: .space)
    }
  }

  let layout: CalendarAllDayBands
  let columns: [Column]
  let rows: Int

  init(days: [CalendarGridDay], cap: Int) {
    let cap = max(CalendarAllDayRows.minimumRows, cap)
    rows = CalendarAllDayRows.rows(itemCounts: days.map(\.allDayItemCount), cap: cap)
    let plan = CalendarAllDayBands(days: days, events: \.allDayEvents, count: { $0.allDayItemCount }, cap: cap)
    layout = plan
    columns = days.indices.map { Column(day: days[$0], cap: cap, reservation: plan.reservations[$0]) }
  }
}

struct CalendarMonthWeekPlan {
  struct Cell {
    let entries: [CalendarMonthGridEntry?]
    let overflow: Int
  }

  let layout: CalendarAllDayBands
  let cells: [Cell]

  init(week: [CalendarMonthGridDay], cap: Int) {
    let plan = CalendarAllDayBands(
      days: week, events: \.events,
      count: { $0.events.count + $0.scheduledTasks.count + $0.timedTasks.count }, cap: cap)
    layout = plan
    cells = week.indices.map { index in
      let day = week[index]
      let reservation = plan.reservations[index]
      let spanning = reservation.ids
      let entries = day.entries.filter { entry in
        if case .event(let event) = entry { return !spanning.contains(event.id) }
        return true
      }
      let chips = CalendarMonthGridModel.chips(for: entries, maxVisible: cap - spanning.count)
      return Cell(
        entries: reservation.insertingSpaces(in: chips.visible.map(Optional.some), space: nil),
        overflow: chips.overflowCount)
    }
  }
}
