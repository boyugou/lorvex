import Foundation
import LorvexCore

// EventKit calendar identity for the calendar surface: which calendars can be
// chosen, and which one a given event's mirror lives in.
extension AppStore {
  /// Resolve the fine-grained origin calendar (title + account) of a provider
  /// (system-calendar) event for the inspector, matching the calendar-filter
  /// settings list. Cached provenance is used first, with live EventKit lookup
  /// for legacy observations. Nil for Lorvex-owned
  /// (editable) events, non-EventKit ids, or when the integration is unavailable.
  func calendarEventSource(for event: CalendarTimelineEvent) async -> EventKitEventSource? {
    if let origin = event.origin {
      return EventKitEventSource(calendarTitle: origin.calendarTitle, accountTitle: origin.accountTitle)
    }
    guard !event.editable, let eventKitCoordinator else { return nil }
    return await eventKitCoordinator.eventSource(
      forTimelineID: event.eventID, dayHint: event.startDate)
  }

  /// Readable EventKit calendars for the mirror include/exclude settings list.
  func loadEventKitCalendars() async throws -> [EventKitCalendarDescriptor] {
    guard let eventKitCoordinator else { return [] }
    return try await eventKitCoordinator.availableCalendars()
  }

  /// Writable EventKit calendars for the event form's calendar picker (each with
  /// its color), excluding the dedicated Lorvex calendar (the picker's default).
  /// Empty when the integration is disabled or access is not granted.
  func loadWritableEventKitCalendars() async throws -> [EventKitCalendarDescriptor] {
    guard let eventKitCoordinator else { return [] }
    return try await eventKitCoordinator.writableCalendars()
  }

  /// Preselects `draft`'s calendar picker to the calendar `event`'s mirror
  /// currently lives in, looked up live in EventKit (the choice lives only in
  /// the mirror, not the canonical core event), unless the user picks one
  /// first. Leaves the default (the Lorvex calendar) for a mirror there, an
  /// unresolvable mirror, a non-editable event, or an unavailable
  /// integration. Called as an edit sheet opens.
  @discardableResult
  func resolveTargetCalendar(
    of event: CalendarTimelineEvent, into draft: CalendarEventDraft
  ) -> Task<Void, Never> {
    Task {
      guard event.editable, let eventKitCoordinator else { return }
      // A replacement has its own mirror. A natural occurrence uses the master.
      let mirrorID = event.occurrenceState == .replacement ? event.id : event.eventID
      let resolved = await eventKitCoordinator.lorvexEventCalendarID(
        lorvexEventID: mirrorID, dayHint: event.startDate)
      draft.adoptResolvedTargetCalendar(resolved)
    }
  }
}
