import Foundation
import LorvexCore

// EventKit calendar identity for the calendar surface: which calendar the draft
// event is filed into, which calendars can be chosen, and which one a given
// event's mirror lives in.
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

  /// The writable EventKit calendar the draft event is filed into, by
  /// `calendarIdentifier`; nil selects the dedicated Lorvex calendar. Bound by
  /// the event form's calendar picker.
  var draftCalendarTargetCalendarID: String? {
    get { calendarDraftStorage.draftCalendarTargetCalendarID }
    set {
      calendarDraftStorage.draftCalendarTargetCalendarID = newValue
      calendarDraftStorage.targetCalendarWasEdited = true
    }
  }

  var draftEventKitWriteTarget: EventKitWriteTarget {
    draftCalendarTargetCalendarID.map(EventKitWriteTarget.calendar(id:)) ?? .lorvexDefault
  }

  /// Keep the calendar where the existing mirror lives unless the user
  /// explicitly picked one. Picker prefill can still be loading or can belong
  /// to a detached occurrence when the action edits its whole series.
  var draftExistingEventKitWriteTarget: EventKitWriteTarget {
    calendarDraftStorage.targetCalendarWasEdited ? draftEventKitWriteTarget : .keepExisting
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

  /// Preselect the edit form's calendar picker to the calendar `event`'s mirror
  /// currently lives in, resolved live from EventKit (the choice lives only in
  /// the mirror, not the canonical core event). Leaves the default (nil) for a
  /// mirror in the Lorvex calendar, an unresolvable mirror, or a non-editable
  /// event. Called after ``prepareCalendarDraft(for:)`` when opening the edit
  /// sheet; nil-safe when the integration is unavailable.
  @discardableResult
  func resolveDraftTargetCalendar(for event: CalendarTimelineEvent) -> Task<Void, Never> {
    let revision = calendarDraftStorage.targetCalendarRevision
    return Task {
      guard event.editable, let eventKitCoordinator else { return }
      // A replacement has its own mirror. A natural occurrence uses the master.
      let mirrorID = event.occurrenceState == .replacement ? event.id : event.eventID
      let resolved = await eventKitCoordinator.lorvexEventCalendarID(
        lorvexEventID: mirrorID, dayHint: event.startDate)
      guard selectedCalendarEventID == event.id,
        calendarDraftStorage.targetCalendarRevision == revision
      else { return }
      calendarDraftStorage.draftCalendarTargetCalendarID = resolved
    }
  }
}
