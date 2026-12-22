import Foundation
import GRDB
import LorvexDomain
import LorvexRuntime
import LorvexStore
import LorvexSync
import LorvexWorkflow

/// Per-scope recurring calendar mutations.
///
/// A single occurrence is one deterministic LWW decision row. Editing,
/// cancelling, and restoring that occurrence update the same row between
/// `replacement`, `cancelled`, and `inherit`; there is no second master-row
/// EXDATE write whose CloudKit arrival order could diverge.
extension SwiftLorvexCoreService {
  private struct ScopedResolvedTiming {
    var startDate: String
    var startTime: String?
    var endDate: String?
    var endTime: String?
    var allDay: Bool
  }

  struct CalendarSeriesContext {
    var invoked: CalendarEventRow
    var master: CalendarEventRow
    var decision: CalendarEventRow?
    var source: CalendarEventRow
    var ownership: CalendarSeriesOwnership
  }

  /// The first real occurrence in this segment's ownership interval. A cutover
  /// is only a lineage partition boundary: moving a tail can put that date off
  /// the tail's own recurrence grid. Conversely, a tail moved before its lower
  /// boundary may not become visible until a later recurrence slot. Use the
  /// shared recurrence engine, then require the candidate to stay below the
  /// next boundary.
  private static func segmentFirstOccurrenceDate(
    master: CalendarEventRow,
    ownership: CalendarSeriesOwnership
  ) throws -> String? {
    guard let recurrence = master.recurrence else { return nil }
    let lowerBound = max(
      master.startDate.asString,
      ownership.lowerBoundCutoverDate ?? master.startDate.asString)
    let first = try CalendarRecurrence.firstOccurrenceOnOrAfter(
      recurrenceJson: recurrence,
      baseDateYmd: master.startDate.asString,
      targetDateYmd: lowerBound)
    guard let first, ownership.owns(recurrenceInstanceDate: first) else {
      return nil
    }
    return first
  }

  private static func resolvedScopedTiming(
    row: CalendarEventRow,
    defaultStartDate: String,
    updates: ScopedCalendarEventUpdates
  ) -> ScopedResolvedTiming {
    let startDate = updates.startDate ?? defaultStartDate
    let allDay = updates.allDay ?? row.allDay
    let startTime = allDay ? nil : (updates.startTime ?? row.startTime?.asString)
    let sourceDaySpan = calendarDaySpan(
      from: row.startDate.asString, to: row.endDate?.asString)
    var endDate =
      updates.endDate != nil
      ? updates.endDate?.trimmedNilIfEmpty
      : shiftedEndDate(from: startDate, daySpan: sourceDaySpan)
    var endTime =
      allDay
      ? nil
      : updates.endTime != nil
        ? updates.endTime?.trimmedNilIfEmpty : row.endTime?.asString

    let startMoved =
      updates.startDate != nil || updates.startTime != nil
      || defaultStartDate != row.startDate.asString
    if !allDay, startMoved, updates.endDate == nil, updates.endTime == nil,
      let oldStart = row.startTime, let oldEnd = row.endTime,
      let startTime, case .success(let newStart) = TimeOfDay.parse(startTime)
    {
      let duration =
        sourceDaySpan * 24 * 60
        + oldEnd.minutesOfDay - oldStart.minutesOfDay
      if duration >= 0 {
        let total = newStart.minutesOfDay + duration
        endTime = TimeOfDay.fromMinutesSaturating(total % (24 * 60)).asString
        endDate = shiftedEndDate(from: startDate, daySpan: total / (24 * 60))
      }
    }

    return ScopedResolvedTiming(
      startDate: startDate, startTime: startTime,
      endDate: endDate, endTime: endTime, allDay: allDay)
  }

  private static func shiftedEndDate(from start: String, daySpan: Int) -> String? {
    guard daySpan > 0 else { return nil }
    return LorvexDateFormatters.ymdUTCAddingDays(start, days: daySpan)
  }

  private static func replacementPatch<T: Sendable>(_ value: T?) -> Patch<T> {
    value.map(Patch.set) ?? .clear
  }

