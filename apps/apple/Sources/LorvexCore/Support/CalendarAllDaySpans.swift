/// Packs continuous all-day occurrences into rows in the visible day columns.
/// Identity belongs to the occurrence, so separate days of a recurring
/// series are still separate events.
public enum CalendarAllDaySpans {
  public struct Span: Identifiable {
    public let event: CalendarTimelineEvent
    public let columns: Range<Int>

    public var id: String { "\(event.id)#\(columns.lowerBound)" }
  }

  public static func rows(in days: [CalendarGridDay]) -> [[Span]] {
    rows(eventsByDay: days.map(\.allDayEvents))
  }

  public static func rows(eventsByDay: [[CalendarTimelineEvent]]) -> [[Span]] {
    guard eventsByDay.count > 1 else { return [] }
    let idsByDay = eventsByDay.map { Set($0.lazy.filter(\.allDay).map(\.id)) }
    var spans: [Span] = []
    for (index, events) in eventsByDay.enumerated() {
      for event in events where event.allDay {
        guard index == 0 || !idsByDay[index - 1].contains(event.id) else { continue }
        var end = index + 1
        while end < eventsByDay.count && idsByDay[end].contains(event.id) {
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
