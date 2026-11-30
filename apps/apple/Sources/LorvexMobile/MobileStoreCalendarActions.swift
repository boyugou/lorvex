import Foundation
import LorvexCore

extension MobileStore {
  /// Shows the calendar in `mode`, opening on `dayKey` (`yyyy-MM-dd`), and
  /// remembers the mode so the next store opens the calendar in it. Switching
  /// to the mode already shown does nothing.
  func switchCalendarPresentationMode(
    to mode: MobileCalendarPresentationMode, onDayKey dayKey: String
  ) {
    guard mode != calendarPresentationMode else { return }
    calendarPendingDayKey = dayKey
    calendarPresentationMode = mode
    defaults.set(mode.rawValue, forKey: MobileCalendarPresentationMode.defaultsKey)
  }

  public var canCreateCalendarDraft: Bool {
    calendarDraft.canSubmit && !isMutatingCalendarEvent
  }

  @discardableResult
  public func createDraftCalendarEvent() async -> Bool {
    guard canCreateCalendarDraft else { return false }
    isMutatingCalendarEvent = true
    defer { isMutatingCalendarEvent = false }
    guard
      await performCanonicalMutation({
        try await core.createCalendarEvent(
          title: calendarDraft.trimmedTitle,
          startDate: calendarDraft.timing.startDate,
          endDate: calendarDraft.timing.endDate,
          startTime: calendarDraft.timing.startTime,
          endTime: calendarDraft.timing.endTime,
          allDay: calendarDraft.timing.allDay,
          location: calendarDraft.trimmedLocation.trimmedNilIfEmpty,
          notes: calendarDraft.trimmedNotes.trimmedNilIfEmpty,
          recurrence: nil, timezone: calendarDraft.timing.calendar.timeZone.identifier,
          url: nil, color: nil, eventType: nil, personName: nil, attendees: nil
        )
      }) != nil
    else { return false }

    calendarDraft = MobileCalendarDraft(now: now)
    await reloadCalendarWindowAfterMutation(fallback: CalendarTimelineWindow(
      from: logicalTodayString, to: Self.calendarEndDateString(from: logicalTodayString)))
    return true
  }

  public var canUpdateCalendarDraft: Bool {
    calendarDraft.canSubmit && !isMutatingCalendarEvent
  }

  public func prepareCalendarDraft(for event: CalendarTimelineEvent) {
    calendarDraft = MobileCalendarDraft(event: event, fallbackDate: now(), timeZone: logicalTimeZone)
  }

  /// Seed a fresh default draft before presenting the create-event sheet from a
  /// generic "New Event" affordance: an untitled one-hour event from the next
  /// full hour, matching the macOS toolbar default. `calendarDraft` is reused by
  /// the edit flow (``prepareCalendarDraft(for:)``) and by day-grid taps, so a
  /// create sheet opened from the toolbar would otherwise inherit the last
  /// edited or tapped-slot draft. Day-grid taps seed their own time slot and
  /// bypass this.
  public func beginCreateCalendarDraft() {
    calendarDraft = MobileCalendarDraft(timing: .nextHourBlock(
      after: now(), calendar: LorvexDateFormatters.gregorianCalendar(timeZone: logicalTimeZone)))
  }

  @discardableResult
  public func updateCalendarEvent(_ event: CalendarTimelineEvent) async -> Bool {
    guard event.editable, !event.supportsScopedMutation, canUpdateCalendarDraft else {
      return false
    }
    isMutatingCalendarEvent = true
    defer { isMutatingCalendarEvent = false }
    let draft = calendarDraft
    let baseline = draft.baseline
    let timing = draft.timing
    // The core validates a start and an end as a pair, so the timing is
    // written whole when any part of it changed and left out otherwise.
    let timingChanged = baseline.map { !timing.storesSameFields(as: $0.timing) } ?? true
    let storedTiming = timing.sourceFields(for: event)
    do {
      // Only the fields the user changed from the draft's baseline are sent; nil
      // leaves the others as stored, including a change another writer made
      // while the sheet was open. A location or notes field the user emptied is
      // sent as "", which clears it.
      _ = try await core.updateCalendarEvent(
        id: event.eventID,
        title: draft.trimmedTitle == baseline?.title ? nil : draft.trimmedTitle,
        startDate: timingChanged ? storedTiming.startDate : nil,
        endDate: timingChanged ? storedTiming.endDate ?? storedTiming.startDate : nil,
        startTime: timingChanged ? storedTiming.startTime : nil,
        endTime: timingChanged ? storedTiming.endTime ?? "" : nil,
        allDay: timingChanged ? timing.allDay : nil,
        location: draft.trimmedLocation == baseline?.location ? nil : draft.trimmedLocation,
        notes: draft.trimmedNotes == baseline?.notes ? nil : draft.trimmedNotes
      )
      await reloadCalendarWindowAfterMutation()
      calendarDraft = MobileCalendarDraft(now: now)
      return true
    } catch {
      await presentUserFacingError(error)
      return false
    }
  }

