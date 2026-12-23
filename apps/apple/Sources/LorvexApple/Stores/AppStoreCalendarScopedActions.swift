import Foundation
import LorvexCore

extension AppStore {
  /// Saves the edit `draft` holds to the repeating event occurrence it was
  /// made from, with an explicit occurrence scope, and returns whether it
  /// saved. Every scope routes through the same core workflow so the app and
  /// MCP surfaces cannot disagree about series-reset semantics. Does nothing
  /// for a draft of a new event or of a one-off event.
  @discardableResult
  func saveScopedCalendarEvent(from draft: CalendarEventDraft, scope: CalendarEventEditScope) async
    -> Bool
  {
    guard let event = draft.editedEvent, event.editable, event.supportsScopedMutation else {
      return false
    }
    return await saveCalendarEventDraft(draft) {
      await saveScopedCalendarEventEdit(draft, to: event, scope: scope)
    }
  }

  /// Writes the edit `draft` holds onto `event`'s series with `scope`, and
  /// returns whether the write committed. The reload after it is best effort.
  private func saveScopedCalendarEventEdit(
    _ draft: CalendarEventDraft, to event: CalendarTimelineEvent, scope: CalendarEventEditScope
  ) async -> Bool {
    let baseline = draft.editBaseline
    let title = draft.trimmedTitle
    let location = draft.location.trimmingCharacters(in: .whitespacesAndNewlines)
    let notes = draft.notes.trimmingCharacters(in: .whitespacesAndNewlines)
    let timingChanged = baseline.map { !draft.timing.storesSameFields(as: $0.timing) } ?? true
    let colorChanged = baseline.map { draft.color != $0.color } ?? true
    // The draft is seeded with THIS occurrence's days, so its dates go out
    // only when the day or the length in days changed: sending them on a
    // time-only or detail-only edit would re-anchor the whole series.
    let dates = draft.timing.scopedDates(for: event)
    let timing = draft.timing.sourceFields(for: event)
    let updates = ScopedCalendarEventUpdates(
      title: title == baseline?.title ? nil : title,
      startDate: timingChanged ? dates.startDate : nil,
      endDate: timingChanged ? dates.endDate : nil,
      startTime: timingChanged ? timing.startTime : nil,
      endTime: timingChanged ? timing.endTime ?? "" : nil,
      allDay: timingChanged ? draft.timing.allDay : nil,
      location: location == baseline?.location ? nil : location,
      notes: notes == baseline?.notes ? nil : notes,
      recurrence: draft.recurrencePatch,
      color: colorChanged ? draft.color ?? "" : nil,
      datesFollowOccurrence: true
    )
    guard
      let result = await performCanonicalMutation({
        guard let occurrenceDate = event.occurrenceDate else {
          throw LorvexCoreError.validation(
            field: "occurrence_date",
            message: "Recurring calendar occurrence is missing its identity.")
        }
        return try await core.editScopedCalendarEvent(
          eventID: event.eventID,
          occurrenceDate: occurrenceDate,
          scope: scope.rawValue,
          updates: updates
        )
      })
    else { return false }
    await mirrorScopedEditToEventKit(result, scope: scope, addressedEvent: event, draft: draft)
    await reconcileAfterCommittedMutation(source: "macos.calendar.scopedUpdate.reconcile") {
      try await refreshCurrentCalendarTimeline()
    }
    return true
  }

  /// Delete a recurring calendar event with an explicit occurrence scope, and
  /// return whether the delete committed. `allEvents` removes the currently
  /// addressed series segment; `thisEvent` records a cancellation decision for
  /// the tapped occurrence; `thisAndFollowing` removes that segment from the
  /// selected day onward. The reload after it is best effort.
  @discardableResult
  func deleteScopedCalendarEvent(_ event: CalendarTimelineEvent, scope: CalendarEventEditScope)
    async -> Bool
  {
    guard event.editable, event.supportsScopedMutation else { return false }
    return await writingOwnCopies { await deleteOccurrences(of: event, scope: scope) }
  }