  private static func validateInvokedDecision(
    _ invoked: CalendarEventRow, master: CalendarEventRow, occurrenceDate: String
  ) throws {
    guard invoked.seriesId != nil else { return }
    guard invoked.recurrenceInstanceDate == occurrenceDate else {
      throw LorvexCoreError.validation(
        field: "occurrence_date",
        message: "The addressed decision represents a different occurrence.")
    }
    guard invoked.recurrenceGeneration == master.recurrenceGeneration else {
      throw LorvexCoreError.validation(
        field: "event_id",
        message: "The addressed occurrence belongs to an obsolete series generation.")
    }
  }

  private static func seriesContext(
    _ db: Database, eventID: String, occurrenceDate: String
  ) throws -> CalendarSeriesContext {
    guard let invoked = try CalendarTimelineQueries.getStoredCalendarEvent(db, id: eventID) else {
      throw LorvexCoreError.notFound(entity: .calendarEvent, id: eventID)
    }
    guard
      let ownership = try CalendarTimelineQueries.getCalendarSeriesOwnership(
        db, eventId: eventID)
    else {
      throw LorvexCoreError.notFound(entity: .calendarSeries, id: eventID)
    }
    guard ownership.isActive else {
      throw LorvexCoreError.validation(
        field: "event_id", message: "The addressed calendar-series segment is deleted.")
    }
    guard ownership.owns(recurrenceInstanceDate: occurrenceDate) else {
      throw LorvexCoreError.validation(
        field: "occurrence_date",
        message: "The addressed segment does not own this occurrence date.")
    }
    let seriesId = ownership.segmentEventId
    guard let master = try CalendarTimelineQueries.getStoredCalendarEvent(db, id: seriesId) else {
      throw LorvexCoreError.notFound(entity: .calendarSeries, id: seriesId)
    }
    try validateSeriesOccurrence(master, occurrenceDate: occurrenceDate)
    try validateInvokedDecision(invoked, master: master, occurrenceDate: occurrenceDate)
    guard let generation = master.recurrenceGeneration else {
      throw LorvexCoreError.unsupportedOperation(
        "Recurring calendar series '\(seriesId)' has no occurrence generation.")
    }
    let decisionID = CalendarOccurrenceDecisionID.make(
      seriesId: seriesId,
      recurrenceGeneration: generation,
      recurrenceInstanceDate: occurrenceDate)
    let decision = try CalendarTimelineQueries.getStoredCalendarEvent(db, id: decisionID)
    let source = decision?.occurrenceState == .replacement ? decision! : master
    return CalendarSeriesContext(
      invoked: invoked, master: master, decision: decision, source: source,
      ownership: ownership)
  }

  private static func currentSeriesSegment(
    _ db: Database, eventID: String
  ) throws -> (CalendarEventRow, CalendarSeriesOwnership) {
    guard
      let ownership = try CalendarTimelineQueries.getCalendarSeriesOwnership(
        db, eventId: eventID),
      ownership.isActive,
      let segment = try CalendarTimelineQueries.getStoredCalendarEvent(
        db, id: ownership.segmentEventId)
    else {
      throw LorvexCoreError.notFound(entity: .calendarSeries, id: eventID)
    }
    return (segment, ownership)
  }

  /// The fields an update is reconciled against: the typed row, plus the `end_date` column as
  /// stored. The typed row folds an explicit end date equal to the start into "no end date" for a
  /// timed event without an end time, while the column keeps it, and a move of the start has to
  /// see the column (``CalendarUpdateExisting/storedEndDate``).
  static func existingUpdateFields(
    _ row: CalendarEventRow, db: Database
  ) throws -> CalendarUpdateExisting {
    CalendarUpdateExisting(
      startDate: row.startDate.asString,
      startTime: row.startTime?.asString,
      endDate: row.endDate?.asString,
      storedEndDate: try String.fetchOne(
        db, sql: "SELECT end_date FROM calendar_events WHERE id = ?", arguments: [row.id]),
      endTime: row.endTime?.asString,
      allDay: row.allDay,
      timezone: row.timezone,
      recurrence: row.recurrence)
  }