  /// Reschedules an existing calendar event to a new start instant + end
  /// instant. Used by the iPhone day-view drag-to-reschedule gesture (long-
  /// press then drag) so the user can shift an event without opening the
  /// edit sheet. Writes only the timing: title, location, and notes are sent
  /// as nil, which leaves each as stored, so one changed elsewhere after the
  /// block was drawn survives the drop. Recurring + non-editable events are
  /// silently skipped.
  @discardableResult
  public func rescheduleCalendarEvent(
    _ event: CalendarTimelineEvent,
    newStart: Date,
    newEnd: Date
  ) async -> Bool {
    // Same multi-day guard as the macOS path: a multi-day event shows one
    // piece per day, which a drag cannot move as a whole. An event that ends
    // at midnight is a one-day event and does move.
    guard event.editable, !event.allDay, !event.supportsScopedMutation,
      !event.isMultiDay, !isMutatingCalendarEvent
    else { return false }
    isMutatingCalendarEvent = true
    defer { isMutatingCalendarEvent = false }
    let displayZone = event.projection.flatMap { TimeZone(identifier: $0.timezone) } ?? logicalTimeZone
    let timing = CalendarEventTiming(
      start: newStart, end: newEnd, allDay: false, hasEndTime: event.endTime != nil)
      .interpretingWallClock(in: displayZone, preserving: event.projection).storing(for: event)
    do {
      _ = try await core.updateCalendarEvent(
        id: event.eventID,
        title: nil,
        startDate: timing.startDate,
        // The end date moves with the drop: the dropped day, or the next one
        // for a drop that runs past midnight. An event that had an end date
        // and now fits in one day sends its start date, since nil keeps the
        // stored end on the original day, which throws "end before start" when
        // a drag across day columns (iPad) moves forward and stretches the
        // event when it moves back.
        endDate: timing.endDate ?? timing.startDate,
        startTime: timing.startTime,
        endTime: timing.endTime ?? "",
        allDay: event.allDay,
        location: nil,
        notes: nil
      )
      await reloadCalendarWindowAfterMutation()
      return true
    } catch {
      await presentUserFacingError(error)
      return false
    }
  }

  @discardableResult
  public func deleteCalendarEvent(_ event: CalendarTimelineEvent) async -> Bool {
    guard event.editable, !event.supportsScopedMutation, !isMutatingCalendarEvent else {
      return false
    }
    isMutatingCalendarEvent = true
    defer { isMutatingCalendarEvent = false }
    do {
      try await core.deleteCalendarEvent(id: event.eventID)
      invalidateReviewReads()
      separateTodayTimeline?.events.removeAll { $0.id == event.id }
      calendarTimeline?.events.removeAll { $0.id == event.id }
      return true
    } catch {
      await presentUserFacingError(error)
      return false
    }
  }

  /// A distant or capped grid window cannot establish how much time is free today.
  /// Keep the grid anchored and read just today's occurrences in that case.
  func loadCalendarWithToday(from: String, to: String) async throws
    -> (window: CalendarTimelineSnapshot, today: CalendarTimelineSnapshot?)
  {
    let day = logicalTodayString
    let window = try await core.loadCalendarTimeline(from: from, to: to)
    guard !(window.from <= day && day <= window.to && !window.truncated),
      !(from == day && to == day) else { return (window, nil) }
    let today = try? await core.loadCalendarTimeline(from: day, to: day)
    return (window, today)
  }

  func adoptCalendarWithToday(_ read: (window: CalendarTimelineSnapshot, today: CalendarTimelineSnapshot?)) {
    calendarTimeline = read.window
    separateTodayTimeline = read.today
  }

  /// Loads the calendar timeline window around `anchor` for the day/3-day
  /// view. Fetches `radiusDays` each side (a week by default) so horizontal swipes in either
  /// direction render without an immediate refetch; the day view re-invokes
  /// this when the visible date nears the window edge. Reuses the existing
  /// `loadCalendarTimeline` core read — no new data path.
  func refreshCalendarTimeline(around anchor: Date, radiusDays: Int = 7) async {
    let anchorDay = Self.ymdFormatter.string(from: anchor)
    let start = LorvexDateFormatters.ymdUTCAddingDays(anchorDay, days: -radiusDays) ?? anchorDay
    let end = LorvexDateFormatters.ymdUTCAddingDays(anchorDay, days: radiusDays) ?? anchorDay
    await refreshCalendarTimeline(from: start, to: end)
  }

  /// Reloads projected occurrences after a write. Mutation results carry source
  /// clocks and cannot replace timeline rows that use the product's time zone.
  /// Tasks share the same window and supersede token, including when the user
  /// navigated while the write was in flight.
  func reloadCalendarWindowAfterMutation(fallback: CalendarTimelineWindow? = nil) async {
    invalidateReviewReads()
    guard let window = calendarWindowToReload ?? fallback else { return }
    calendarTimelineLoadToken &+= 1
    let token = calendarTimelineLoadToken
    await reconcileAfterCommittedMutation(source: "ios.calendar.mutation.reconcile") {
      async let loadedTimeline = loadCalendarWithToday(from: window.from, to: window.to)
      async let loadedTasks = core.getScheduledTasks(
        from: window.from, to: window.to, limit: CalendarGridModel.windowTaskLimit)
      let timeline = try await loadedTimeline
      let tasks = try await loadedTasks
      guard token == calendarTimelineLoadToken else { return }
      adoptCalendarWithToday(timeline)
      calendarScheduledTasks = tasks
    }
  }

