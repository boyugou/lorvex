import GRDB
import LorvexDomain

extension CalendarTimelineQueries {
  /// One title per stable event or series segment of Lorvex's own in the same
  /// projected calendar window as the UI. The system's calendar puts its events
  /// in the system's search itself. Search does not need display order or the
  /// metadata from a second read of each canonical row.
  public static func getCalendarSearchIndexRows(
    _ db: Database, from: String, to: String, anchorTimezone: String
  ) throws -> [(eventID: String, title: String)] {
    let items = try projectedWindow(
      db, from: from, to: to, accessMode: .off, anchorTimezone: anchorTimezone)
    var titles: [String: String] = [:]
    var replacementSeries: Set<String> = []
    for item in items {
      if item.occurrenceState == .replacement {
        replacementSeries.insert(item.eventId)
      } else {
        titles[item.eventId] = item.title
      }
    }
    // If only edited occurrences are visible, use the owning series' title.
    // Resolve it in the same read transaction and keep the visibility check.
    for id in replacementSeries where titles[id] == nil {
      titles[id] = try getCalendarEvent(db, id: id)?.title
    }
    return titles.sorted { $0.key < $1.key }.map { (eventID: $0.key, title: $0.value) }
  }
}