  private func upsertOccurrenceDecision(
    _ db: Database,
    hlc: HlcSession,
    deviceId: String,
    context: CalendarSeriesContext,
    occurrenceDate: String,
    state: CalendarOccurrenceState,
    updates: ScopedCalendarEventUpdates? = nil
  ) throws -> CalendarTimelineEvent {
    guard let generation = context.master.recurrenceGeneration else {
      throw LorvexCoreError.unsupportedOperation(
        "Recurring calendar series '\(context.master.id)' has no occurrence generation.")
    }
    let id = CalendarOccurrenceDecisionID.make(
      seriesId: context.master.id,
      recurrenceGeneration: generation,
      recurrenceInstanceDate: occurrenceDate)
    let source = state == .replacement ? context.source : context.master
    let effectiveUpdates = updates ?? ScopedCalendarEventUpdates()
    let sourceIsReplacement = source.seriesId != nil && source.occurrenceState == .replacement
    let inheritedStart = CalendarInheritedStart(
      date: sourceIsReplacement ? source.startDate.asString : occurrenceDate,
      time: source.startTime?.asString, timezone: source.timezone, allDay: source.allDay)
    let timing = Self.resolvedScopedTiming(
      row: source,
      defaultStartDate: inheritedStart.date,
      updates: effectiveUpdates)
    let title = effectiveUpdates.title ?? source.title
    let timezone =
      effectiveUpdates.timezone != nil
      ? effectiveUpdates.timezone.trimmedNilIfEmpty : source.timezone
    let description = effectiveUpdates.notes ?? source.description
    let location = effectiveUpdates.location ?? source.location
    let url = (effectiveUpdates.url ?? source.url).trimmedNilIfEmpty
    let color = (effectiveUpdates.color ?? source.color).trimmedNilIfEmpty
    let eventType =
      try Self.calendarEventType(
        effectiveUpdates.eventType ?? source.eventType.rawValue) ?? .event
    let personName = (effectiveUpdates.personName ?? source.personName).trimmedNilIfEmpty
    let attendees = try Self.resolvedCreateAttendees(
      db, eventID: source.id, patch: effectiveUpdates.attendees)

    let event: JSONValue
    let before: JSONValue?
    if let existing = context.decision {
      before = try CalendarEventLoad.loadCalendarEventJSON(db, eventId: id)
      guard let before else {
        throw LorvexCoreError.notFound(entity: .calendarEvent, id: id)
      }
      let input: CalendarEventUpdateInput
      if state == .replacement {
        input = CalendarEventUpdateInput(
          id: id,
          title: title,
          recurrence: .unset,
          timezone: Self.replacementPatch(timezone),
          startDate: .set(timing.startDate),
          startTime: Self.replacementPatch(timing.startTime),
          endDate: Self.replacementPatch(timing.endDate),
          endTime: Self.replacementPatch(timing.endTime),
          allDay: timing.allDay,
          description: Self.replacementPatch(description),
          location: Self.replacementPatch(location),
          url: Self.replacementPatch(url),
          color: Self.replacementPatch(color),
          eventType: .set(eventType),
          personName: Self.replacementPatch(personName),
          attendees: attendees.map(Patch.set) ?? .clear,
          occurrenceState: .set(state))
      } else {
        input = CalendarEventUpdateInput(id: id, occurrenceState: .set(state))
      }
      let result = try CalendarEventUpdate.updateCalendarEvent(
        db, hlc: hlc, input: input, before: before,
        beforeRecurrence: nil, existing: try Self.existingUpdateFields(existing, db: db),
        inheritedStart: state == .replacement ? inheritedStart : nil)
      event = result.event
    } else {
      before = nil
      let input = CalendarEventCreateInput(
        title: title,
        recurrence: nil,
        timezone: timezone,
        startDate: timing.startDate,
        startTime: timing.startTime,
        endDate: timing.endDate,
        endTime: timing.endTime,
        allDay: timing.allDay,
        description: description,
        location: location,
        url: url,
        color: color,
        eventType: eventType,
        personName: personName,
        seriesId: context.master.id,
        recurrenceInstanceDate: occurrenceDate,
        occurrenceState: state,
        recurrenceGeneration: generation,
        attendees: attendees)
      event = try CalendarEventCreate.createCalendarEvent(
        db, hlc: hlc, eventId: id, input: input, inheritedStart: inheritedStart
      ).event
    }

    try enqueueUpsert(
      db, hlc: hlc, deviceId: deviceId, kind: .calendarEvent, entityId: id)
    try writeChangelogRow(
      db,
      ChangelogEntry(
        operation: "set_occurrence_\(state.rawValue)",
        entityType: EntityName.calendarEvent,
        entityId: id,
        summary: "Set occurrence '\(occurrenceDate)' to \(state.rawValue)",
        before: before,
        after: event),
      deviceId: deviceId)
    return try SwiftLorvexCalendarDeserializers.event(event)
  }