  /// Reload the window the day view currently owns rather than re-anchoring to a
  /// fixed date. Falls back to a window around `fallbackAnchor` only when no
  /// timeline is loaded yet. A background `.EKEventStoreChanged` and a CloudKit
  /// inbound reload both fire while the user may be browsing a far week; using
  /// this instead of `refreshCalendarTimeline(around: now())` refreshes that
  /// week in place instead of snapping the loaded window back to today (which
  /// would silently empty the viewed days until a >5-day page turn).
  func refreshLoadedCalendarWindow(fallbackAnchor: Date) async {
    if let window = calendarWindowToReload {
      let day = logicalTodayString
      if eventKitEnabled, day < window.from || day > window.to {
        await ingestEventKitWindow(fromDay: day, throughDay: day)
      }
      // The person may have paged the grid during the separate Today ingest.
      let window = calendarWindowToReload ?? window
      await refreshCalendarTimeline(from: window.from, to: window.to)
    } else {
      await refreshCalendarTimeline(around: fallbackAnchor)
    }
  }

  /// Ingest, load, and commit a specific calendar window under the shared
  /// supersede token so a slower in-flight load can never pair one window's
  /// events with another window's scheduled tasks.
  func refreshCalendarTimeline(from start: String, to end: String) async {
    calendarRequestedWindow = CalendarTimelineWindow(from: start, to: end)
    calendarTimelineLoadToken &+= 1
    let token = calendarTimelineLoadToken
    do {
      await ingestEventKitWindow(fromDay: start, throughDay: end)
      let timeline = try await loadCalendarWithToday(from: start, to: end)
      let tasks = try await core.getScheduledTasks(
        from: start, to: end, limit: CalendarGridModel.windowTaskLimit)
      // A newer window superseded this load while it was in flight; committing
      // now would pair this window's events with a different window's scheduled
      // tasks, so discard the stale result.
      guard token == calendarTimelineLoadToken else { return }
      adoptCalendarWithToday(timeline)
      calendarScheduledTasks = tasks
    } catch {
      guard token == calendarTimelineLoadToken else { return }
      await presentUserFacingError(error)
    }
  }

  /// The window a refresh reloads: the one the calendar surface last asked
  /// for, even while that load is still in flight, else the loaded one. Nil
  /// before any calendar load, when a refresh falls back to a today window.
  var calendarWindowToReload: CalendarTimelineWindow? {
    calendarRequestedWindow ?? calendarTimeline.map { CalendarTimelineWindow(from: $0.from, to: $0.to) }
  }

  /// Reconciles the exact already-visible calendar window after an explicit
  /// Settings change. EventKit errors are surfaced to the Settings caller, but
  /// the canonical timeline is still re-read first: permission revocation and
  /// privacy-tier downgrades clear the provider mirror before throwing, so the
  /// in-memory view must adopt that cleared state rather than retain old detail.
  func refreshCalendarTimelineForSettings(
    fromDay: String,
    throughDay: String,
    requestAccess: Bool
  ) async throws {
    calendarRequestedWindow = CalendarTimelineWindow(from: fromDay, to: throughDay)
    calendarTimelineLoadToken &+= 1
    let token = calendarTimelineLoadToken
    let ingestError: (any Error)?
    do {
      try await ingestEventKitWindowThrowing(
        fromDay: fromDay,
        throughDay: throughDay,
        requestAccess: requestAccess)
      let day = logicalTodayString
      if eventKitEnabled, day < fromDay || day > throughDay {
        try await ingestEventKitWindowThrowing(fromDay: day, throughDay: day, requestAccess: false)
      }
      ingestError = nil
    } catch {
      ingestError = error
    }

    let timeline = try await loadCalendarWithToday(from: fromDay, to: throughDay)
    let tasks = try await core.getScheduledTasks(
      from: fromDay, to: throughDay, limit: CalendarGridModel.windowTaskLimit)
    guard token == calendarTimelineLoadToken else { return }
    adoptCalendarWithToday(timeline)
    calendarScheduledTasks = tasks
    if let ingestError { throw ingestError }
  }

  /// The user's events from the logical today through the next 30 days as
  /// `.ics` text (the core's default export range), or `nil` after surfacing
  /// an error. Settings › Data Export offers it, so it never depends on which
  /// window the calendar last loaded.
  public func exportCalendarICS() async -> String? {
    guard !isExportingCalendarICS else { return nil }
    isExportingCalendarICS = true
    defer { isExportingCalendarICS = false }

    do {
      let ics = try await core.exportCalendarICS(from: nil, to: nil)
      return ics
    } catch {
      await presentUserFacingError(error)
      return nil
    }
  }
}
