import Foundation

/// The events people can find in the system's search: those of Lorvex's own from half a year back
/// to a year ahead.
extension LorvexCalendarServicing {
  private func bounds(around today: String) -> (from: String, to: String) {
    (
      LorvexDateFormatters.ymdUTCAddingDays(today, days: -183) ?? today,
      LorvexDateFormatters.ymdUTCAddingDays(today, days: 365) ?? today
    )
  }

  public func findableEvents(today: String) async throws -> [CalendarSearchIndexEntry] {
    let (from, to) = bounds(around: today)
    return try await loadCalendarSearchIndex(from: from, to: to)
  }

  /// The occurrence a result opens: the first that ends today or later, or else the last one. An
  /// event with none in the days that are searched opens on the day it is stored with. `nil` when it
  /// is gone.
  public func foundOccurrence(ofEvent id: String, today: String) async throws -> CalendarTimelineEvent? {
    let (from, to) = bounds(around: today)
    let occurrences = try await loadCalendarTimeline(from: from, to: to).events
      .filter { $0.eventID == id }
      .sorted { ($0.startDate, $0.startTime ?? "") < ($1.startDate, $1.startTime ?? "") }
    if let occurrence = occurrences.first(where: { ($0.endDate ?? $0.startDate) >= today }) ?? occurrences.last {
      return occurrence
    }
    return try await getCalendarEvent(id: id)
  }
}