  /// Inline adapter for generic delete paths that discover they were handed a
  /// visible replacement id. Deleting a replacement means cancelling that
  /// occurrence, not tombstoning the decision register.
  func cancelOccurrenceDecisionInline(
    _ db: Database,
    hlc: HlcSession,
    deviceId: String,
    eventID: String,
    occurrenceDate: String
  ) throws -> CalendarTimelineEvent {
    let context = try Self.seriesContext(
      db, eventID: eventID, occurrenceDate: occurrenceDate)
    _ = try upsertOccurrenceDecision(
      db, hlc: hlc, deviceId: deviceId, context: context,
      occurrenceDate: occurrenceDate, state: .cancelled)
    return SwiftLorvexCalendarDeserializers.event(context.master)
  }

  // MARK: - Edit

  func editThisOnlyCalendarEvent(
    eventID: CalendarTimelineEvent.ID,
    occurrenceDate: String,
    updates: ScopedCalendarEventUpdates
  ) throws -> ScopedCalendarEventEditResult {
    guard updates.recurrence == .unset else {
      throw LorvexCoreError.validation(
        field: "recurrence",
        message:
          "A single occurrence cannot change recurrence. Use this_and_following or all_in_series.")
    }
    return try withWrite { db, hlc, deviceId in
      let context = try Self.seriesContext(
        db, eventID: eventID, occurrenceDate: occurrenceDate)
      let original = SwiftLorvexCalendarDeserializers.event(context.master)
      let replacement = try self.upsertOccurrenceDecision(
        db, hlc: hlc, deviceId: deviceId, context: context,
        occurrenceDate: occurrenceDate, state: .replacement, updates: updates)
      return ScopedCalendarEventEditResult(
        seriesID: context.master.id,
        originalEvent: original,
        replacementEvent: replacement)
    }
  }

  func editAllInSeriesCalendarEvent(
    eventID: CalendarTimelineEvent.ID,
    occurrenceDate: String,
    updates: ScopedCalendarEventUpdates
  ) throws -> ScopedCalendarEventEditResult {
    try withWrite { db, hlc, deviceId in
      let (master, _) = try Self.currentSeriesSegment(db, eventID: eventID)
      guard master.recurrence != nil else {
        throw LorvexCoreError.validation(
          field: "event_id", message: "The calendar event is not a recurring series.")
      }
      var updates = updates
      if updates.datesFollowOccurrence, updates.startDate != nil {
        let context = try Self.seriesContext(db, eventID: eventID, occurrenceDate: occurrenceDate)
        updates = try Self.seriesUpdates(movedWith: context, occurrenceDate: occurrenceDate, updates: updates)
      }
      return try self.editCurrentSeriesSegmentInTx(
        db, hlc: hlc, deviceId: deviceId, master: master, updates: updates)
    }
  }

