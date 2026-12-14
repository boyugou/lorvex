import Foundation
import LorvexCore

extension AppStore {
  var calendarTimeline: CalendarTimelineSnapshot? {
    get { calendarStorage.timelinePresentation?.displayed }
    set { calendarStorage.timelinePresentation = newValue.map { .init($0, grouping: calendarDuplicateGrouping) } }
  }

  /// A count that changes each time the calendar timeline starts a load, which
  /// follows every event create, edit, and delete. A view that reads events
  /// from the core outside the loaded window reads again when it changes.
  var calendarTimelineLoadToken: Int { calendarStorage.timelineLoadToken }

  /// The id of the calendar event shown in the detail inspector, or nil when the
  /// panel is closed. Setting it directly is fine; reads of the event itself go
  /// through ``selectedCalendarEvent``.
  var selectedCalendarEventID: String? {
    get { calendarStorage.selectedCalendarEventID }
    set { calendarStorage.selectedCalendarEventID = newValue }
  }

  /// The selected calendar event resolved against the live timeline, or nil if
  /// nothing is selected or the selected event has scrolled out of the loaded
  /// window. Resolving by id (rather than caching the value) keeps the inspector
  /// in step with edits and refreshes.
  var selectedCalendarEvent: CalendarTimelineEvent? {
    guard let id = calendarStorage.selectedCalendarEventID else { return nil }
    guard let group = calendarTimeline?.events.first(where: { $0.containsDisplayCopy(id: id) })
    else { return nil }
    let copies = group.displayCopies
    guard var selected = copies.first(where: { $0.id == id }) else { return group }
    selected.combinedEventCopies = copies.filter { $0.id != id }
    return selected
  }

  /// Open the inspector for `event` (any event — imported events show read-only).
  /// An event read outside the loaded window, as a calendar search does, may
  /// stand for a recurring series by its master row; the inspector then opens on
  /// the series' occurrence in the window once it is loaded
  /// (``adoptSelectedCalendarOccurrence()``).
  func selectCalendarEvent(_ event: CalendarTimelineEvent) {
    if selectedTaskID != nil, selection == .today || selection == .calendar {
      selectedTaskID = nil
    }
    calendarStorage.selectedCalendarEventID = event.id
    calendarStorage.selectedCalendarEventReference = event
    adoptSelectedCalendarOccurrence()
  }

  /// Moves the selection from an event the loaded timeline does not list onto
  /// the loaded event that is the same event
  /// (``CalendarTimelineEvent/isSameEvent(as:)``): a recurring series chosen from
  /// a search result carries the series id, and the timeline lists the series
  /// only as occurrences with ids of their own. It does nothing while the
  /// selection is in the timeline, and keeps the selection when no loaded event
  /// matches, so a window that loads later can still adopt it.
  func adoptSelectedCalendarOccurrence() {
    guard let id = calendarStorage.selectedCalendarEventID,
      let reference = calendarStorage.selectedCalendarEventReference, reference.id == id,
      let events = calendarTimeline?.events,
      !events.contains(where: { $0.id == id }),
      let occurrence = events.first(where: { $0.isSameEvent(as: reference) })
    else { return }
    calendarStorage.selectedCalendarEventID = occurrence.id
    calendarStorage.selectedCalendarEventReference = occurrence
  }

  /// True when `event` is the event open in the inspector, including a search
  /// result that stands for the open occurrence of its series.
  func isCalendarEventSelected(_ event: CalendarTimelineEvent) -> Bool {
    guard let id = calendarStorage.selectedCalendarEventID else { return false }
    if id == event.id { return true }
    guard let reference = calendarStorage.selectedCalendarEventReference, reference.id == id
    else { return false }
    return reference.isSameEvent(as: event)
  }

  /// Toggle the inspector for `event`: re-tapping the open event collapses it,
  /// matching the inspector's ✕, and the second click of a double-click does
  /// nothing (``InspectorClickGate``). Backs the event-block tap.
  func toggleCalendarEventSelection(_ event: CalendarTimelineEvent) {
    let isOpen = event.containsDisplayCopy(id: calendarStorage.selectedCalendarEventID)
    guard inspectorClickGate.admits(.event(event.id), isOpen: isOpen) else { return }
    if isOpen {
      clearSelectedCalendarEvent()
    } else {
      selectCalendarEvent(event)
    }
  }