  private func deleteOccurrences(of event: CalendarTimelineEvent, scope: CalendarEventEditScope)
    async -> Bool
  {
    guard
      let result = await performCanonicalMutation({
        guard let occurrenceDate = event.occurrenceDate else {
          throw LorvexCoreError.validation(
            field: "occurrence_date",
            message: "Recurring calendar occurrence is missing its identity.")
        }
        return try await core.deleteScopedCalendarEvent(
          eventID: event.eventID,
          occurrenceDate: occurrenceDate,
          scope: scope.rawValue
        )
      })
    else { return false }
    await mirrorScopedDeleteToEventKit(result, scope: scope, addressedEvent: event)
    await reconcileAfterCommittedMutation(source: "macos.calendar.scopedDelete.reconcile") {
      try await refreshCurrentCalendarTimeline()
    }
    return true
  }

  /// Best-effort EventKit mirror for a scoped edit. The canonical store is
  /// authoritative; this only keeps its EventKit mirror in step. `thisEvent`
  /// writes the one-off before removing the original occurrence.
  /// `thisAndFollowing` uses EventKit's native `.futureEvents` save so the split
  /// cannot leave both an untruncated original and a replacement series.
  private func mirrorScopedEditToEventKit(
    _ result: ScopedCalendarEventEditResult,
    scope: CalendarEventEditScope,
    addressedEvent: CalendarTimelineEvent,
    draft: CalendarEventDraft
  ) async {
    guard eventKitCoordinator != nil, !result.noop,
      let replacement = result.replacementEvent
    else { return }
    let seriesID = result.seriesID ?? addressedEvent.eventID
    let occurrenceDate = addressedEvent.scopedOccurrenceStartDate
    let notes = replacement.notes
    if scope == .thisAndFollowing {
      guard let coordinator = eventKitCoordinator,
        let occurrenceDate
      else { return }
      guard await coordinator.integrationEnabled() else {
        lastCalendarExportReport = .skipped(operation: "eventkit-scope-edit")
        return
      }
      do {
        guard
          let projected = try await core.getCalendarEventForExternalProjection(
            id: replacement.id)
        else {
          throw LorvexCoreError.notFound(entity: .calendarEvent, id: replacement.id)
        }
        guard let export = CalendarEventExport(event: projected, notes: notes) else {
          throw LorvexCoreError.unsupportedOperation(
            "Calendar event '\(replacement.id)' could not be projected for EventKit")
        }
        _ = try await coordinator.replaceFutureWriteBack(
          originalLorvexEventID: seriesID,
          occurrenceDate: occurrenceDate,
          occurrenceDay: addressedEvent.occurrenceDate,
          replacement: export,
          replacementLorvexEventID: replacement.id,
          target: draft.existingEventKitWriteTarget)
        lastCalendarExportReport = .succeeded(
          operation: "eventkit-scope-edit", eventCount: 1, eventID: replacement.id)
      } catch {
        lastCalendarExportReport = .failed(operation: "eventkit-scope-edit", error: error)
        return
      }
      await removeInvalidatedReplacementMirrors(
        result.invalidatedReplacementEventIDs, days: result.invalidatedReplacementEventDays,
        coordinator: coordinator)
      return
    }

    let previousDays =
      scope == .allEvents
      ? addressedEvent.seriesMirrorDayHints(seriesStartDay: result.previousSeriesStartDay)
      : [addressedEvent.startDate]
    let target =
      scope == .thisEvent && addressedEvent.occurrenceState != .replacement
      ? draft.eventKitWriteTarget : draft.existingEventKitWriteTarget
    // Never remove the old EventKit occurrence/series unless its replacement
    // was written successfully. The Lorvex database remains authoritative, but
    // a failed best-effort mirror must not turn a visible old event into data
    // loss inside Calendar or overwrite the failure report with false success.
    guard
      await writeBackToEventKit(
        replacement, notesPatch: .replace(notes), taskID: nil,
        operation: "eventkit-scope-edit",
        lorvexEventID: replacement.id,
        target: target, previousDays: previousDays)
    else { return }
    if scope == .thisEvent {
      await removeScopedOccurrenceFromEventKit(
        eventID: seriesID, occurrenceDate: occurrenceDate, occurrenceDay: addressedEvent.occurrenceDate)
    }
    if let coordinator = eventKitCoordinator {
      await removeInvalidatedReplacementMirrors(
        result.invalidatedReplacementEventIDs, days: result.invalidatedReplacementEventDays,
        coordinator: coordinator)
    }
  }