  private func editCurrentSeriesSegmentInTx(
    _ db: Database,
    hlc: HlcSession,
    deviceId: String,
    master: CalendarEventRow,
    updates: ScopedCalendarEventUpdates
  ) throws -> ScopedCalendarEventEditResult {
    guard let before = try CalendarEventLoad.loadCalendarEventJSON(db, eventId: master.id) else {
      throw LorvexCoreError.notFound(entity: .calendarSeries, id: master.id)
    }
    let input = CalendarEventUpdateInput(
      id: master.id,
      title: updates.title,
      recurrence: try Self.patchRecurrence(updates.recurrence),
      timezone: Self.patchString(updates.timezone),
      startDate: updates.startDate.map(Patch.set) ?? .unset,
      startTime: updates.startTime.map(Patch.set) ?? .unset,
      endDate: Self.patchString(updates.endDate),
      endTime: Self.patchString(updates.endTime),
      allDay: updates.allDay,
      description: updates.notes.map(Patch.set) ?? .unset,
      location: updates.location.map(Patch.set) ?? .unset,
      url: Self.patchString(updates.url),
      color: Self.patchString(updates.color),
      eventType: try Self.patchEventType(updates.eventType),
      personName: Self.patchString(updates.personName),
      attendees: Self.patchAttendees(updates.attendees))
    let result = try CalendarEventUpdate.updateCalendarEvent(
      db, hlc: hlc, input: input, before: before,
      beforeRecurrence: master.recurrence,
      existing: try Self.existingUpdateFields(master, db: db))
    try enqueueUpsert(
      db, hlc: hlc, deviceId: deviceId, kind: .calendarEvent,
      entityId: result.eventId)
    try writeChangelogRow(
      db,
      ChangelogEntry(
        operation: "update", entityType: EntityName.calendarEvent,
        entityId: result.eventId, summary: result.summary,
        before: result.before, after: result.event),
      deviceId: deviceId)
    // The update starts a new recurrence generation exactly when the start date or
    // the recurrence pattern changed, which orphans every decision, so all of them
    // are swept. An edit that keeps the occurrence grid discards the per-occurrence
    // replacements (the series values apply to every remaining occurrence) and keeps
    // skipped occurrences skipped.
    let generationAfter = try CalendarTimelineQueries.getStoredCalendarEvent(db, id: master.id)?
      .recurrenceGeneration
    let sweep = try sweepSeriesDecisions(
      db, hlc: hlc, deviceId: deviceId, seriesId: master.id,
      scope: generationAfter == master.recurrenceGeneration ? .replacements : .all)
    return ScopedCalendarEventEditResult(
      seriesID: master.id,
      replacementEvent: try SwiftLorvexCalendarDeserializers.event(result.event),
      invalidatedReplacementEventDays: sweep.invalidatedReplacementEventDays,
      previousSeriesStartDay: master.startDate.asString)
  }