  /// Close the calendar detail inspector.
  func clearSelectedCalendarEvent() {
    calendarStorage.selectedCalendarEventID = nil
  }

  /// Events can open in the shared main-window inspector from Today or Calendar.
  var inspectorCalendarEvent: CalendarTimelineEvent? {
    switch selection {
    case .today, .calendar: selectedCalendarEvent
    default: nil
    }
  }

  /// Opens `event` in Today's inspector, or closes it when it is already
  /// open, as re-clicking an open task row does; the second click of a
  /// double-click does nothing (``InspectorClickGate``). The inspector shows
  /// one subject, so an open task closes first.
  func toggleTodayEventSelection(_ event: CalendarTimelineEvent) {
    let isOpen = event.containsDisplayCopy(id: calendarStorage.selectedCalendarEventID)
    guard inspectorClickGate.admits(.event(event.id), isOpen: isOpen) else { return }
    if isOpen {
      clearSelectedCalendarEvent()
      return
    }
    selectCalendarEvent(event)
  }

  /// Shows the main window's Today with `event`'s detail open in the
  /// inspector, in place of whatever the inspector showed. Backs a click on an
  /// event in the menu bar panel's Today.
  func showEventInToday(_ event: CalendarTimelineEvent) {
    selection = .today
    selectCalendarEvent(event)
  }

  /// Shows the Calendar workspace on `dayKey` (`yyyy-MM-dd`) with `event`'s
  /// detail open beside the grid (``calendarPendingDayKey``). Backs a click on
  /// an event in the menu bar panel's Next 7 Days.
  func showEventInCalendar(_ event: CalendarTimelineEvent, onDayKey dayKey: String) {
    selection = .calendar
    calendarPendingDayKey = dayKey
    selectCalendarEvent(event)
  }

  /// The day (`yyyy-MM-dd`) the Calendar workspace shows next, set by a
  /// surface that opens the calendar on a given day. The workspace opens on
  /// it when it is created, or moves to it when it is already on screen, and
  /// clears it; nil leaves the workspace where it is (on today when it opens).
  var calendarPendingDayKey: String? {
    get { calendarStorage.calendarPendingDayKey }
    set { calendarStorage.calendarPendingDayKey = newValue }
  }

  var calendarScheduledTasks: [LorvexTask]? {
    get { calendarStorage.calendarScheduledTasks }
    set { calendarStorage.calendarScheduledTasks = newValue }
  }

  var calendarUnplannedTasks: [LorvexTask]? {
    calendarStorage.unplanned.tasks
  }

  var calendarUnplannedTotal: Int {
    calendarStorage.unplanned.total
  }

  /// Today's calendar events — the day's fixed commitments (Lorvex-owned events
  /// plus the mirrored EventKit external calendar) filtered out of the loaded
  /// timeline window and agenda-ordered. Backs the Today "Schedule" section.
  /// Empty when the timeline has not loaded or the day is clear.
  var todayScheduleEvents: [CalendarTimelineEvent] {
    calendarTimeline?.eventsOccurring(on: logicalTodayDateString) ?? []
  }

  var draftCalendarTitle: String {
    get { calendarDraftStorage.draftCalendarTitle }
    set { calendarDraftStorage.draftCalendarTitle = newValue }
  }

  /// When the draft event starts and ends. The create and edit form's Start
  /// and End rows edit it, so an event can run overnight or across days.
  var draftCalendarTiming: CalendarEventTiming {
    get { calendarDraftStorage.draftCalendarTiming }
    set { calendarDraftStorage.draftCalendarTiming = newValue }
  }

  var draftCalendarLocation: String {
    get { calendarDraftStorage.draftCalendarLocation }
    set { calendarDraftStorage.draftCalendarLocation = newValue }
  }

  var draftCalendarNotes: String {
    get { calendarDraftStorage.draftCalendarNotes }
    set { calendarDraftStorage.draftCalendarNotes = newValue }
  }

  var draftCalendarColor: String? {
    get { calendarDraftStorage.draftCalendarColor }
    set { calendarDraftStorage.draftCalendarColor = newValue }
  }