  /// Best-effort EventKit mirror for a scoped delete. `thisAndFollowing` uses
  /// EventKit's native future-occurrence span; Lorvex keeps its own durable
  /// cutover and never mirrors provider-derived recurrence truncation back.
  private func mirrorScopedDeleteToEventKit(
    _ result: ScopedCalendarEventDeleteResult,
    scope: CalendarEventEditScope,
    addressedEvent: CalendarTimelineEvent
  ) async {
    guard !result.noop, let coordinator = eventKitCoordinator else { return }
    guard await coordinator.integrationEnabled() else {
      lastCalendarExportReport = .skipped(operation: "eventkit-scope-delete")
      return
    }
    let seriesID = result.seriesID ?? addressedEvent.eventID
    let occurrenceDate = addressedEvent.scopedOccurrenceStartDate
    if scope == .thisEvent {
      await removeScopedOccurrenceFromEventKit(
        eventID: seriesID, occurrenceDate: occurrenceDate, occurrenceDay: addressedEvent.occurrenceDate)
      await removeInvalidatedReplacementMirrors(
        result.invalidatedReplacementEventIDs, days: result.invalidatedReplacementEventDays,
        coordinator: coordinator)
      return
    }
    if scope == .allEvents {
      do {
        try await coordinator.removeWriteBack(
          taskID: nil, lorvexEventID: seriesID,
          dayHints: addressedEvent.seriesMirrorDayHints(seriesStartDay: result.previousSeriesStartDay))
        lastCalendarExportReport = .succeeded(operation: "eventkit-scope-delete", eventCount: 1)
      } catch {
        lastCalendarExportReport = .failed(operation: "eventkit-scope-delete", error: error)
        return
      }
      await removeInvalidatedReplacementMirrors(
        result.invalidatedReplacementEventIDs, days: result.invalidatedReplacementEventDays,
        coordinator: coordinator)
      return
    }
    guard let occurrenceDate else { return }
    do {
      try await coordinator.removeFutureWriteBack(
        lorvexEventID: seriesID, occurrenceDate: occurrenceDate, occurrenceDay: addressedEvent.occurrenceDate)
      lastCalendarExportReport = .succeeded(
        operation: "eventkit-scope-delete", eventCount: 1, eventID: seriesID)
    } catch {
      lastCalendarExportReport = .failed(operation: "eventkit-scope-delete", error: error)
      return
    }
    await removeInvalidatedReplacementMirrors(
      result.invalidatedReplacementEventIDs, days: result.invalidatedReplacementEventDays,
      coordinator: coordinator)
  }

  private func removeInvalidatedReplacementMirrors(
    _ ids: [String], days: [String: String], coordinator: EventKitCoordinator
  ) async {
    for id in Set(ids).sorted() {
      do {
        try await coordinator.removeWriteBack(
          taskID: nil, lorvexEventID: id, dayHints: days[id].map { [$0] } ?? [])
      } catch {
        lastCalendarExportReport = .failed(
          operation: "eventkit-scope-replacement-delete", error: error)
      }
    }
  }

  private func removeScopedOccurrenceFromEventKit(
    eventID: String, occurrenceDate: Date?, occurrenceDay: String?
  ) async {
    guard let coordinator = eventKitCoordinator, let occurrenceDate else { return }
    do {
      try await coordinator.removeOccurrenceWriteBack(
        lorvexEventID: eventID, occurrenceDate: occurrenceDate, occurrenceDay: occurrenceDay)
      lastCalendarExportReport = .succeeded(
        operation: "eventkit-scope-occurrence-delete", eventCount: 1, eventID: eventID)
    } catch {
      lastCalendarExportReport = .failed(
        operation: "eventkit-scope-occurrence-delete", error: error)
    }
  }
}

extension CalendarTimelineEvent {
  fileprivate func seriesMirrorDayHints(seriesStartDay: String?) -> [String] {
    let day = occurrenceState == .replacement ? occurrenceDate ?? startDate : startDate
    guard let seriesStartDay, seriesStartDay != day else { return [day] }
    return [day, seriesStartDay]
  }

  fileprivate var scopedOccurrenceStartDate: Date? {
    var occurrence = self
    let timing = CalendarEventTiming(event: self, fallbackDay: .distantPast).storing(for: self)
    occurrence.startDate = occurrenceDate ?? timing.startDate
    occurrence.startTime = timing.startTime
    if occurrenceState == .replacement {
      // A replacement can display a different day from its original series slot.
      occurrence.projection = nil
      occurrence.endDate = nil
      occurrence.endTime = nil
    }
    return CalendarEventExport(event: occurrence, notes: nil)?.startDate
  }
}