  func editThisAndFollowingCalendarEvent(
    eventID: CalendarTimelineEvent.ID,
    occurrenceDate: String,
    updates: ScopedCalendarEventUpdates
  ) throws -> ScopedCalendarEventEditResult {
    try withWrite { db, hlc, deviceId in
      let context = try Self.seriesContext(
        db, eventID: eventID, occurrenceDate: occurrenceDate)
      let master = context.master
      // A split at this segment's first occurrence is exactly an all-in-current-
      // segment edit. Reusing the segment avoids a zero-width boundary and also
      // makes recurrence `.clear` a valid one-off segment transition.
      if occurrenceDate
        == (try Self.segmentFirstOccurrenceDate(
          master: master, ownership: context.ownership))
      {
        return try self.editCurrentSeriesSegmentInTx(
          db, hlc: hlc, deviceId: deviceId, master: master, updates: updates)
      }

      let source = context.source
      let replacementAttendees = try Self.resolvedCreateAttendees(
        db, eventID: source.id, patch: updates.attendees)
      var replacementRecurrence = try Self.scopedReplacementRecurrence(
        original: master.recurrence,
        patch: updates.recurrence,
        occurrenceDate: occurrenceDate,
        seriesStartDate: master.startDate.asString)
      let sourceIsReplacement = source.seriesId != nil && source.occurrenceState == .replacement
      let inheritedStart = CalendarInheritedStart(
        date: sourceIsReplacement ? source.startDate.asString : occurrenceDate,
        time: source.startTime?.asString, timezone: source.timezone, allDay: source.allDay)
      let timing = Self.resolvedScopedTiming(
        row: source,
        defaultStartDate: inheritedStart.date,
        updates: updates)
      if case .unset = updates.recurrence, let rule = replacementRecurrence, timing.startDate != occurrenceDate {
        replacementRecurrence =
          try CalendarNormalization.movingWeekday(in: rule, from: occurrenceDate, to: timing.startDate)
          ?? CalendarRecurrence.reanchorBymonthday(
            recurrenceJson: rule, oldAnchorYmd: master.startDate.asString, newAnchorYmd: timing.startDate)
      }
      replacementRecurrence = Self.tailRecurrence(
        replacementRecurrence, of: master, movedFrom: occurrenceDate, to: timing.startDate)
      let cutoverDate = try Self.splitDate(of: master, at: occurrenceDate, tailStart: timing.startDate)
      let input = CalendarEventCreateInput(
        title: updates.title ?? source.title,
        recurrence: replacementRecurrence,
        timezone: updates.timezone != nil ? updates.timezone.trimmedNilIfEmpty : source.timezone,
        startDate: timing.startDate,
        startTime: timing.startTime,
        endDate: timing.endDate,
        endTime: timing.endTime,
        allDay: timing.allDay,
        description: updates.notes ?? source.description,
        location: updates.location ?? source.location,
        url: (updates.url ?? source.url).trimmedNilIfEmpty,
        color: (updates.color ?? source.color).trimmedNilIfEmpty,
        eventType: try Self.calendarEventType(
          updates.eventType ?? source.eventType.rawValue),
        personName: (updates.personName ?? source.personName).trimmedNilIfEmpty,
        seriesCutoverId: CalendarSeriesCutoverID.make(
          lineageRootId: context.ownership.lineageRootId,
          cutoverDate: cutoverDate),
        attendees: replacementAttendees)
      let cutover = try self.upsertCalendarSeriesCutover(
        db, hlc: hlc, deviceId: deviceId,
        lineageRootId: context.ownership.lineageRootId,
        cutoverDate: cutoverDate,
        state: .active,
        operation: "split_calendar_series")
      guard cutover.state == .active else {
        throw LorvexCoreError.validation(
          field: "occurrence_date",
          message: "This calendar-series boundary was previously deleted and cannot be reused.")
      }
      // Occurrences the user skipped in the tail stay skipped on the new segment while
      // the split keeps the occurrence grid, so they are read before the sweep removes
      // the old decisions.
      let skippedTail: [String]
      if let oldRecurrence = master.recurrence, let newRecurrence = replacementRecurrence,
        let generation = master.recurrenceGeneration, timing.startDate == occurrenceDate,
        CalendarEventRecurrence.recurrenceSkeletonMatches(oldRecurrence, newRecurrence)
      {
        skippedTail = try String.fetchAll(
          db,
          sql: "SELECT recurrence_instance_date FROM calendar_events "
            + "WHERE series_id = ? AND occurrence_state = ? AND recurrence_generation = ? "
            + "AND recurrence_instance_date >= ? ORDER BY recurrence_instance_date",
          arguments: [
            master.id, CalendarOccurrenceState.cancelled.rawValue, generation, occurrenceDate,
          ])
      } else {
        skippedTail = []
      }
      let sweep = try self.sweepSeriesDecisions(
        db, hlc: hlc, deviceId: deviceId, seriesId: master.id,
        scope: .onOrAfter(occurrenceDate))

      let event: JSONValue
      let before: JSONValue?
      if let existing = try CalendarTimelineQueries.getStoredCalendarEvent(
        db, id: cutover.id)
      {
        guard existing.seriesCutoverId == cutover.id, existing.seriesId == nil,
          let existingJSON = try CalendarEventLoad.loadCalendarEventJSON(
            db, eventId: cutover.id)
        else {
          throw LorvexCoreError.validation(
            field: "event_id",
            message: "The deterministic calendar segment id is already claimed.")
        }
        before = existingJSON
        let update = CalendarEventUpdateInput(
          id: cutover.id,
          title: input.title,
          recurrence: replacementRecurrence.map(Patch.set) ?? .clear,
          timezone: Self.replacementPatch(input.timezone),
          startDate: .set(input.startDate),
          startTime: Self.replacementPatch(input.startTime),
          endDate: Self.replacementPatch(input.endDate),
          endTime: Self.replacementPatch(input.endTime),
          allDay: input.allDay,
          description: Self.replacementPatch(input.description),
          location: Self.replacementPatch(input.location),
          url: Self.replacementPatch(input.url),
          color: Self.replacementPatch(input.color),
          eventType: .set(input.eventType ?? .event),
          personName: Self.replacementPatch(input.personName),
          attendees: replacementAttendees.map(Patch.set) ?? .clear,
          resetOccurrenceDecisions: true)
        let updated = try CalendarEventUpdate.updateCalendarEvent(
          db, hlc: hlc, input: update, before: existingJSON,
          beforeRecurrence: existing.recurrence,
          existing: try Self.existingUpdateFields(existing, db: db),
          inheritedStart: inheritedStart)
        event = updated.event
        _ = try self.sweepSeriesDecisions(
          db, hlc: hlc, deviceId: deviceId, seriesId: cutover.id, scope: .all)
      } else {
        before = nil
        event = try CalendarEventCreate.createCalendarEvent(
          db, hlc: hlc, eventId: cutover.id, input: input, inheritedStart: inheritedStart
        ).event
      }
      try self.enqueueUpsert(
        db, hlc: hlc, deviceId: deviceId, kind: .calendarEvent,
        entityId: cutover.id)
      try self.writeChangelogRow(
        db,
        ChangelogEntry(
          operation: SyncNaming.opUpsert,
          entityType: EntityName.calendarEvent,
          entityId: cutover.id,
          summary: "Created calendar-series segment at '\(occurrenceDate)'",
          before: before,
          after: event),
        deviceId: deviceId)
      for date in skippedTail {
        let tailContext: CalendarSeriesContext
        do {
          tailContext = try Self.seriesContext(db, eventID: cutover.id, occurrenceDate: date)
        } catch let error as LorvexCoreError {
          // A date the new segment's rule no longer produces (an earlier end) has nothing to skip.
          guard case .validation = error else { throw error }
          continue
        }
        _ = try self.upsertOccurrenceDecision(
          db, hlc: hlc, deviceId: deviceId, context: tailContext,
          occurrenceDate: date, state: .cancelled)
      }
      return ScopedCalendarEventEditResult(
        seriesID: master.id,
        originalEvent: SwiftLorvexCalendarDeserializers.event(master),
        replacementEvent: try SwiftLorvexCalendarDeserializers.event(event),
        invalidatedReplacementEventDays: sweep.invalidatedReplacementEventDays)
    }
  }