  /// The draft event's typed repeat rule, or nil for a one-off event. Edited by
  /// the create/edit form's Repeat row and serialized to canonical recurrence
  /// JSON at the service boundary on create / update / scoped save.
  var draftCalendarRecurrence: TaskRecurrenceRule? {
    get { calendarDraftStorage.draftCalendarRecurrence }
    set {
      calendarDraftStorage.draftCalendarRecurrence = newValue
      calendarDraftStorage.draftCalendarRecurrenceWasEdited = true
    }
  }

  var draftCalendarRecurrenceIsOpaque: Bool {
    guard !calendarDraftStorage.draftCalendarRecurrenceWasEdited else { return false }
    if case .opaque = calendarDraftStorage.draftCalendarRecurrenceBaseline { return true }
    return false
  }

  /// Weekdays and month days belong to the event's storage frame. New events
  /// use the draft's pinned zone; all-day dates and floating clocks stay civil.
  var draftCalendarRecurrenceTiming: CalendarEventTiming {
    let timing = draftCalendarTiming
    guard !timing.allDay,
      let zone = calendarDraftStorage.draftCalendarEditBaseline?.sourceTimeZone
    else { return timing }
    return CalendarEventTiming(
      start: timing.start, end: timing.end, allDay: false,
      calendar: LorvexDateFormatters.gregorianCalendar(timeZone: zone))
  }

  var draftCalendarRecurrencePatch: CalendarEventRecurrencePatch {
    switch calendarDraftStorage.draftCalendarRecurrenceBaseline {
    case .opaque:
      if let draftCalendarRecurrence { return .set(draftCalendarRecurrence) }
      return calendarDraftStorage.draftCalendarRecurrenceWasEdited ? .clear : .unset
    case .known(nil):
      return draftCalendarRecurrence.map(CalendarEventRecurrencePatch.set) ?? .unset
    case .known(let original?):
      guard let draftCalendarRecurrence else { return .clear }
      return draftCalendarRecurrence.isSemanticallyEquivalent(to: original)
        ? .unset : .set(draftCalendarRecurrence)
    }
  }

  var draftCalendarRecurrenceCanApplyToSingleOccurrence: Bool {
    if case .set = draftCalendarRecurrencePatch { return false }
    return true
  }

  /// Capture the live event draft before the create sheet resets and rewrites the
  /// shared draft fields. The inline editor binds the same fields, so without this
  /// an in-progress edit would be left holding the create form's values and Save
  /// would write them onto the edited event. Restored by
  /// ``restoreStashedCalendarDraft()`` when the create sheet dismisses.
  func stashCalendarDraftForCreate() {
    calendarDraftStorage.stashedDraft = AppStoreCalendarDraftStorage.CalendarDraftSnapshot(
      title: draftCalendarTitle,
      timing: draftCalendarTiming,
      location: draftCalendarLocation,
      notes: draftCalendarNotes,
      color: draftCalendarColor,
      recurrence: draftCalendarRecurrence,
      recurrenceWasEdited: calendarDraftStorage.draftCalendarRecurrenceWasEdited,
      recurrenceBaseline: calendarDraftStorage.draftCalendarRecurrenceBaseline,
      editBaseline: calendarDraftStorage.draftCalendarEditBaseline,
      targetCalendarID: draftCalendarTargetCalendarID,
      targetCalendarWasEdited: calendarDraftStorage.targetCalendarWasEdited)
  }

  /// Restore the draft stashed by ``stashCalendarDraftForCreate()`` (a no-op when
  /// nothing was stashed). Called when the create sheet dismisses so the inline
  /// editor's draft is the edited event's again, not the create form's leftovers.
  func restoreStashedCalendarDraft() {
    guard let stashed = calendarDraftStorage.stashedDraft else { return }
    calendarDraftStorage.stashedDraft = nil
    draftCalendarTitle = stashed.title
    draftCalendarTiming = stashed.timing
    draftCalendarLocation = stashed.location
    draftCalendarNotes = stashed.notes
    draftCalendarColor = stashed.color
    draftCalendarRecurrence = stashed.recurrence
    calendarDraftStorage.draftCalendarRecurrenceWasEdited = stashed.recurrenceWasEdited
    calendarDraftStorage.draftCalendarRecurrenceBaseline = stashed.recurrenceBaseline
    calendarDraftStorage.draftCalendarEditBaseline = stashed.editBaseline
    calendarDraftStorage.draftCalendarTargetCalendarID = stashed.targetCalendarID
    calendarDraftStorage.targetCalendarWasEdited = stashed.targetCalendarWasEdited
  }
}
