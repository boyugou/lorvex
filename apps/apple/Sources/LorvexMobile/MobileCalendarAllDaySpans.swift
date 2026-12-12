import LorvexCore

/// Packs continuous all-day occurrences into rows in the visible day columns.
/// Identity belongs to the occurrence, so separate days of a recurring
/// series are still separate events.
enum MobileCalendarAllDaySpans {
  struct Span: Identifiable {
    let event: CalendarTimelineEvent
    let columns: Range<Int>

    var id: String { "\(event.id)#\(columns.lowerBound)" }
  }

  static func rows(in days: [CalendarGridDay]) -> [[Span]] {
    let idsByDay = days.map { Set($0.allDayEvents.lazy.filter(\.allDay).map(\.id)) }
    var spans: [Span] = []
    for (index, day) in days.enumerated() {
      for event in day.allDayEvents where event.allDay {
        guard index == 0 || !idsByDay[index - 1].contains(event.id) else { continue }
        var end = index + 1
        while end < days.count && idsByDay[end].contains(event.id) {
          end += 1
        }
        if end > index + 1 {
          spans.append(Span(event: event, columns: index..<end))
        }
      }
    }
    var rows: [[Span]] = []
    for span in spans {
      if let row = rows.firstIndex(where: { ($0.last?.columns.upperBound ?? 0) <= span.columns.lowerBound }) {
        rows[row].append(span)
      } else {
        rows.append([span])
      }
    }
    return rows
  }
}