  // MARK: - Delete

  func deleteThisOnlyCalendarEvent(
    eventID: CalendarTimelineEvent.ID,
    occurrenceDate: String
  ) throws -> ScopedCalendarEventDeleteResult {
    try withWrite { db, hlc, deviceId in
      let context = try Self.seriesContext(
        db, eventID: eventID, occurrenceDate: occurrenceDate)
      let invalidatedReplacementEventDays =
        context.decision.flatMap { decision in
          decision.occurrenceState == .replacement ? [decision.id: decision.startDate.asString] : nil
        } ?? [:]
      _ = try self.upsertOccurrenceDecision(
        db, hlc: hlc, deviceId: deviceId, context: context,
        occurrenceDate: occurrenceDate, state: .cancelled)
      return ScopedCalendarEventDeleteResult(
        seriesID: context.master.id,
        event: SwiftLorvexCalendarDeserializers.event(context.master),
        invalidatedReplacementEventDays: invalidatedReplacementEventDays)
    }
  }

  func restoreThisOnlyCalendarEvent(
    eventID: CalendarTimelineEvent.ID,
    occurrenceDate: String
  ) throws -> CalendarTimelineEvent {
    try withWrite { db, hlc, deviceId in
      let context = try Self.seriesContext(
        db, eventID: eventID, occurrenceDate: occurrenceDate)
      guard let decision = context.decision, decision.occurrenceState != .inherit else {
        return SwiftLorvexCalendarDeserializers.event(context.master)
      }
      _ = try self.upsertOccurrenceDecision(
        db, hlc: hlc, deviceId: deviceId, context: context,
        occurrenceDate: occurrenceDate, state: .inherit)
      return SwiftLorvexCalendarDeserializers.event(context.master)
    }
  }

