import Foundation

extension LorvexSystemIntentRunner {
  /// Patch a calendar event: each nil argument leaves its field alone.
  ///
  /// A new start time with no all-day choice makes the event timed, so a time
  /// given to an all-day event is kept rather than ignored. A new start keeps
  /// the event's length. An end time before the start time is on the following
  /// day, since the action has no field for the end day.
  public static func updateCalendarEvent(
    id: CalendarTimelineEvent.ID,
    title: String?,
    startDate: String?,
    startTime: String?,
    endTime: String?,
    allDay: Bool?,
    location: String?,
    notes: String?,
    core: any LorvexCoreServicing
  ) async throws -> CalendarTimelineEvent {
    let eventID = try validatedCalendarEventID(id)
    let day = startDate.trimmedNilIfEmpty
    let start = startTime.trimmedNilIfEmpty
    let end = endTime.trimmedNilIfEmpty
    var endDate: String?
    if allDay != true, let endMinutes = lorvexMinutesSinceMidnight(end),
      let event = try await core.getCalendarEvent(id: eventID),
      let startMinutes = lorvexMinutesSinceMidnight(start ?? event.startTime), endMinutes < startMinutes,
      CalendarEventTiming.daySpan(startDate: event.startDate, endDate: event.endDate) == 0
    {
      endDate = LorvexDateFormatters.ymdUTCAddingDays(day ?? event.startDate, days: 1)
    }
    return try await core.updateCalendarEvent(
      id: eventID,
      title: title.trimmedNilIfEmpty,
      startDate: day,
      endDate: endDate,
      startTime: start,
      endTime: end,
      allDay: allDay ?? (start == nil ? nil : false),
      location: location.trimmedNilIfEmpty,
      notes: notes.trimmedNilIfEmpty
    )
  }

  public static func deleteCalendarEvent(
    id: CalendarTimelineEvent.ID,
    core: any LorvexCoreServicing
  ) async throws -> CalendarTimelineEvent.ID {
    let eventID = try validatedCalendarEventID(id)
    try await core.deleteCalendarEvent(id: eventID)
    return eventID
  }

  public static func validatedCalendarEventID(_ id: CalendarTimelineEvent.ID) throws
    -> CalendarTimelineEvent.ID
  {
    let trimmed = id.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else {
      throw LorvexCoreError.validation(
        field: "event_id", message: "A calendar event ID is required.")
    }
    return trimmed
  }
}
