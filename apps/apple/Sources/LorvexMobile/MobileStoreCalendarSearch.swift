import Foundation
import LorvexCore

extension MobileStore {
  /// The most events one calendar search returns. A query broad enough to
  /// match more is not a lookup anyone reads to the end.
  static let calendarSearchLimit = 500

  /// Searches every calendar event for `query`, not only the ones in the
  /// loaded window, and returns them as the agenda days the results list shows
  /// (``MobileCalendarAgendaDay/searchResults(_:todayKey:calendar:)``). The
  /// query matches the start of words in an event's title, notes, and
  /// location. A blank query finds nothing; a failed read is shown to the
  /// user and finds nothing.
  func searchCalendarAgenda(
    matching query: String, calendar: Calendar, pastWindow: CalendarTimelineWindow? = nil
  ) async -> [MobileCalendarAgendaDay] {
    let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else { return [] }
    do {
      if let pastWindow {
        return try await searchPastCalendarAgenda(matching: trimmed, calendar: calendar, window: pastWindow)
      }
      let events = try await core.searchCalendarEvents(
        query: trimmed, from: nil, to: nil, limit: Self.calendarSearchLimit)
      let today = logicalTodayString
      let resolved = await core.resolveCalendarSearchSeries(events, todayKey: today)
      try Task.checkCancellation()
      return MobileCalendarAgendaDay.searchResults(calendarDuplicateGrouping.events(resolved),
        todayKey: today, calendar: calendar, projectSeries: false)
    } catch {
      if !Task.isCancelled { await presentUserFacingError(error) }
      return []
    }
  }

  /// Search projected occurrences so an original, a cancelled slot, and a
  /// replacement are treated exactly as they are in the calendar grid.
  private func searchPastCalendarAgenda(
    matching query: String, calendar: Calendar, window: CalendarTimelineWindow
  ) async throws -> [MobileCalendarAgendaDay] {
    var timeline = try await core.loadCalendarTimeline(from: window.from, to: window.to)
    try Task.checkCancellation()
    if timeline.eventKitCache.status != .cached, eventKitEnabled,
      await effectiveCalendarAiAccessMode().includesDetails
    {
      await ingestEventKitWindow(fromDay: window.from, throughDay: window.to)
      try Task.checkCancellation()
      timeline = try await core.loadCalendarTimeline(from: window.from, to: window.to)
    }
    try Task.checkCancellation()
    let terms = query.split(whereSeparator: \.isWhitespace).map(String.init)
    let matches = timeline.events.filter { event in
      guard (window.from...window.to).contains(event.startDate) else { return false }
      let fields = [event.title, event.location, event.notes, event.personName].compactMap { $0 }
      return terms.allSatisfy { term in fields.contains { $0.containsSearchTerm(term) } }
    }
    return MobileCalendarAgendaDay.searchResults(
      calendarDuplicateGrouping.events(matches), todayKey: logicalTodayString, calendar: calendar,
      projectSeries: false)
  }
}