  func deleteAllInSeriesCalendarEvent(
    eventID: CalendarTimelineEvent.ID
  ) throws -> ScopedCalendarEventDeleteResult {
    try withWrite { db, hlc, deviceId in
      let (master, ownership) = try Self.currentSeriesSegment(db, eventID: eventID)
      return try self.deleteCurrentSeriesSegmentInTx(
        db, hlc: hlc, deviceId: deviceId,
        master: master, ownership: ownership)
    }
  }

  private func deleteCurrentSeriesSegmentInTx(
    _ db: Database,
    hlc: HlcSession,
    deviceId: String,
    master: CalendarEventRow,
    ownership: CalendarSeriesOwnership
  ) throws -> ScopedCalendarEventDeleteResult {
    if let cutoverDate = ownership.lowerBoundCutoverDate {
      let cutover = try upsertCalendarSeriesCutover(
        db, hlc: hlc, deviceId: deviceId,
        lineageRootId: ownership.lineageRootId,
        cutoverDate: cutoverDate,
        state: .deleted,
        operation: "delete_calendar_series_segment")
      guard cutover.id == master.id else {
        throw LorvexCoreError.validation(
          field: "event_id", message: "The calendar segment boundary identity is inconsistent.")
      }
    }
    let sweep = try sweepSeriesDecisions(
      db, hlc: hlc, deviceId: deviceId, seriesId: master.id, scope: .all)
    let deleted = try deleteCalendarEventRowInline(
      db, hlc: hlc, deviceId: deviceId, id: master.id)
    return ScopedCalendarEventDeleteResult(
      seriesID: master.id,
      invalidatedReplacementEventDays: sweep.invalidatedReplacementEventDays,
      previousSeriesStartDay: master.startDate.asString,
      noop: !deleted && !sweep.deletedAny)
  }

  func deleteThisAndFollowingCalendarEvent(
    eventID: CalendarTimelineEvent.ID,
    occurrenceDate: String
  ) throws -> ScopedCalendarEventDeleteResult {
    try withWrite { db, hlc, deviceId in
      let context = try Self.seriesContext(
        db, eventID: eventID, occurrenceDate: occurrenceDate)
      let master = context.master
      if occurrenceDate
        == (try Self.segmentFirstOccurrenceDate(
          master: master, ownership: context.ownership))
      {
        return try self.deleteCurrentSeriesSegmentInTx(
          db, hlc: hlc, deviceId: deviceId,
          master: master, ownership: context.ownership)
      }

      let cutover = try self.upsertCalendarSeriesCutover(
        db, hlc: hlc, deviceId: deviceId,
        lineageRootId: context.ownership.lineageRootId,
        cutoverDate: occurrenceDate,
        state: .deleted,
        operation: "delete_calendar_series_tail")
      let predecessorSweep = try self.sweepSeriesDecisions(
        db, hlc: hlc, deviceId: deviceId, seriesId: master.id,
        scope: .onOrAfter(occurrenceDate))
      let tailSweep = try self.sweepSeriesDecisions(
        db, hlc: hlc, deviceId: deviceId, seriesId: cutover.id, scope: .all)
      _ = try self.deleteCalendarEventRowInline(
        db, hlc: hlc, deviceId: deviceId, id: cutover.id)
      return ScopedCalendarEventDeleteResult(
        seriesID: master.id,
        event: SwiftLorvexCalendarDeserializers.event(master),
        invalidatedReplacementEventDays: predecessorSweep.invalidatedReplacementEventDays
          .merging(tailSweep.invalidatedReplacementEventDays) { previous, _ in previous })
    }
  }
}
