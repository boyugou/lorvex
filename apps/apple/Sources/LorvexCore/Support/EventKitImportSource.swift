#if canImport(EventKit)
  @preconcurrency import EventKit
  import Foundation

  /// Read-only operations shared by the two calendar adapters and their test doubles.
  public protocol EventKitImportSource {
    func events(matching predicate: NSPredicate) -> [EKEvent]
    func predicateForEvents(withStart startDate: Date, end endDate: Date, calendars: [EKCalendar]?)
      -> NSPredicate
    func calendarItems(withExternalIdentifier externalIdentifier: String) -> [EKCalendarItem]
  }

  extension EKEventStore: EventKitImportSource {}

  extension EventKitImportSource {
    /// EventKit limits each query to four years. Process one batch at a time
    /// without moving live events across actor boundaries.
    public func forEachImportCandidate(
      from start: Date, to end: Date, lorvexCalendarID: String?, filter: EventKitCalendarFilter,
      visit: (EKEvent, _ legacyBase: String?) -> Void
    ) {
      var windowStart = start
      let chunk: TimeInterval = 4 * 365 * 24 * 3600
      while windowStart < end {
        let windowEnd = min(windowStart.addingTimeInterval(chunk), end)
        let predicate = predicateForEvents(withStart: windowStart, end: windowEnd, calendars: nil)
        var legacyKeys = EventKitLegacyKeys()
        for event in events(matching: predicate) {
          let id = event.calendar?.calendarIdentifier
          if let lorvexCalendarID, id == lorvexCalendarID { continue }
          // The dedicated calendar ID may be unknown on another device. Its
          // synced events still carry the write-back marker in their notes.
          if event.notes?.contains(EventKitImport.markerPrefix) == true { continue }
          guard filter.allows(calendarID: id), event.startDate != nil else { continue }
          if let external = event.calendarItemExternalIdentifier, !external.isEmpty {
            let base = legacyKeys.resolve(external, calendarID: id, recurring: event.hasRecurrenceRules) {
              calendarItems(withExternalIdentifier: external)
            }
            visit(event, base)
          } else {
            visit(event, EventKitImport.stableKey(for: event))
          }
        }
        windowStart = windowEnd
      }
    }
  }

  /// Old mirror rows lacked the calendar ID. Cache the candidate IDs, never
  /// the first event's verdict. Copies on different calendars can share a UID.
  /// Scope the cache to one query so a new fetch sees moves and deletions.
  struct EventKitLegacyKeys {
    private var seriesCalendars: [String: Set<String>] = [:]

    mutating func resolve(
      _ external: String, calendarID: String?, recurring: Bool, matches: () -> [EKCalendarItem]
    ) -> String? {
      let ids: Set<String>
      if let cached = seriesCalendars[external] {
        ids = cached
      } else {
        ids = Set(matches().compactMap { $0.calendar?.calendarIdentifier })
        if recurring { seriesCalendars[external] = ids }
      }
      return ids.count == 1 && ids.first == calendarID ? external : nil
    }
  }
#endif
