import Foundation
import LorvexStore

/// One day of a calendar search's results: the events the search found that
/// start on that day, in the order the agenda lists a day
/// (``Swift/Sequence/sortedForAgenda(on:)``).
public struct CalendarSearchDay: Identifiable, Equatable, Sendable {
  /// The day as `yyyy-MM-dd`.
  public let key: String
  public let events: [CalendarTimelineEvent]

  public var id: String { key }

  public init(key: String, events: [CalendarTimelineEvent]) {
    self.key = key
    self.events = events
  }

  /// The days a search lists for the `events` it found: one day per start
  /// date. Days from today on come first, earliest first, so the next match
  /// leads; days before today follow, most recent first. A repeating event is
  /// one row, on its next occurrence from today on
  /// (``CalendarTimelineEvent/movedToNextOccurrence(from:)``), or on its first
  /// day when it has none left.
  ///
  /// - Parameter todayKey: the logical today as `yyyy-MM-dd`.
  public static func days(
    for events: [CalendarTimelineEvent], todayKey: String, projectSeries: Bool = true
  ) -> [CalendarSearchDay] {
    let rows = projectSeries ? events.map { $0.movedToNextOccurrence(from: todayKey) } : events
    let eventsByDay = Dictionary(grouping: rows, by: \.startDate)
    let keys = eventsByDay.keys.sorted()
    let ordered = keys.filter { $0 >= todayKey } + keys.filter { $0 < todayKey }.reversed()
    return ordered.map { key in
      CalendarSearchDay(key: key, events: (eventsByDay[key] ?? []).sortedForAgenda(on: key))
    }
  }
}

extension LorvexCalendarServicing {
  /// Resolve representative results for UI search from the same projected
  /// occurrences as the grid. A stored provider row can describe a whole
  /// batch of observed dates; its first cached date is not necessarily next.
  /// Keep the result as a raw series when no occurrence in range is available.
  public func resolveCalendarSearchSeries(
    _ events: [CalendarTimelineEvent], todayKey: String
  ) async -> [CalendarTimelineEvent] {
    let unresolved = Set(events.filter { $0.isRecurring && $0.seriesID == nil }.map(\.eventID))
    guard !unresolved.isEmpty, let through = LorvexDateFormatters.ymdUTCAddingDays(todayKey, days: 62),
      let timeline = try? await loadCalendarTimeline(from: todayKey, to: through)
    else { return events }
    let matchingIDs = Set(events.map(\.id))
    var projectedReplacements: [String: CalendarTimelineEvent] = [:]
    var firstBySeries: [String: CalendarTimelineEvent] = [:]
    for occurrence in timeline.events where occurrence.startDate >= todayKey {
      if occurrence.occurrenceState == .replacement {
        // A scoped edit can change the indexed fields. Use the search index's
        // result for that row instead of assuming it matched its series' query.
        guard matchingIDs.contains(occurrence.id) else { continue }
        projectedReplacements[occurrence.id] = occurrence
      }
      guard unresolved.contains(occurrence.eventID) else { continue }
      if firstBySeries[occurrence.eventID] == nil { firstBySeries[occurrence.eventID] = occurrence }
    }
    let projected = events.map { event in
      if let replacement = projectedReplacements[event.id] { return replacement }
      guard event.isRecurring, event.seriesID == nil else { return event }
      if let first = firstBySeries[event.eventID] { return first }
      let estimated = event.movedToNextOccurrence(from: todayKey)
      // An estimate inside the loaded window could be an exception or an
      // occurrence that isn't in the provider cache. Only extrapolate
      // Lorvex-owned rules beyond the bounded projection.
      return event.editable && estimated.startDate > through ? estimated : event
    }
    var seen: Set<String> = []
    return projected.filter { seen.insert($0.id).inserted }
  }
}

extension CalendarTimelineEvent {
  /// A repeating series that a search found as its stored row, which holds the
  /// series' first day, moved to the series' first occurrence on or after
  /// `todayKey`: its dates and its recurrence slot are that occurrence's, and
  /// every other field is the series'. An event that does not repeat, one that
  /// is already one occurrence of a series, one whose first day is not before
  /// `todayKey`, one that has no occurrence left, and one whose rule cannot be
  /// read are returned as they are.
  ///
  /// - Parameter todayKey: the logical today as `yyyy-MM-dd`.
  public func movedToNextOccurrence(from todayKey: String) -> CalendarTimelineEvent {
    guard isRecurring, seriesID == nil, startDate < todayKey,
      let rule = recurrenceRule, !rule.isEmpty,
      let next = try? CalendarRecurrence.firstOccurrenceOnOrAfter(
        recurrenceJson: rule, baseDateYmd: startDate, targetDateYmd: todayKey),
      next != startDate,
      let first = LorvexDateFormatters.ymdUTC.date(from: startDate),
      let shifted = LorvexDateFormatters.ymdUTC.date(from: next)
    else { return self }
    var moved = self
    moved.startDate = next
    moved.occurrenceDate = next
    if let endDate, let end = LorvexDateFormatters.ymdUTC.date(from: endDate) {
      let span = end.timeIntervalSince(first)
      moved.endDate = LorvexDateFormatters.ymdUTC.string(from: shifted.addingTimeInterval(span))
    }
    return moved
  }
}

extension CalendarTimelineEvent {
  /// Explain the first term missing from the visible title and place. Only
  /// quote what this occurrence exposes, never another copy or the series.
  public func searchExcerpt(for query: String) -> LorvexTaskSearchMatch? {
    guard !query.isEmpty else { return nil }
    for word in query.split(whereSeparator: \.isWhitespace) {
      let term = String(word)
      if title.containsSearchTerm(term) || location?.containsSearchTerm(term) == true { continue }
      if let personName, let match = LorvexTaskSearchMatch.excerpt(of: term, in: personName, field: .person) {
        return match
      }
      if let notes, let match = LorvexTaskSearchMatch.excerpt(of: term, in: notes, field: .notes) {
        return match
      }
    }
    return nil
  }
}

/// Keep a response tied to the query and scope that produced it. Between
/// a field change and the next task starting, even a single frame of old
/// rows would show the wrong matches and expose the wrong edit actions.
public struct CalendarSearchResponse<Key: Equatable, Day> {
  public enum Outcome {
    case loaded([Day])
    case failed
  }

  private let key: Key
  private let outcome: Outcome

  public init(key: Key, days: [Day]?) {
    self.key = key
    self.outcome = days.map(Outcome.loaded) ?? .failed
  }

  public func current(for key: Key) -> Outcome? {
    key == self.key ? outcome : nil
  }
}
